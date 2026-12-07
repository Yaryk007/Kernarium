// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import CryptoKit
import Foundation

nonisolated enum GuestSystemInstallProgress: Sendable {
    case working(String)
    /// A step on the device with a known share done (0...1).
    case step(String, fraction: Double)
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
            if let http = downloadTask.response as? HTTPURLResponse, http.statusCode != 200 {
                throw SystemInstallation.Problem.invalid("Download from \(http.url?.host ?? "mirror") returned HTTP \(http.statusCode).")
            }
            guard let http = downloadTask.response as? HTTPURLResponse,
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
    // The instance updater requires a newer build number when boot-disk contents change.
    private static let imageBuildNumber = 2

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
        if choice == .android18 {
            await report(.working("Verifying Android 18 Beta 1 ARM64…"))
            guard let local,
                  try SystemInstallation.archiveDigest(local) == "99bc845a703ec20671bf2281b60d9b7197eb87d30f045ea7312cb2fc7c069ff1" else {
                throw SystemInstallation.Problem.invalid("Choose Google’s Android 18 Beta 1 ARM64 ZIP without GMS (DP21.261120.006).")
            }
        }
        let manager = FileManager.default
        let work = InstallWork(for: choice)
        try work.prepare(source: try sourceIdentity(choice, address: address, local: local))
        if work.done(.disk), work.value(.disk) != String(imageBuildNumber) {
            work.clear(.disk)
            work.clear(.hashed)
            if manager.fileExists(atPath: work.file("stage").path) { try manager.removeItem(at: work.file("stage")) }
        }
        let kept = work.keptSteps
        if !kept.isEmpty {
            InstallLog.note("Kept from the last attempt: \(kept.map(\.rawValue).joined(separator: ", "))")
        }

        // The image is needed until a later step has made what it needs from it.
        let downloaded = work.file("download")
        var image: URL?
        if !holds(.disk, in: work), !holds(.unpacked, in: work), !holds(.zip, in: work) {
            image = try await acquire(choice, address: address, local: local, work: work, at: downloaded, report: report)
        }
        if let image {
            InstallLog.note("Image: \(image.lastPathComponent), \(byteSize(image))")
            if choice == .lineage {
                await report(.working("Installing LineageOS r33…"))
                // A download is checked before it is kept; a picked file is not.
                try SystemInstallation.install(image, choice: choice, at: destination, preverified: local == nil)
                work.discard()
                return
            }
            if try SystemImageImport.kind(of: image) == .zip {
                let zip = try ZipArchive(source: ZipFileSource(contentsOf: image), checkpoint: { try Task.checkCancellation() })
                if choice == .custom, zip.entries.contains(where: {
                    $0.name == SystemFolder.manifest || $0.name.hasSuffix("/" + SystemFolder.manifest)
                }) {
                    await report(.working("Installing the Andarium guest…"))
                    try SystemInstallation.install(image, choice: .custom, at: destination)
                    work.discard()
                    return
                }
                let feed = StepFeed(report)
                defer { feed.end() }
                let extracted = try SystemImageImport.extractZIP(zip, into: work.folder) { feed($0, $1) }
                try work.mark(.zip, extracted.lastPathComponent)
            }
        }

        var layoutBase = SystemInstallation.directory(for: .lineage)
        if SystemInstallation.selection(in: layoutBase) != .lineage {
            layoutBase = work.file("base")
            if work.done(.base), manager.fileExists(atPath: layoutBase.path) {
                InstallLog.note("Using the LineageOS r33 base kept from the last attempt")
            } else {
                work.clear(.base)
                let target = work.file("lineage.ipa")
                try? manager.removeItem(at: target)
                try? manager.removeItem(at: layoutBase)
                let archive = try await download(
                    SystemInstallation.officialURL, to: target,
                    label: "Downloading the LineageOS r33 boot and vendor base…",
                    expectedBytes: SystemInstallation.officialBytes, report: report
                )
                await report(.working("Verifying the LineageOS r33 base…"))
                try SystemInstallation.install(archive, choice: .lineage, at: layoutBase)
                try manager.removeItem(at: archive)
                try work.mark(.base)
            }
        }

        await report(.working("Preparing the Android system disk…"))
        let feed = StepFeed(report)
        defer { feed.end() }
        try assemble(
            choice: choice, image: image, download: downloaded, base: layoutBase, destination: destination, work: work
        ) { feed($0, $1) }
        work.discard()
    }

    /// The image of this attempt: a file the person picked, the download an
    /// earlier attempt finished and checked, or a new download.
    private static func acquire(
        _ choice: GuestSystemChoice, address: String, local: URL?, work: InstallWork, at target: URL,
        report: @escaping ProgressReport
    ) async throws -> URL {
        if let local { return local }
        if work.done(.download), FileManager.default.fileExists(atPath: target.path) {
            await report(.working("Using the image downloaded by the last attempt…"))
            // Earlier builds kept the official archive before checking it.
            if choice != .lineage || (try? SystemInstallation.archiveDigest(target)) == SystemInstallation.officialSHA256 {
                return target
            }
            InstallLog.note("The kept LineageOS download is damaged; downloading it again")
        }
        work.clear(.download)
        try? FileManager.default.removeItem(at: target)
        let image: URL
        if choice == .lineage {
            image = try await downloadOfficial(to: target, report: report)
        } else if let catalog = choice.oneOSImage {
            image = try await downloadOneOS(catalog, to: target, report: report)
        } else {
            let address = try sourceURL(for: choice, custom: address)
            image = try await download(
                address, to: target, label: "Downloading \(choice.title)…",
                expectedBytes: choice == .lineage ? SystemInstallation.officialBytes : choice.skin?.bytes, report: report
            )
            if let skin = choice.skin {
                await report(.working("Verifying the MysticGSI download…"))
                try verify(image, skin: skin)
            }
        }
        try work.mark(.download)
        return image
    }

    /// What the kept steps were made from: a retry from anything else starts over.
    private static func sourceIdentity(_ choice: GuestSystemChoice, address: String, local: URL?) throws -> String {
        if let local {
            let bytes = (try? local.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return "file:\(local.lastPathComponent):\(bytes)"
        }
        if let image = choice.oneOSImage { return "oneos:" + image.sha256 }
        if let skin = choice.skin { return "mysticgsi:" + skin.md5 }
        if choice == .lineage { return "lineage-r33" }
        return "url:" + (try sourceURL(for: choice, custom: address)).absoluteString
    }

    /// The step finished, and the file it made is still there.
    private static func holds(_ step: InstallWork.Step, in work: InstallWork) -> Bool {
        guard let value = work.value(step) else { return false }
        switch step {
        case .zip, .unpacked:
            guard let name = keptName(value) else { return false }
            return FileManager.default.fileExists(atPath: work.file(name).path)
        case .disk:
            return FileManager.default.fileExists(atPath: stageDisk(work).path)
        default:
            return true
        }
    }

    /// A kept file's marker holds its name, then after a slash the name of
    /// the image it was unpacked from.
    private static func keptName(_ value: String) -> String? {
        value.split(separator: "/", maxSplits: 1).first.map(String.init).flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func stageDisk(_ work: InstallWork) -> URL {
        work.file("stage").appendingPathComponent(SystemFolder.systemDisk)
    }

    /// A step's progress, from the thread it runs on: on the screen in order,
    /// a change at a time, and into the log a tenth at a time.
    private final class StepFeed: @unchecked Sendable {
        private let continuation: AsyncStream<GuestSystemInstallProgress>.Continuation
        private var percent = -1
        private var step = ""

        init(_ report: @escaping ProgressReport) {
            let (stream, continuation) = AsyncStream<GuestSystemInstallProgress>.makeStream(
                bufferingPolicy: .bufferingNewest(1))
            self.continuation = continuation
            Task { @MainActor in
                for await update in stream { report(update) }
            }
        }

        func callAsFunction(_ fraction: Double, _ step: String) {
            InstallLog.progress(fraction, step)
            let percent = Int((min(max(fraction, 0), 1) * 100).rounded(.down))
            guard percent != self.percent || step != self.step else { return }
            self.percent = percent
            self.step = step
            continuation.yield(.step(step, fraction: min(max(fraction, 0), 1)))
        }

        func end() { continuation.finish() }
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
                InstallLog.note("Download from \(url.host ?? "mirror") failed: \(error.localizedDescription)")
                failure = error
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
            }
        }
        throw failure
    }

    /// The official archive, checked before it is kept: a damaged download
    /// is never marked done, so a retry fetches it again instead of failing
    /// the integrity check forever. One bad transfer is retried here.
    private static func downloadOfficial(to target: URL, report: @escaping ProgressReport) async throws -> URL {
        // The archive, and the system disk extracted from it beside it.
        try SystemImageImport.requireSpace(
            UInt64(SystemInstallation.officialBytes) * 2, at: target.deletingLastPathComponent())
        for attempt in 1...2 {
            try Task.checkCancellation()
            let file = try await download(
                SystemInstallation.officialURL, to: target, label: "Downloading \(GuestSystemChoice.lineage.title)…",
                expectedBytes: SystemInstallation.officialBytes, report: report)
            await report(.working("Checking the LineageOS download…"))
            let digest = try SystemInstallation.archiveDigest(file)
            if digest == SystemInstallation.officialSHA256 { return file }
            InstallLog.note("Attempt \(attempt): the download's SHA-256 is \(digest), not the official archive's")
            try? FileManager.default.removeItem(at: file)
        }
        throw SystemInstallation.Problem.checksum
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
        // A single system-managed download streams large signed CDN transfers to disk.
        // SourceForge can use several independent mirrors for the same pinned file.
        if let expectedBytes, url.host == "downloads.sourceforge.net" {
            do {
                try await SegmentedDownload.run(url, to: target, bytes: expectedBytes) { received, speed in
                    await report(.downloading(label, received: received, total: expectedBytes, bytesPerSecond: speed))
                }
                try Task.checkCancellation()
                return target
            } catch is SegmentedDownload.Problem {
                try Task.checkCancellation()
                InstallLog.note("Retrying from \(url.host ?? "mirror") with a single connection")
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
        choice: GuestSystemChoice, image: URL?, download: URL, base: URL, destination: URL, work: InstallWork,
        progress: SystemImageImport.Progress
    ) throws {
        let manager = FileManager.default
        let replacingSkin = (choice.oneOSImage != nil || choice.skin != nil)
            && SystemInstallation.selection(in: destination) == choice
        guard replacingSkin || !manager.fileExists(atPath: destination.path) else {
            throw SystemInstallation.Problem.alreadyInstalled
        }
        let carried = try SystemImageImport.carriedLayout(in: base)
        let stage = work.file("stage")
        let disk = stageDisk(work)
        let layoutFile = stage.appendingPathComponent(SystemFolder.layout)
        func writeLayout(_ layout: SystemImageImport.DiskLayout, hash: String) throws {
            var document = carried.document
            document["system_disk"] = SystemImageImport.json(layout, wholeSHA256: hash)
            try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys]).write(to: layoutFile)
        }

        var layout: SystemImageImport.DiskLayout
        if holds(.disk, in: work), let saved = savedLayout(layoutFile) {
            InstallLog.note("Using the system disk written by the last attempt")
            layout = saved
        } else {
            work.clear(.disk)
            work.clear(.hashed)
            let (input, sourceName) = try unpacked(image: image, download: download, work: work, progress: progress)
            let kind = try SystemImageImport.kind(of: input)
            let size = UInt64(try input.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
            guard size > 0, size <= SystemInstallation.diskLimit else { throw SystemInstallation.Problem.incompatible }
            try? manager.removeItem(at: stage)
            try manager.createDirectory(at: disk.deletingLastPathComponent(), withIntermediateDirectories: true)
            switch kind {
            case .erofs, .ext4:
                let target = choice == .custom
                    ? SystemImageImport.targetPartition(for: sourceName, in: carried.disk) : "system"
                guard let partition = carried.disk.partitions.first(where: { $0.name == target })
                else { throw SystemInstallation.Problem.incompatible }
                // An image the install unpacked gives its space back as it is
                // copied, so no later attempt can start from it.
                let consuming = isWork(input, of: work) && input.standardizedFileURL != download.standardizedFileURL
                if consuming {
                    work.clear(.unpacked)
                    work.clear(.zip)
                }
                let copy = consuming ? 256 << 20 : SystemImageImport.alignUp(size, carried.disk.alignment)
                try SystemImageImport.requireSpace(carried.disk.size - partition.size + copy, at: stage)
                layout = try SystemImageImport.assemble(
                    replacing: target, with: input, consuming: consuming, carried: carried.disk,
                    carriedDisk: base.appendingPathComponent(SystemFolder.systemDisk), into: disk, progress: progress
                )
                if kind == .ext4 { try SystemImageImport.mountExt4(target, disk: disk, layout: layout) }
                if consuming { try? manager.removeItem(at: input) }
            case .gptDisk:
                layout = try SystemImageImport.readGPT(input, size: size, alignment: carried.disk.alignment)
                if let problem = SystemImageImport.hostProblem(layout) { throw SystemInstallation.Problem.invalid(problem) }
                try SystemImageImport.requireSpace(size, at: stage)
                try manager.copyItem(at: input, to: disk)
            default:
                throw SystemInstallation.Problem.invalid("Import an ext4 or EROFS system image, a ROM ZIP, or an Andarium GPT system disk.")
            }
            try writeLayout(layout, hash: "")
            try work.mark(.disk, String(imageBuildNumber))
            InstallLog.note("System disk written")
        }

        let hash: String
        if let saved = work.value(.hashed), SystemImageImport.isDigest(saved), let hashed = savedLayout(layoutFile),
           hashed.partitions.allSatisfy({ !$0.sha256.isEmpty }) {
            InstallLog.note("Using the disk check of the last attempt")
            hash = saved
            layout = hashed
        } else {
            hash = try SystemImageImport.hash(disk, layout: &layout) { fraction, _ in
                progress(fraction, "Checking the system disk")
            }
            try writeLayout(layout, hash: hash)
            try work.mark(.hashed, hash)
        }

        let command = stage.appendingPathComponent(SystemFolder.commandLine)
        try manager.createDirectory(at: command.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? manager.removeItem(at: command)
        try manager.copyItem(at: base.appendingPathComponent(SystemFolder.commandLine), to: command)
        let metadata = try Data(contentsOf: base.appendingPathComponent(SystemFolder.manifest))
        try manifest(metadata, choice: choice, hash: hash).write(to: stage.appendingPathComponent(SystemFolder.manifest))
        InstallLog.note("Checking the new system's release")
        _ = try SystemFolder.release(in: stage)
        try choice.rawValue.write(to: stage.appendingPathComponent(SystemInstallation.selectionFile), atomically: true, encoding: .utf8)
        try Task.checkCancellation()
        InstallLog.note("Moving the system into place")
        try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if replacingSkin {
            _ = try manager.replaceItemAt(destination, withItemAt: stage)
        } else {
            try manager.moveItem(at: stage, to: destination)
        }
    }

    /// The raw image the disk is written from, with the name of the file it
    /// came from: the one the last attempt unpacked, or one unpacked now.
    private static func unpacked(
        image: URL?, download: URL, work: InstallWork, progress: SystemImageImport.Progress
    ) throws -> (URL, String) {
        let manager = FileManager.default
        if holds(.unpacked, in: work), let value = work.value(.unpacked), let name = keptName(value) {
            InstallLog.note("Using the image unpacked by the last attempt")
            let parts = value.split(separator: "/", maxSplits: 1).map(String.init)
            return (work.file(name), parts.count > 1 ? parts[1] : name)
        }
        work.clear(.unpacked)
        var input: URL
        if holds(.zip, in: work), let name = work.value(.zip).flatMap(keptName) {
            input = work.file(name)
        } else if let image {
            input = image
        } else {
            throw SystemInstallation.Problem.invalid("The files of the last attempt are incomplete. Start over and install again.")
        }
        let sourceName = input.lastPathComponent
        var kind = try SystemImageImport.kind(of: input)
        InstallLog.note("The image is \(kind)")
        for round in 0..<3 where [.xz, .gzip, .sparse].contains(kind) {
            let output = work.file("unpacked-\(round).img")
            try? manager.removeItem(at: output)
            InstallLog.note("Unpacking \(kind), round \(round + 1)")
            try SystemImageImport.unpack(input, kind: kind, into: output, progress: progress)
            // An intermediate goes; the download stays until the install succeeds.
            if isWork(input, of: work), input.standardizedFileURL != download.standardizedFileURL {
                if work.value(.zip).flatMap(keptName) == input.lastPathComponent { work.clear(.zip) }
                try manager.removeItem(at: input)
            }
            input = output
            kind = try SystemImageImport.kind(of: input)
            InstallLog.note("Unpacked to \(byteSize(input)), now \(kind)")
        }
        if isWork(input, of: work), input.standardizedFileURL != download.standardizedFileURL {
            try work.mark(.unpacked, input.lastPathComponent + "/" + sourceName)
        }
        return (input, sourceName)
    }

    private static func isWork(_ file: URL, of work: InstallWork) -> Bool {
        file.deletingLastPathComponent().standardizedFileURL == work.folder.standardizedFileURL
    }

    private static func savedLayout(_ file: URL) -> SystemImageImport.DiskLayout? {
        guard let data = try? Data(contentsOf: file),
              let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let system = document["system_disk"] as? [String: Any] else { return nil }
        return SystemImageImport.diskLayout(system)
    }

    private static func manifest(_ base: Data, choice: GuestSystemChoice, hash: String) throws -> Data {
        guard var manifest = try JSONSerialization.jsonObject(with: base) as? [String: Any],
              var android = manifest["android"] as? [String: Any] else { throw SystemInstallation.Problem.incompatible }
        // The release ID is at most 64 of a-z, 0-9, ".", "_" and "-"
        // (`ReleaseIdentity`); 12 of them and a dash are the disk's.
        let family = choice.releaseFamily
        let release = "\(family.prefix(51))-\(hash.prefix(12))"
        manifest["release_id"] = release
        manifest["product_family"] = family
        manifest.removeValue(forKey: "root")
        manifest.removeValue(forKey: "inventory")
        manifest.removeValue(forKey: "acceptance")
        if choice == .android18 || choice.oneOSImage != nil || choice.skin != nil {
            for field in ["boot_options", "display_edges", "media_bridge"] { android.removeValue(forKey: field) }
        }
        if let image = choice.oneOSImage { android["major"] = image.androidMajor }
        else if choice == .android18 { android["major"] = 18 }
        else if choice.skin != nil { android["major"] = 16 }
        android["fingerprint"] = "andarium/\(family)/\(release)"
        android["build_number"] = imageBuildNumber
        android["security_patch"] = ""
        android.removeValue(forKey: "build_id")
        manifest["android"] = android
        return try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys])
    }
}
