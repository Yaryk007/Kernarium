// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import CryptoKit
import Foundation

nonisolated enum GuestSystemInstallProgress: Sendable {
    case working(String)
    case downloading(String, received: Int64, total: Int64?, bytesPerSecond: Int64?)
}

private nonisolated final class GuestSystemDownload: NSObject, URLSessionDownloadDelegate {
    struct Transfer: Sendable {
        let received: Int64
        let expected: Int64
    }

    private let target: URL
    private let expectedBytes: Int64?
    private let progress: AsyncThrowingStream<Transfer, Error>.Continuation

    init(target: URL, expectedBytes: Int64?, progress: AsyncThrowingStream<Transfer, Error>.Continuation) {
        self.target = target
        self.expectedBytes = expectedBytes
        self.progress = progress
    }

    func urlSession(
        _ session: URLSession, downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
    ) {
        progress.yield(Transfer(received: totalBytesWritten, expected: totalBytesExpectedToWrite))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo file: URL) {
        do {
            guard let http = downloadTask.response as? HTTPURLResponse, http.statusCode == 200,
                  let final = http.url, SystemInstallation.isHTTPS(final),
                  let actual = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  actual > 0, actual <= SystemInstallation.diskLimit,
                  expectedBytes == nil || Int64(actual) == expectedBytes
            else { throw SystemInstallation.Problem.download }
            // The session removes its temporary file when this callback returns.
            try FileManager.default.moveItem(at: file, to: target)
            progress.finish()
        } catch {
            progress.finish(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { progress.finish(throwing: error) }
    }
}

/// Downloads on request and turns a GSI into a guest with the r33 boot and
/// vendor partitions. An existing r33 installation can supply those files.
nonisolated enum GuestSystemInstaller {
    typealias ProgressReport = @MainActor @Sendable (GuestSystemInstallProgress) -> Void

    @concurrent static func install(
        _ choice: GuestSystemChoice, address: String, local: URL?, at destination: URL,
        report: @escaping @MainActor @Sendable (GuestSystemInstallProgress) -> Void
    ) async throws {
        InstallLog.begin(choice.title)
        InstallLog.note(local.map { "From the file \($0.lastPathComponent)" } ?? "From the network")
        let shown = report
        do {
            try await run(choice, address: address, local: local, at: destination) { update in
                InstallLog.record(update)
                shown(update)
            }
            InstallLog.finish(nil)
        } catch {
            InstallLog.finish(Task.isCancelled ? CancellationError() : error)
            throw error
        }
    }

    private static func run(
        _ choice: GuestSystemChoice, address: String, local: URL?, at destination: URL,
        report: @escaping ProgressReport
    ) async throws {
        if choice == .lineageGApps {
            guard let local else { throw SystemInstallation.Problem.archive }
            await report(.working("Installing LineageOS with GApps…"))
            try SystemInstallation.install(local, choice: choice, at: destination)
            return
        }
        let manager = FileManager.default
        let work = manager.temporaryDirectory.appendingPathComponent("andarium-system-" + UUID().uuidString)
        try manager.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: work) }

        let image: URL
        if let local {
            image = local
        } else if let catalog = choice.oneOSImage {
            image = try await downloadOneOS(catalog, to: work.appendingPathComponent("download"), report: report)
        } else {
            let address = try sourceURL(for: choice, custom: address)
            image = try await download(
                address, to: work.appendingPathComponent("download"),
                label: "Downloading \(choice.title)…",
                expectedBytes: choice == .lineage ? SystemInstallation.officialBytes : choice.skin?.bytes, report: report
            )
        }

        InstallLog.note("Image: \(image.lastPathComponent), \(byteSize(image))")
        if choice == .lineage {
            await report(.working("Installing LineageOS r33…"))
            try SystemInstallation.install(image, choice: choice, at: destination)
            return
        }
        if let skin = choice.skin {
            await report(.working("Verifying the MysticGSI download…"))
            try verify(image, skin: skin)
        }

        let kind = try SystemImageImport.kind(of: image)
        var input = image
        if kind == .zip {
            let zip = try ZipArchive(source: ZipFileSource(contentsOf: image), checkpoint: { try Task.checkCancellation() })
            if choice == .custom, zip.entries.contains(where: {
                $0.name == SystemFolder.manifest || $0.name.hasSuffix("/" + SystemFolder.manifest)
            }) {
                await report(.working("Installing the Andarium guest…"))
                try SystemInstallation.install(image, choice: .custom, at: destination)
                return
            }
            await report(.working("Unpacking the ROM ZIP…"))
            input = try SystemImageImport.extractZIP(zip, into: work) { _, _ in }
            if local == nil { try manager.removeItem(at: image) }
        }

        var layoutBase = SystemInstallation.directory(for: .lineage)
        if SystemInstallation.selection(in: layoutBase) != .lineage {
            let archive = try await download(
                SystemInstallation.officialURL, to: work.appendingPathComponent("lineage.ipa"),
                label: "Downloading the LineageOS r33 boot and vendor base…",
                expectedBytes: SystemInstallation.officialBytes, report: report
            )
            await report(.working("Verifying the LineageOS r33 base…"))
            layoutBase = work.appendingPathComponent("base", isDirectory: true)
            try SystemInstallation.install(archive, choice: .lineage, at: layoutBase)
            try manager.removeItem(at: archive)
        }

        await report(.working("Preparing the Android system disk…"))
        // The steps of the assembly report on the main actor in order, and
        // into the log a tenth at a time.
        let steps = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let shower = Task { @MainActor in
            for await line in steps.stream { report(.working(line)) }
        }
        defer {
            steps.continuation.finish()
            shower.cancel()
        }
        let shown = ShownStep()
        try assemble(input, choice: choice, base: layoutBase, destination: destination, work: work) { fraction, step in
            InstallLog.progress(fraction, step)
            let percent = Int((min(max(fraction, 0), 1) * 100).rounded(.down))
            guard shown.changes(to: percent, step) else { return }
            steps.continuation.yield("\(step)… \(percent)%")
        }
    }

    /// The step and whole percent the screen shows last, so that it is told
    /// only of a change. The assembly reports from its one thread.
    private final class ShownStep: @unchecked Sendable {
        private var percent = -1
        private var step = ""
        func changes(to percent: Int, _ step: String) -> Bool {
            guard percent != self.percent || step != self.step else { return false }
            self.percent = percent
            self.step = step
            return true
        }
    }

    private static func byteSize(_ url: URL) -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private static func downloadOneOS(
        _ image: GuestSystemChoice.OneOSImage, to target: URL, report: @escaping ProgressReport
    ) async throws -> URL {
        var failure: Error = SystemInstallation.Problem.download
        for url in image.mirrors {
            try Task.checkCancellation()
            do {
                let file = try await download(url, to: target, label: "Downloading from \(url.host ?? "mirror")…",
                                              expectedBytes: image.bytes, report: report)
                await report(.working("Checking the OneOS image…"))
                guard try SystemInstallation.archiveDigest(file) == image.sha256 else {
                    throw SystemInstallation.Problem.checksum
                }
                return file
            } catch {
                try Task.checkCancellation()
                failure = error
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
            }
        }
        throw failure
    }

    private static func sourceURL(for choice: GuestSystemChoice, custom: String) throws -> URL {
        if choice == .lineage { return SystemInstallation.officialURL }
        if let skin = choice.skin { return skin.url }
        return try SystemInstallation.customURL(custom)
    }

    static func download(
        _ url: URL, to target: URL, label: String, expectedBytes: Int64?, report: @escaping ProgressReport
    ) async throws -> URL {
        if let expectedBytes {
            try SystemImageImport.requireSpace(UInt64(expectedBytes), at: target.deletingLastPathComponent())
        }
        await report(.downloading(label, received: 0, total: expectedBytes, bytesPerSecond: nil))
        // What has a known size has a pinned digest too, which its caller checks.
        if let expectedBytes {
            do {
                try await SegmentedDownload.run(url, to: target, bytes: expectedBytes) { received, speed in
                    await report(.downloading(label, received: received, total: expectedBytes, bytesPerSecond: speed))
                }
                try Task.checkCancellation()
                return target
            } catch SegmentedDownload.Problem.rangesUnsupported {
                try FileManager.default.removeItem(at: target)
            }
        }
        let (transfers, progress) = AsyncThrowingStream<GuestSystemDownload.Transfer, Error>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
        let delegate = GuestSystemDownload(target: target, expectedBytes: expectedBytes, progress: progress)
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()

        let clock = ContinuousClock()
        var last = clock.now
        var lastBytes: Int64 = 0
        session.downloadTask(with: url).resume()
        for try await transfer in transfers {
            let now = clock.now
            let elapsed = now - last
            guard elapsed >= .milliseconds(500) else { continue }
            let speed = Int64(Double(transfer.received - lastBytes) / (elapsed / .seconds(1)))
            let total = expectedBytes ?? (transfer.expected > 0 ? transfer.expected : nil)
            await report(.downloading(label, received: transfer.received, total: total, bytesPerSecond: speed))
            last = now
            lastBytes = transfer.received
        }
        try Task.checkCancellation()
        return target
    }

    private static func verify(_ image: URL, skin: MysticSkin) throws {
        let input = try FileHandle(forReadingFrom: image)
        defer { try? input.close() }
        var hash = Insecure.MD5()
        while try SystemImageImport.drained({
            guard let data = try input.read(upToCount: 4 << 20), !data.isEmpty else { return false }
            try Task.checkCancellation()
            hash.update(data: data)
            return true
        }) {}
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == skin.md5 else {
            throw SystemInstallation.Problem.checksum
        }
    }

    private static func assemble(
        _ source: URL, choice: GuestSystemChoice, base: URL, destination: URL, work: URL,
        progress: SystemImageImport.Progress
    ) throws {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: destination.path) else { throw SystemInstallation.Problem.alreadyInstalled }
        let carried = try SystemImageImport.carriedLayout(in: base)
        var input = source
        var kind = try SystemImageImport.kind(of: input)
        InstallLog.note("The image is \(kind)")
        for round in 0..<3 where [.xz, .gzip, .sparse].contains(kind) {
            let unpacked = work.appendingPathComponent("unpacked-\(round).img")
            InstallLog.note("Unpacking \(kind), round \(round + 1)")
            try SystemImageImport.unpack(input, kind: kind, into: unpacked, progress: progress)
            if input.deletingLastPathComponent() == work { try manager.removeItem(at: input) }
            input = unpacked
            kind = try SystemImageImport.kind(of: input)
            InstallLog.note("Unpacked to \(byteSize(input)), now \(kind)")
        }
        let size = UInt64(try input.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        guard size > 0, size <= SystemInstallation.diskLimit else { throw SystemInstallation.Problem.incompatible }

        var stage = destination.deletingLastPathComponent()
            .appendingPathComponent(".android-install-" + UUID().uuidString, isDirectory: true)
        let disk = stage.appendingPathComponent(SystemFolder.systemDisk)
        try manager.createDirectory(at: disk.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: stage) }
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        try stage.setResourceValues(excluded)
        var layout: SystemImageImport.DiskLayout
        switch kind {
        case .erofs, .ext4:
            let target = choice == .custom
                ? SystemImageImport.targetPartition(for: source.lastPathComponent, in: carried.disk) : "system"
            guard let partition = carried.disk.partitions.first(where: { $0.name == target })
            else { throw SystemInstallation.Problem.incompatible }
            // An image of the install's own gives its space back as it is copied.
            let consuming = input.deletingLastPathComponent().standardizedFileURL == work.standardizedFileURL
            let copy = consuming ? 256 << 20 : SystemImageImport.alignUp(size, carried.disk.alignment)
            try SystemImageImport.requireSpace(carried.disk.size - partition.size + copy, at: stage)
            layout = try SystemImageImport.assemble(
                replacing: target, with: input, consuming: consuming, carried: carried.disk,
                carriedDisk: base.appendingPathComponent(SystemFolder.systemDisk), into: disk, progress: progress
            )
            if kind == .ext4 { try SystemImageImport.mountExt4(target, disk: disk, layout: layout) }
        case .gptDisk:
            layout = try SystemImageImport.readGPT(input, size: size, alignment: carried.disk.alignment)
            if let problem = SystemImageImport.hostProblem(layout) { throw SystemInstallation.Problem.invalid(problem) }
            try SystemImageImport.requireSpace(size, at: stage)
            try manager.copyItem(at: input, to: disk)
        default:
            throw SystemInstallation.Problem.invalid("Import an ext4 or EROFS system image, a ROM ZIP, or an Andarium GPT system disk.")
        }
        InstallLog.note("System disk written")
        let hash = try SystemImageImport.hash(disk, layout: &layout) { fraction, _ in
            progress(fraction, "Checking the system disk")
        }
        var document = carried.document
        document["system_disk"] = SystemImageImport.json(layout, wholeSHA256: hash)
        try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys]).write(to: stage.appendingPathComponent(SystemFolder.layout))

        let command = stage.appendingPathComponent(SystemFolder.commandLine)
        try manager.createDirectory(at: command.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manager.copyItem(at: base.appendingPathComponent(SystemFolder.commandLine), to: command)
        let metadata = try Data(contentsOf: base.appendingPathComponent(SystemFolder.manifest))
        try manifest(metadata, choice: choice, hash: hash).write(to: stage.appendingPathComponent(SystemFolder.manifest))
        _ = try SystemFolder.release(in: stage)
        try choice.rawValue.write(to: stage.appendingPathComponent(SystemInstallation.selectionFile), atomically: true, encoding: .utf8)
        try Task.checkCancellation()
        InstallLog.note("Moving the system into place")
        try manager.moveItem(at: stage, to: destination)
    }

    private static func manifest(_ base: Data, choice: GuestSystemChoice, hash: String) throws -> Data {
        guard var manifest = try JSONSerialization.jsonObject(with: base) as? [String: Any],
              var android = manifest["android"] as? [String: Any] else { throw SystemInstallation.Problem.incompatible }
        let release = "\(choice.storageName)-\(hash.prefix(12))"
        manifest["release_id"] = release
        manifest["product_family"] = choice.storageName
        manifest.removeValue(forKey: "root")
        manifest.removeValue(forKey: "inventory")
        manifest.removeValue(forKey: "acceptance")
        if let image = choice.oneOSImage { android["major"] = image.androidMajor }
        else if choice.skin != nil { android["major"] = 16 }
        android["fingerprint"] = "andarium/\(choice.storageName)/\(release)"
        android["build_number"] = 1
        android["security_patch"] = ""
        android.removeValue(forKey: "build_id")
        manifest["android"] = android
        return try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys])
    }
}
