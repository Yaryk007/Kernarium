// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import Foundation
import SwiftUI

/// What the guest's console printed in the last run, kept across launches so
/// that a boot that loops or ends the application can still be read: the
/// kernel's and init's lines, and the run's own events (a restart in place,
/// the run's end) between them. A run starts the file anew; the run before it
/// stays as the previous file. A file that reaches `limit` is set aside as the
/// previous one and the run goes on in a new file.
///
/// Each chunk is written as it comes, with no buffer of the application's own,
/// so what the system had by the time the process ended is in the file.
nonisolated enum BootLog {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs", isDirectory: true)
    static let current = folder.appendingPathComponent("boot.log")
    static let previous = folder.appendingPathComponent("boot-previous.log")
    static let limit = 4 << 20
    private static let continued = "== Continued from the previous file"

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var handle: FileHandle?
        var written = 0
    }
    private static let state = State()

    /// Where the run's session record is, relative to the home folder, which
    /// moves between installs of the application.
    private static let recordKey = "andariumBootLogSessionRecord"

    /// A run begins: the last run's file becomes the previous one. The
    /// runtime's session record of the run (`session_record.hpp`) says how it
    /// ended even when the process did not live to say it: the log shows it.
    static func begin(sessionRecord: URL? = nil) {
        let home = NSHomeDirectory()
        if let path = sessionRecord?.path, path.hasPrefix(home) {
            UserDefaults.standard.set(String(path.dropFirst(home.count)), forKey: recordKey)
        } else {
            UserDefaults.standard.removeObject(forKey: recordKey)
        }
        state.lock.withLock {
            openLocked(header: "== Andarium run started \(Date().formatted(.iso8601)), \(appVersion())")
        }
    }

    static func append(_ data: Data) {
        state.lock.withLock {
            guard let handle = state.handle else { return }
            try? handle.write(contentsOf: data)
            state.written += data.count
            if state.written >= limit { openLocked(header: continued) }
        }
    }

    /// A line of the run's own, between the console's.
    static func note(_ text: String) {
        append(Data("\n== \(text) [\(Date().formatted(.iso8601.time(includingFractionalSeconds: true)))]\n".utf8))
    }

    static func end(_ text: String = "Run ended") {
        note(text)
        state.lock.withLock {
            try? state.handle?.close()
            state.handle = nil
        }
    }

    /// The last run's text: the current file, with the previous one before it
    /// when the run went on into the current file.
    static func read() -> String? {
        guard let now = try? String(contentsOf: current, encoding: .utf8), !now.isEmpty else { return nil }
        var text = now
        if now.hasPrefix(continued), let before = try? String(contentsOf: previous, encoding: .utf8) {
            text = before + "\n" + now
        }
        if let record = sessionRecord() {
            text += "\n\n== How the run ended: the runtime's session record ==\n" + record + "\n"
        }
        return text
    }

    /// The record of the last run, unless a run that is going on rewrites it.
    private static func sessionRecord() -> String? {
        guard state.lock.withLock({ state.handle == nil }),
              let relative = UserDefaults.standard.string(forKey: recordKey),
              let data = try? Data(contentsOf: URL(fileURLWithPath: NSHomeDirectory() + relative)) else { return nil }
        var text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        // The start's own record, beside it: the engine the run used.
        let start = URL(fileURLWithPath: NSHomeDirectory() + relative).deletingLastPathComponent()
            .appendingPathComponent(BugReportAttachments.startRecord)
        if let started = try? String(contentsOf: start, encoding: .utf8) {
            text += "\n\n== The start's record ==\n" + started.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text.isEmpty ? nil : text
    }

    private static func openLocked(header: String) {
        let manager = FileManager.default
        try? state.handle?.close()
        state.handle = nil
        state.written = 0
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        try? manager.removeItem(at: previous)
        try? manager.moveItem(at: current, to: previous)
        guard manager.createFile(atPath: current.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: current) else { return }
        state.handle = handle
        let line = Data((header + "\n").utf8)
        try? handle.write(contentsOf: line)
        state.written = line.count
    }

    private static func appVersion() -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Andarium \(version) (\(build)), iOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
    }
}

/// A log's text, scrollable both ways and selectable, with Share.
struct LogTextView: View {
    let title: String
    let text: String

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            Text(verbatim: text)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: text, subject: Text(verbatim: "Andarium \(title.lowercased())")) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
    }
}

/// Home's row for the last run's boot log, which opens it in a sheet.
struct BootLogRow: View {
    @State private var text: String?

    var body: some View {
        SystemRow(
            symbol: "doc.text", title: String(localized: "Boot log"),
            subtitle: String(localized: "What Android printed in the last run"),
            button: SystemRowButton(
                title: SystemRowButton.view, identifier: "home-boot-log",
                accessibilityName: String(localized: "View boot log"),
                action: { text = BootLog.read() ?? String(localized: "No run has printed anything yet.") }
            )
        )
        .sheet(isPresented: Binding(get: { text != nil }, set: { if !$0 { text = nil } })) {
            NavigationStack {
                LogTextView(title: String(localized: "Boot log"), text: text ?? "")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { text = nil }
                        }
                    }
            }
        }
    }
}

/// Whether the logs window floats over Andarium's screens. On until the
/// person turns it off on Home.
enum LogsWindowPreference {
    static let key = "andarium.logsWindow"

    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// Home's switch for the logs window.
struct LogsWindowRow: View {
    @AppStorage(LogsWindowPreference.key) private var isOn = true

    var body: some View {
        OptionRow(
            title: String(localized: "Logs window"), symbol: "text.alignleft",
            detail: String(localized: "Live boot, app and install logs over every screen")
        ) {
            Toggle("Logs window", isOn: $isOn)
                .labelsHidden()
                .accessibilityIdentifier("home-logs-window")
        }
    }
}
