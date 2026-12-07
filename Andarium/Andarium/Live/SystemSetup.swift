// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import CryptoKit
import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

nonisolated enum GuestSystemChoice: String, CaseIterable, Identifiable, Sendable {
    case lineage = "LineageOS 24"
    case lineageGApps = "LineageOS 24 with GApps"
    case xos = "XOS"
    case hyperos = "HyperOS"
    case coloros = "ColorOS"
    case oneUI = "One UI"
    case oneOSFindN6 = "OneOS · ColorOS 17, Find N6 global build"
    case oneOSFindX9UIn1105 = "OneOS · ColorOS 17, Find X9 Ultra IN build (November update)"
    case oneOSPixelYogi = "OneOS · Pixel 11 Fold, yogi build"
    case oneOSPixelKodiak = "OneOS · Pixel 11 Pro, kodiak build"
    case oneOSPixelKomodo = "OneOS · Pixel 9 Pro XL, komodo build"
    case oneOSInfinityx = "OneOS · Infinity-X 4.1, Find X9 Ultra build"
    case oneOSHyperosLhasa = "OneOS · HyperOS, Xiaomi 18 Fold build"
    case oneOSHyperosHongkong = "OneOS · HyperOS 4 Global"
    case oneOSNothingMetroid = "OneOS · Nothing OS 5.0, Metroid build"
    case oneOSNothingAsteroids = "OneOS · Nothing OS 5.0, A series build"
    case oneOSOxygen16 = "OneOS · OxygenOS 16, OnePlus CPH2745 build"
    case oneOSOxygen17Pad = "OneOS · ColorOS 17, OnePlus Pad 4 build"
    case oneOSOriginos7 = "OneOS · OriginOS 7, vivo PD2609MA build"
    case oneOSLineage24 = "OneOS · LineageOS 24, OnePlus 15 build"
    case oneOSOneui95 = "OneOS · One UI 9.5, Galaxy S26 Ultra build"
    case oneOSPixelosOnyx = "OneOS · PixelOS 17, POCO F7 build"
    case oneOSEvoxGarnet = "OneOS · Evolution X 17, Redmi Note 13 Pro build"
    case android18 = "Android 18 Beta 1 (experimental)"
    case custom = "Custom image"

    var id: String { rawValue }
    /// The name the picker shows: the system first, then the device the
    /// build comes from. `rawValue` stays as it is: installs store it.
    var title: String {
        switch self {
        case .lineage: "LineageOS 24 (default)"
        case .oneOSFindN6: "ColorOS 17 — Find N6"
        case .oneOSFindX9UIn1105: "ColorOS 17 — Find X9 Ultra (India)"
        case .oneOSOxygen17Pad: "ColorOS 17 — OnePlus Pad 4"
        case .oneOSPixelYogi: "Pixel UI — Pixel 11 Fold"
        case .oneOSPixelKodiak: "Pixel UI — Pixel 11 Pro"
        case .oneOSPixelKomodo: "Pixel UI — Pixel 9 Pro XL"
        case .oneOSInfinityx: "Infinity-X 4.1 — Find X9 Ultra"
        case .oneOSHyperosLhasa: "HyperOS — Xiaomi 18 Fold"
        case .oneOSHyperosHongkong: "HyperOS 4 — Global"
        case .oneOSNothingMetroid: "Nothing OS 5.0 — Nothing Phone"
        case .oneOSNothingAsteroids: "Nothing OS 5.0 — Phone (A series)"
        case .oneOSOxygen16: "OxygenOS 16 — OnePlus"
        case .oneOSOriginos7: "OriginOS 7 — vivo"
        case .oneOSLineage24: "LineageOS 24 — OnePlus 15"
        case .oneOSOneui95: "One UI 9.5 — Galaxy S26 Ultra"
        case .oneOSPixelosOnyx: "PixelOS 17 — POCO F7"
        case .oneOSEvoxGarnet: "Evolution X 17 — Redmi Note 13 Pro"
        default: rawValue
        }
    }
    var skin: MysticSkin? { MysticSkin.catalog.first { $0.name == rawValue } }

    struct OneOSImage {
        let filename: String
        let bytes: Int64
        let sha256: String
        let androidMajor: Int

        var mirrors: [URL] {
            ["https://huggingface.co/datasets/fahadalijaved/OneOS-mirror/resolve/main/images/",
             "https://downloads.sourceforge.net/project/oneos-mirror/images/"].map { URL(string: $0)!.appendingPathComponent(filename) }
        }
    }

    // Image identities published in the OneOS v0.5.58 catalog.
    var oneOSImage: OneOSImage? {
        switch self {
        case .oneOSFindN6:
            OneOSImage(filename: "OneOS_ColorOS17_FindN6_Global.img.gz", bytes: 7_213_271_568,
                       sha256: "b3061160ab3fdb37cd491e94c05e41238898320c1a5efb016debabc20991f3ee", androidMajor: 17)
        case .oneOSFindX9UIn1105:
            OneOSImage(filename: "OneOS_ColorOS17_FindX9Ultra_IN_1105.img.gz", bytes: 7_102_560_387,
                       sha256: "43eeb00bcb7105c406d5fe299259fb8e84568c6631e6c8d763bb3ff23b1d0d20", androidMajor: 17)
        case .oneOSPixelYogi:
            OneOSImage(filename: "OneOS_Pixel11Fold_Full_ZFold8.img.gz", bytes: 3_288_346_862,
                       sha256: "8fbe950c47629c439af0807fc6bbb2afa29308c65c215849bcfa7a01f6b9290d", androidMajor: 17)
        case .oneOSPixelKodiak:
            OneOSImage(filename: "OneOS_Pixel11Pro_Full_S26U.img.gz", bytes: 3_266_985_222,
                       sha256: "ee9b6005a086627220841618ea2edaa278c4e153460f7f947fc7fc9dea8d727c", androidMajor: 17)
        case .oneOSPixelKomodo:
            OneOSImage(filename: "OneOS_Pixel9ProXL_Full_S25U.img.gz", bytes: 2_925_465_896,
                       sha256: "b49a3f8e8825241083d564c6e49118e59049f5bc887443e19411909e6d770266", androidMajor: 17)
        case .oneOSInfinityx:
            OneOSImage(filename: "OneOS_InfinityX_FindX9Ultra.img.gz", bytes: 3_321_412_981,
                       sha256: "608bb8602dcc0c85fc80127a2f9713a695508438b8c2d31eef3df25d23109bb5", androidMajor: 17)
        case .oneOSHyperosLhasa:
            OneOSImage(filename: "OneOS_HyperOS_Xiaomi18Fold_ZFold8.img.gz", bytes: 4_666_011_150,
                       sha256: "745e43c2d116c4277af06b65c5d8fbaefec11731dcc23f0c067631fce04554a3", androidMajor: 17)
        case .oneOSHyperosHongkong:
            OneOSImage(filename: "OneOS_HyperOS4_Global.img.gz", bytes: 5_626_496_228,
                       sha256: "c9dbf413b8d4cd14387b2cac68b6d5a62a160c920f7b63dc55f07216828258b7", androidMajor: 17)
        case .oneOSNothingMetroid:
            OneOSImage(filename: "OneOS_NothingOS5_Metroid.img.gz", bytes: 3_276_156_748,
                       sha256: "3026923ea476e998fd1ae828f441937106ffbe8fbaf613a316bce444998997bd", androidMajor: 17)
        case .oneOSNothingAsteroids:
            OneOSImage(filename: "OneOS_NothingOS5_ASeries.img.gz", bytes: 3_065_595_491,
                       sha256: "c64cddcff3c56c21a26c6fdb7350fddaa32b1a9c8b4edebdb713b20f52dce9fe", androidMajor: 17)
        case .oneOSOxygen16:
            OneOSImage(filename: "OneOS_OxygenOS16_CPH2745.img.gz", bytes: 6_169_117_525,
                       sha256: "21e9b1fe37adb0ce4820610f017cdcce6373457c435aa242262b2e4ed214c5f0", androidMajor: 16)
        case .oneOSOxygen17Pad:
            OneOSImage(filename: "OneOS_OxygenOS17_Pad4.img.gz", bytes: 5_823_156_363,
                       sha256: "015852af3c161867f764b47a18008de1d581681e300fac8f358a4e4ed8717183", androidMajor: 17)
        case .oneOSOriginos7:
            OneOSImage(filename: "OneOS_OriginOS7_PD2609MA.img.gz", bytes: 8_548_707_904,
                       sha256: "f55cf849b1c0510d633595bc7d74946c650da628d110a370684e390c8fdb61ad", androidMajor: 17)
        case .oneOSLineage24:
            OneOSImage(filename: "OneOS_LineageOS24_OnePlus15.img.gz", bytes: 1_076_352_597,
                       sha256: "20fdf29d8dae4579b28608b7d94b6355cc720964994a4c130d34bb6568354c33", androidMajor: 17)
        case .oneOSOneui95:
            OneOSImage(filename: "OneOS_OneUI9.5b2_S26Ultra.img.gz", bytes: 7_922_328_828,
                       sha256: "5685da06cd728a086d6c9e663d06bc7e567d8a5d6b9410b08f556610773f46bb", androidMajor: 17)
        case .oneOSPixelosOnyx:
            OneOSImage(filename: "OneOS_PixelOS17_POCOF7.img.gz", bytes: 2_556_059_879,
                       sha256: "4362ae40bb217d9a51934d5e48f6678d460c0152327f74db654f3c4f9930f7ca", androidMajor: 17)
        case .oneOSEvoxGarnet:
            OneOSImage(filename: "OneOS_EvolutionX17_RedmiNote13Pro.img.gz", bytes: 3_224_316_422,
                       sha256: "1eb2c32d932f4c0fbbee8624dcb02251aaa689a5e32c924eadea0d17a2beeb9f", androidMajor: 17)
        default: nil
        }
    }

    /// The `product_family` of the release an install makes: what Home and
    /// the launch accept (`SystemInfo`), from the storage name.
    var releaseFamily: String {
        guard let image = oneOSImage else { return storageName }
        var name = image.filename.lowercased()
        for suffix in [".gz", ".xz", ".img"] where name.hasSuffix(suffix) { name.removeLast(suffix.count) }
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789._-")
        return "custom-oneos-" + String(name.map { allowed.contains($0) ? $0 : "-" })
    }

    var storageName: String {
        switch self {
        case .lineage: "lineage-r33"
        case .lineageGApps: "lineage-gapps"
        case .xos: "xos"
        case .hyperos: "hyperos"
        case .coloros: "coloros"
        case .oneUI: "one-ui"
        case .android18: "custom-android18-beta1"
        case .custom: "custom"
        default: "oneos-" + (oneOSImage?.filename ?? rawValue)
        }
    }
}

nonisolated enum SystemInstallation {
    private static let archiveLimit: UInt64 = 8 * 1024 * 1024 * 1024
    static let diskLimit: UInt64 = 16 * 1024 * 1024 * 1024
    private static let metadataLimit = 1024 * 1024
    private static let chunkSize = 256 * 1024
    static let selectionFile = "selected-os"
    static let officialURL = URL(string: "https://github.com/imxieyi/Kernarium/releases/download/andarium-1.2/Andarium-1.2-19.ipa")!
    static let officialBytes: Int64 = 1_269_242_800
    static let officialRelease = "20261201-los24-r33"
    static let officialSHA256 = "c15d8135aad2e93c397937fca03adb19c67a17e72ffbc9d1d44f7c1d3a0a43d7"
    private static let selectedKey = "andariumSelectedInstalledAndroid"
    static let showPickerKey = "andariumChooseAndroidNextLaunch"

    static func directory(for choice: GuestSystemChoice) -> URL {
        URL.libraryDirectory.appendingPathComponent("AndroidSystems", isDirectory: true)
            .appendingPathComponent(choice.storageName, isDirectory: true)
    }

    static func selection(in folder: URL) -> GuestSystemChoice? {
        guard let data = try? String(contentsOf: folder.appendingPathComponent(selectionFile), encoding: .utf8) else {
            return nil
        }
        return GuestSystemChoice(rawValue: data)
    }

    static var installed: URL? {
        if let value = UserDefaults.standard.string(forKey: selectedKey),
           let choice = GuestSystemChoice(rawValue: value) {
            let folder = directory(for: choice)
            if selection(in: folder) == choice { return folder }
            if choice == .lineage {
                let previous = folder.deletingLastPathComponent().appendingPathComponent("lineage")
                if selection(in: previous) == choice { return previous }
            }
        }
        let legacy = URL.libraryDirectory.appendingPathComponent("InstalledAndroid", isDirectory: true)
        return selection(in: legacy) == nil ? nil : legacy
    }

    static var activeChoice: GuestSystemChoice? { installed.flatMap(selection(in:)) }

    static func select(_ choice: GuestSystemChoice) {
        UserDefaults.standard.set(choice.rawValue, forKey: selectedKey)
        UserDefaults.standard.removeObject(forKey: showPickerKey)
    }

    enum Problem: LocalizedError {
        case address, download, archive, incompatible, checksum, alreadyInstalled
        case invalid(String)

        var errorDescription: String? {
            switch self {
            case .address: "Enter a direct HTTPS link to a system image or ROM ZIP."
            case .download: "The server did not return a usable download."
            case .archive: "Choose an Andarium guest ZIP or a ROM archive containing a single system image."
            case .incompatible: "This image does not match Andarium’s arm64 4 KiB guest format."
            case .checksum: "The download or its system disk failed the integrity check."
            case .alreadyInstalled: "This Android system is already installed."
            case .invalid(let message): message
            }
        }
    }

    static func customURL(_ value: String) throws -> URL {
        guard let url = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
              isHTTPS(url)
        else { throw Problem.address }
        return url
    }

    static func isHTTPS(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.isEmpty == false
            && url.user == nil && url.password == nil
    }

    /// Extract only the files the runtime reads. The destination becomes visible
    /// to the app only after the release has passed validation.
    /// `preverified`: the caller has already matched the archive to the
    /// official digest, so it is not read a second time.
    static func install(_ archive: URL, choice: GuestSystemChoice, at destination: URL, preverified: Bool = false) throws {
        let manager = FileManager.default
        guard !manager.fileExists(atPath: destination.path) else { throw Problem.alreadyInstalled }
        let source = try ZipFileSource(contentsOf: archive)
        guard source.size <= archiveLimit else { throw Problem.archive }
        if choice == .lineage, !preverified, try archiveDigest(archive) != officialSHA256 { throw Problem.checksum }

        let release = try ZipArchive(source: source, checkpoint: { try Task.checkCancellation() })
        let manifests = release.entries.filter {
            $0.name == SystemFolder.manifest || $0.name.hasSuffix("/" + SystemFolder.manifest)
        }
        guard manifests.count == 1, let entry = manifests.first else { throw Problem.archive }
        let prefix = String(entry.name.dropLast(SystemFolder.manifest.count))
        let manifest = try release.data(of: entry, limit: metadataLimit)
        let kind: GuestManifest.Kind = switch choice {
        case .lineage: .official(release: officialRelease)
        case .lineageGApps: .gapps(base: "20261115-los24-r28")
        case .custom: .other(family: nil)
        default: .other(family: choice.storageName)
        }
        guard GuestManifest.fits(manifest, as: kind) else { throw Problem.incompatible }
        // Home reads the same manifest again, so one it cannot read is refused here.
        _ = try SystemInfo(manifest: manifest, appVersion: "")
        let layout = try release.data(of: member(SystemFolder.layout, prefix: prefix, in: release), limit: metadataLimit)
        let identity = try ReleaseIdentity(manifest: manifest, layout: layout)
        let layoutObject = try JSONSerialization.jsonObject(with: layout) as? [String: Any]
        let disk = layoutObject?["system_disk"] as? [String: Any]
        let partitions = disk?["partitions"] as? [[String: Any]] ?? []
        let names = Set(partitions.compactMap { $0["name"] as? String })
        guard layoutObject?["schema_version"] as? Int == 2,
              layoutObject?["sector_size"] as? Int == 512,
              names.isSuperset(of: ["init_boot", "recovery", "system", "vendor"])
        else { throw Problem.incompatible }
        guard identity.minimumGiB <= identity.defaultGiB,
              identity.defaultGiB <= identity.maximumGiB,
              !identity.isUnsignedProof
        else { throw Problem.incompatible }

        var stage = destination.deletingLastPathComponent()
            .appendingPathComponent(".android-install-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: stage) }
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try stage.setResourceValues(attributes)

        let paths: [(String, UInt64)] = [
            (SystemFolder.manifest, UInt64(metadataLimit)), (SystemFolder.layout, UInt64(metadataLimit)),
            (SystemFolder.commandLine, UInt64(metadataLimit)), (SystemFolder.systemDisk, diskLimit),
        ]
        for (path, limit) in paths {
            let digest = try extract(path, prefix: prefix, from: release, into: stage, limit: limit)
            if path == SystemFolder.systemDisk, digest != identity.systemDiskSHA256 {
                throw Problem.checksum
            }
        }

        // Only the pinned upstream archive is trusted to supply a patched ramdisk.
        if choice == .lineage, let root = RootRelease(manifest: manifest) {
            for path in [RootRelease.bootImage, root.apkPath] {
                _ = try extract(path, prefix: prefix, from: release, into: stage, limit: 128 * 1024 * 1024)
            }
        }
        _ = try SystemFolder.release(in: stage)
        let diskFile = try FileHandle(forReadingFrom: stage.appendingPathComponent(SystemFolder.systemDisk))
        defer { try? diskFile.close() }
        try diskFile.seek(toOffset: 512)
        guard try diskFile.read(upToCount: 8) == Data("EFI PART".utf8) else { throw Problem.incompatible }
        try choice.rawValue.write(to: stage.appendingPathComponent(selectionFile), atomically: true, encoding: .utf8)
        try Task.checkCancellation()
        try manager.moveItem(at: stage, to: destination)
    }

    private static func member(_ path: String, prefix: String, in archive: ZipArchive) throws -> ZipEntry {
        guard let entry = archive.entry(named: prefix + path), !entry.isDirectory, entry.size > 0 else {
            throw Problem.archive
        }
        return entry
    }

    private static func extract(
        _ path: String, prefix: String, from archive: ZipArchive, into directory: URL, limit: UInt64
    ) throws -> String {
        let entry = try member(path, prefix: prefix, in: archive)
        guard entry.size <= limit else { throw Problem.archive }
        let file = directory.appendingPathComponent(path)
        let manager = FileManager.default
        try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard manager.createFile(atPath: file.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: file)
        defer { try? output.close() }
        let reader = try archive.reader(for: entry, capacity: chunkSize)
        var hash = SHA256()
        while try SystemImageImport.drained({
            guard let bytes = try reader.read(upTo: chunkSize) else { return false }
            try output.write(contentsOf: bytes)
            hash.update(data: bytes)
            return true
        }) {}
        return hex(hash.finalize())
    }

    static func archiveDigest(_ file: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        var digest = SHA256()
        while try SystemImageImport.drained({
            guard let bytes = try input.read(upToCount: chunkSize), !bytes.isEmpty else { return false }
            try Task.checkCancellation()
            digest.update(data: bytes)
            return true
        }) {}
        return hex(digest.finalize())
    }

    private static func hex(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

struct SystemSetupView: View {
    var canReturn: Bool
    var didInstall: () -> Void

    @State private var choice = SystemInstallation.activeChoice ?? .lineage
    @State private var customAddress = ""
    @State private var picking = false
    @State private var job: Task<Void, Never>?
    @State private var progress = GuestSystemInstallProgress.working("Preparing…")
    @State private var error: String?
    /// Bumped when kept install files are removed, so the screen reads them again.
    @State private var keptRevision = 0

    /// LineageOS, the OneOS builds by name, then a custom image. The MysticGSI
    /// skins are offered no more; one that is installed stays listed.
    private var available: [GuestSystemChoice] {
        let oneOS = GuestSystemChoice.allCases.filter { $0.oneOSImage != nil }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return [.lineage, .android18] + oneOS + (choice.skin != nil ? [choice] : []) + [.custom]
    }
    private var displayedChoice: GuestSystemChoice { choice == .lineageGApps ? .lineage : choice }
    private var alreadyInstalled: Bool {
        SystemInstallation.selection(in: SystemInstallation.directory(for: choice)) == choice
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Operating system", selection: Binding(get: { displayedChoice }, set: { choice = $0 })) {
                        ForEach(available) { Text($0.title).tag($0) }
                    }
                    .disabled(job != nil)
                } footer: {
                    if displayedChoice == .lineage {
                        Text("Downloads the official LineageOS 24 r33 guest on request. About 1.27 GB.")
                    } else if choice == .android18 {
                        Text("Imports Google’s ARM64 preview using the LineageOS r33 boot and vendor partitions.")
                    } else if let image = choice.oneOSImage {
                        Text("Experimental OneOS guest. Downloads \(byteCount(image.bytes)) and uses Andarium’s stock boot and vendor partitions.")
                    } else if let skin = choice.skin {
                        Text("Downloads the \(skin.name) image from MysticGSI and uses LineageOS r33 for the guest’s boot and vendor partitions.")
                    } else {
                        Text("Choose a local system image or ROM ZIP, or enter a direct HTTPS download URL.")
                    }
                }
                if displayedChoice == .lineage {
                    Section {
                        Toggle("GApps", isOn: Binding(
                            get: { choice == .lineageGApps },
                            set: { enabled in
                                choice = enabled ? .lineageGApps : .lineage
                                error = nil
                            }
                        ))
                        .disabled(job != nil)
                    } footer: {
                        Text("LineageOS keeps separate Android apps and data with GApps on or off.")
                    }
                }
                if choice == .custom, !alreadyInstalled {
                    Section("Custom image") {
                        Button("Choose from Files", systemImage: "folder") { picking = true }
                            .disabled(job != nil)
                        TextField("https://", text: $customAddress)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .disabled(job != nil)
                    }
                }
                Section {
                    if let job {
                        installProgress
                        Button("Cancel", role: .cancel) { job.cancel() }
                    } else if alreadyInstalled {
                        Button("Use installed system") { finish(choice) }
                        if choice.oneOSImage != nil || choice.skin != nil {
                            Button("Download and reinstall system image") { start() }
                        }
                    } else if choice == .android18 {
                        Link("Download the ARM64 GSI from Google", destination: URL(string: "https://developer.android.com/about/versions/18/gsi-release-notes#downloads")!)
                        Button("Import Android 18 ARM64 ZIP", systemImage: "folder") { picking = true }
                    } else if choice == .lineageGApps {
                        Button("Import LineageOS with GApps", systemImage: "folder") { picking = true }
                        Text("Choose an Andarium guest ZIP built from LineageOS r28 with GApps included.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else if resumable, choice != .custom {
                        Button("Resume install", systemImage: "arrow.clockwise") { start() }
                    } else {
                        Button("Download and install") { start() }
                            .disabled(choice == .custom && customAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let error { Text(error).foregroundStyle(.red) }
                }
                if job == nil, !alreadyInstalled {
                    keptSection
                }
                if job == nil, let log = InstallLog.read() {
                    Section {
                        NavigationLink {
                            InstallLogView(text: log)
                        } label: {
                            Label("Install log", systemImage: "doc.text.magnifyingglass")
                        }
                        if let previous = try? String(contentsOf: InstallLog.previous, encoding: .utf8) {
                            NavigationLink("Previous install log") { InstallLogView(text: previous) }
                        }
                    } footer: {
                        Text("Each step of the last install, with the memory and storage it had. Share it when an install fails or Andarium closes during one.")
                    }
                }
            }
            .navigationTitle("Choose Android")
            .toolbar {
                if canReturn {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Keep current system") {
                            UserDefaults.standard.removeObject(forKey: SystemInstallation.showPickerKey)
                            didInstall()
                        }
                        .disabled(job != nil)
                    }
                }
            }
            .documentCopyPicker(isPresented: $picking, types: [.item]) { result in
                switch result {
                case .success(let copies):
                    guard let source = copies.urls.first else { return }
                    start(local: source, keep: copies.folder)
                case .failure(let failure):
                    error = failure.localizedDescription
                }
            }
        }
    }

    /// What the last attempt at this system finished; a retry skips it.
    private var keptWork: InstallWork? {
        _ = keptRevision
        let work = InstallWork(for: choice)
        return work.keptSteps.isEmpty ? nil : work
    }

    private var resumable: Bool { keptWork != nil }

    @ViewBuilder private var keptSection: some View {
        let others = { _ = keptRevision; return InstallWork.otherBytes(than: choice) }()
        if let work = keptWork {
            Section {
                Button("Start over", systemImage: "trash", role: .destructive) {
                    work.discard()
                    keptRevision += 1
                }
            } header: {
                Text("Kept from the last attempt")
            } footer: {
                Text("\(Self.keptWords(work.keptSteps)) (\(byteCount(Int64(clamping: work.bytes)))). Resume goes on from the step that failed. Start over deletes these files.")
            }
        }
        if others > 0 {
            Section {
                Button("Delete files kept for other systems", systemImage: "trash", role: .destructive) {
                    InstallWork.discardOthers(than: choice)
                    keptRevision += 1
                }
            } footer: {
                Text("Unfinished installs of other systems hold \(byteCount(Int64(clamping: others))).")
            }
        }
    }

    private static func keptWords(_ steps: [InstallWork.Step]) -> String {
        let words = steps.compactMap { step -> String? in
            switch step {
            case .source: nil
            case .download: "the download"
            case .base: "the LineageOS base"
            case .zip: "the extracted system image"
            case .unpacked: "the unpacked image"
            case .disk: "the written system disk"
            case .hashed: "the disk check"
            }
        }
        let joined = ListFormatter.localizedString(byJoining: words)
        return joined.prefix(1).uppercased() + joined.dropFirst()
    }

    @ViewBuilder private var installProgress: some View {
        switch progress {
        case .working(let label):
            ProgressView(label)
        case .step(let label, let fraction):
            ProgressView(value: fraction) {
                HStack {
                    Text(label)
                    Spacer()
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        case .downloading(let label, let received, let total, let speed):
            VStack(alignment: .leading, spacing: 8) {
                if let total {
                    ProgressView(value: Double(min(received, total)), total: Double(total)) { Text(label) }
                } else {
                    ProgressView(label)
                }
                HStack {
                    if let total {
                        Text("\(byteCount(received)) of \(byteCount(total))")
                    } else {
                        Text("\(byteCount(received)) downloaded")
                    }
                    Spacer()
                    if let speed {
                        Text("\(byteCount(speed))/s")
                            .accessibilityLabel("\(byteCount(speed)) per second")
                    }
                }
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }

    private func byteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func finish(_ selected: GuestSystemChoice) {
        SystemInstallation.select(selected)
        didInstall()
    }

    private func start(local: URL? = nil, keep folder: PickedFolder? = nil) {
        let selected = choice
        let address = customAddress
        let destination = SystemInstallation.directory(for: selected)
        error = nil
        progress = .working("Preparing…")
        // A locked phone stops the download.
        UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            defer {
                UIApplication.shared.isIdleTimerDisabled = false
                withExtendedLifetime(folder) {}
                job = nil
                keptRevision += 1
            }
            do {
                try await GuestSystemInstaller.install(selected, address: address, local: local, at: destination) { update in
                    progress = update
                }
                finish(selected)
            } catch {
                if !Task.isCancelled {
                    self.error = error is ZipError ? SystemInstallation.Problem.archive.localizedDescription
                        : error.localizedDescription
                }
            }
        }
    }
}

extension AppEntry {
    /// Interrupted installs hold gigabytes; a harness launch leaves the person's alone.
    func sweepInstallLeftovers() {
        guard overrides.isEmpty, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        // Listed before an install can begin, so that none of its own is in it.
        let leftovers = SystemImageImport.leftovers()
        Task.detached(priority: .utility) {
            for leftover in leftovers { try? FileManager.default.removeItem(at: leftover) }
        }
    }

    @MainActor
    func presentSystemSetup(in window: UIWindow, onInstall: @escaping () -> Void) -> Bool {
        let installed = SystemInstallation.installed != nil
            || Bundle.main.url(forResource: SystemFolder.name, withExtension: nil) != nil
        guard (!installed || UserDefaults.standard.bool(forKey: SystemInstallation.showPickerKey)),
              overrides.isEmpty, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        else { return false }
        window.rootViewController = UIHostingController(rootView: SystemSetupView(canReturn: installed, didInstall: onInstall))
        return true
    }
}
