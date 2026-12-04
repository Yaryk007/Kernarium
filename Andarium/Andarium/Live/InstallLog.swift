// SPDX-License-Identifier: GPL-2.0-or-later

import Darwin
import Foundation
import os
import SwiftUI

/// A plain text record of the latest system install, kept across launches.
/// Each line is written to the file before the step it names, with the
/// process's memory and the free storage, so an install that the system ends
/// (memory or storage pressure leaves no crash report) still shows how far it
/// came and what it had. Setup's "Install log" shows and shares it.
nonisolated enum InstallLog {
    static let url: URL = {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs", isDirectory: true)
        return folder.appendingPathComponent("install.log")
    }()
    static let finishedMarker = "== Install finished"
    static let failedMarker = "== Install failed"
    static let cancelledMarker = "== Install cancelled"

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var handle: FileHandle?
        var lastFraction: [String: Int] = [:]
    }
    private static let state = State()

    /// Starts a new log for one install, replacing the last one.
    static func begin(_ title: String) {
        state.lock.lock()
        defer { state.lock.unlock() }
        try? state.handle?.close()
        state.handle = nil
        state.lastFraction = [:]
        let manager = FileManager.default
        try? manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard manager.createFile(atPath: url.path, contents: nil) else { return }
        state.handle = try? FileHandle(forWritingTo: url)
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        let total = ByteCountFormatter.string(
            fromByteCount: Int64(clamping: ProcessInfo.processInfo.physicalMemory), countStyle: .memory)
        writeLocked("== Install of \(title)")
        writeLocked("Andarium \(version), \(machine()), iOS \(system), \(total) RAM")
    }

    /// One line, written and flushed before the caller goes on.
    static func note(_ text: String) {
        state.lock.lock()
        defer { state.lock.unlock() }
        writeLocked(text)
    }

    /// A step that reports fractions logs each tenth once, per step.
    static func progress(_ fraction: Double, _ step: String) {
        let tenth = Int((min(max(fraction, 0), 1) * 10).rounded(.down))
        state.lock.lock()
        defer { state.lock.unlock() }
        guard state.lastFraction[step] != tenth else { return }
        state.lastFraction[step] = tenth
        writeLocked("\(step): \(tenth * 10)%")
    }

    static func record(_ update: GuestSystemInstallProgress) {
        switch update {
        case .working(let label): note(label)
        case .step: break // the step logs its own tenths (`progress`)
        case .downloading(let label, let received, let total, _):
            if let total, total > 0 {
                progress(Double(received) / Double(total), label)
            } else {
                progress(0, label)
            }
        }
    }

    static func finish(_ error: (any Error)?) {
        if let error {
            if error is CancellationError { note(cancelledMarker) }
            else { note("\(failedMarker): \(error.localizedDescription) [\(String(reflecting: error))]") }
        } else {
            note(finishedMarker)
        }
        state.lock.lock()
        defer { state.lock.unlock() }
        try? state.handle?.close()
        state.handle = nil
    }

    /// The log as it is on disk, with a closing line when it stops mid-step:
    /// the process ended before the install did.
    static func read() -> String? {
        guard let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty else { return nil }
        let last = text.split(separator: "\n").last.map(String.init) ?? ""
        let ended = [finishedMarker, failedMarker, cancelledMarker].contains { last.contains($0) }
        let running = state.lock.withLock { state.handle != nil }
        guard !ended, !running else { return text }
        return text + "== The install stopped after the line above without finishing: iOS ended Andarium "
            + "(often for using too much memory or running out of storage), or it was closed.\n"
    }

    private static func writeLocked(_ text: String) {
        guard let handle = state.handle else { return }
        let line = "[\(timestamp())] \(text) | \(resources())\n"
        try? handle.write(contentsOf: Data(line.utf8))
        try? handle.synchronize()
    }

    private static func timestamp() -> String {
        Date().formatted(.iso8601.time(includingFractionalSeconds: true))
    }

    /// The process's footprint, what it may still use before the system ends
    /// it, and the free storage of the volume the installs use.
    private static func resources() -> String {
        func size(_ bytes: UInt64, _ style: ByteCountFormatter.CountStyle) -> String {
            ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: style)
        }
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let read = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        let used = read == KERN_SUCCESS ? size(info.phys_footprint, .memory) : "?"
        let left = size(UInt64(os_proc_available_memory()), .memory)
        let free = SystemImageImport.installableBytes(at: URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true))
        return "memory \(used) used, \(left) left | storage \(size(free, .file)) free"
    }

    private static func machine() -> String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

/// The last install's log, as setup shows it, with a way to share the file.
struct InstallLogView: View {
    let text: String

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            Text(verbatim: text)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Install log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: text, subject: Text(verbatim: "Andarium install log")) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}
