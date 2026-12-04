// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// What an install of one system keeps between attempts, so that a retry of
/// the same system goes on from the step that failed instead of the first.
///
/// Each system has its own folder (`Library/AndroidSystemInstalls/<storage
/// name>`, out of backups). A finished step leaves a marker file there, with
/// the name of what it made where it made a file. A marker is written only
/// after its step's file is whole, and taken away before a step changes a
/// file a marker vouches for, so a process ended at any moment leaves only
/// markers that are true. The folder goes when the install succeeds, when the
/// person starts over, or when a retry is for another source (another image,
/// address or file).
nonisolated struct InstallWork {
    enum Step: String, CaseIterable {
        /// The source the steps below were made from.
        case source
        /// The downloaded image is whole and its checksum matched.
        case download
        /// The LineageOS r33 base is installed into `base`.
        case base
        /// The system image is extracted from the ROM ZIP: the file named.
        case zip
        /// The image is unpacked: the file named.
        case unpacked
        /// The system disk is written into `stage`, with its layout.
        case disk
        /// The system disk is hashed: the digest; the layout in `stage` holds the partitions'.
        case hashed
    }

    static let root = URL.libraryDirectory.appendingPathComponent("AndroidSystemInstalls", isDirectory: true)

    let folder: URL

    init(for choice: GuestSystemChoice) {
        folder = Self.root.appendingPathComponent(choice.storageName, isDirectory: true)
    }

    func file(_ name: String) -> URL { folder.appendingPathComponent(name) }

    private func marker(_ step: Step) -> URL { folder.appendingPathComponent(".done-" + step.rawValue) }

    /// What the step recorded when it finished, or nil when it has not.
    func value(_ step: Step) -> String? {
        try? String(contentsOf: marker(step), encoding: .utf8)
    }

    func done(_ step: Step) -> Bool { value(step) != nil }

    func mark(_ step: Step, _ value: String = "") throws {
        try value.write(to: marker(step), atomically: true, encoding: .utf8)
    }

    func clear(_ step: Step) {
        try? FileManager.default.removeItem(at: marker(step))
    }

    /// Opens the folder for an attempt from `source`. What an attempt from
    /// another source left is removed first.
    func prepare(source: String) throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: folder.path), value(.source) != source {
            try manager.removeItem(at: folder)
        }
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        var excluded = URLResourceValues()
        excluded.isExcludedFromBackup = true
        var root = Self.root
        try? root.setResourceValues(excluded)
        var own = folder
        try own.setResourceValues(excluded)
        if !done(.source) { try mark(.source, source) }
    }

    func discard() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// The finished steps a retry would skip, in order, for setup and the log.
    var keptSteps: [Step] {
        Step.allCases.filter { $0 != .source && done($0) }
    }

    /// The storage the folder holds.
    var bytes: UInt64 { Self.allocated(in: folder) }

    /// The storage held by the kept work of every system but `choice`.
    static func otherBytes(than choice: GuestSystemChoice) -> UInt64 {
        let own = InstallWork(for: choice).folder.standardizedFileURL
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.filter { $0.standardizedFileURL != own }.reduce(0) { $0 + allocated(in: $1) }
    }

    /// Removes the kept work of every system but `choice`.
    static func discardOthers(than choice: GuestSystemChoice) {
        let own = InstallWork(for: choice).folder.standardizedFileURL
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where folder.standardizedFileURL != own {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private static func allocated(in folder: URL) -> UInt64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return 0 }
        var total: UInt64 = 0
        for case let url as URL in walk {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += UInt64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}
