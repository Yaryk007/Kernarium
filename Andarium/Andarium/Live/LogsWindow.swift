// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import Darwin
import Foundation
import SwiftUI
import UIKit

/// The process's own standard output and error, kept in a file beside the
/// boot log: Andarium's lines and the runtime's (`Kernarium: …`), which say
/// why a start failed when the guest's console has nothing. Every byte still
/// reaches the original descriptors, so Xcode and a harness see what they did.
nonisolated enum AppConsoleLog {
    static let current = BootLog.folder.appendingPathComponent("app.log")
    static let previous = BootLog.folder.appendingPathComponent("app-previous.log")
    private static let limit = 4 << 20

    private final class Sink: @unchecked Sendable {
        let lock = NSLock()
        var handle: FileHandle?
        var written = 0
        var started = false
    }
    private static let sink = Sink()

    /// Starts once per process; later calls do nothing.
    static func start() {
        let begin = sink.lock.withLock { () -> Bool in
            guard !sink.started else { return false }
            sink.started = true
            return true
        }
        guard begin else { return }
        let manager = FileManager.default
        try? manager.createDirectory(at: BootLog.folder, withIntermediateDirectories: true)
        try? manager.removeItem(at: previous)
        try? manager.moveItem(at: current, to: previous)
        openFile(header: "== Andarium process started \(Date().formatted(.iso8601))")
        // A pipe is block buffered by the C library: keep lines whole and prompt.
        setvbuf(stdout, nil, _IOLBF, 0)
        setvbuf(stderr, nil, _IONBF, 0)
        for descriptor in [STDOUT_FILENO, STDERR_FILENO] { tee(descriptor) }
    }

    private static func openFile(header: String) {
        let manager = FileManager.default
        guard manager.createFile(atPath: current.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: current) else { return }
        let line = Data((header + "\n").utf8)
        try? handle.write(contentsOf: line)
        sink.handle = handle
        sink.written = line.count
    }

    private static func tee(_ descriptor: Int32) {
        let original = dup(descriptor)
        var ends: [Int32] = [0, 0]
        guard original >= 0 else { return }
        guard pipe(&ends) == 0 else {
            close(original)
            return
        }
        guard dup2(ends[1], descriptor) >= 0 else {
            close(ends[0])
            close(ends[1])
            close(original)
            return
        }
        close(ends[1])
        let input = ends[0]
        let thread = Thread {
            defer {
                close(input)
                close(original)
            }
            var buffer = [UInt8](repeating: 0, count: 16 * 1024)
            while true {
                let count = buffer.withUnsafeMutableBytes { read(input, $0.baseAddress, $0.count) }
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { break }
                buffer.withUnsafeBytes { bytes in
                    var offset = 0
                    while offset < count {
                        let sent = write(original, bytes.baseAddress! + offset, count - offset)
                        if sent <= 0 { break }
                        offset += sent
                    }
                }
                let data = Data(buffer[0..<count])
                sink.lock.withLock {
                    try? sink.handle?.write(contentsOf: data)
                    sink.written += count
                    if sink.written >= limit {
                        try? sink.handle?.close()
                        sink.handle = nil
                        try? FileManager.default.removeItem(at: previous)
                        try? FileManager.default.moveItem(at: current, to: previous)
                        openFile(header: "== Continued from the previous file")
                    }
                }
            }
        }
        thread.name = "Andarium console log"
        thread.qualityOfService = .utility
        thread.start()
    }
}

/// One log the window shows.
enum LogsWindowSource: String, CaseIterable, Identifiable {
    case boot = "Boot"
    case app = "App"
    case install = "Install"

    var id: String { rawValue }

    func files(previousRun: Bool) -> [URL] {
        switch self {
        case .boot: previousRun ? [BootLog.previous] : [BootLog.current]
        case .app: previousRun ? [AppConsoleLog.previous] : [AppConsoleLog.current]
        case .install: previousRun ? [InstallLog.previous] : [InstallLog.url]
        }
    }

    var empty: String {
        switch self {
        case .boot: "Nothing from Android's console yet. It fills in as a start boots."
        case .app: "Nothing from Andarium or the runtime yet."
        case .install: "No system install has run yet."
        }
    }
}

/// The last part of a log file, as text: a log of megabytes stays responsive.
nonisolated enum LogTail {
    static let bytes: UInt64 = 192 * 1024

    static func read(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let end = try? handle.seekToEnd() else { return nil }
        let start = end > bytes ? end - bytes : 0
        guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd(), !data.isEmpty else {
            return nil
        }
        var text = String(decoding: data, as: UTF8.self)
        if start > 0, let newline = text.firstIndex(of: "\n") {
            text = "… (earlier lines are in the full log)\n" + text[text.index(after: newline)...]
        }
        return clean(text)
    }

    /// Without terminal colour codes and carriage returns.
    static func clean(_ text: String) -> String {
        text.replacing(#/\x1B\[[0-9;?]*[A-Za-z]/#, with: "").replacing("\r\n", with: "\n").replacing("\r", with: "\n")
    }
}

@Observable
final class LogsWindowState {
    var expanded = false
    var source = LogsWindowSource.boot
    var previousRun = false
    var follow = true
    var text = ""
    var copied = false
    /// Set by the window: it resizes and moves to fit what is shown.
    var onLayoutChange: () -> Void = {}

    func refresh() {
        let files = source.files(previousRun: previousRun)
        let text = files.compactMap(LogTail.read).joined(separator: "\n")
        let shown = text.isEmpty ? source.empty : text
        if shown != self.text { self.text = shown }
    }
}

/// A window of its own over Andarium's, on every screen: setup, Home and the
/// running guest. Folded, it is a small pill; open, a panel with the live boot
/// console, the process's own output and the install log. Drag it by its bar.
/// Home's "Logs window" switch shows or hides it.
final class LogsOverlayWindow: UIWindow {
    private let state = LogsWindowState()
    private var timer: Timer?
    private var dragStart: (finger: CGPoint, origin: CGPoint)?
    private var defaultsObserver: NSObjectProtocol?
    private let dragGate = DragGate()

    /// The folded pill moves from anywhere on it; the panel from its bar, so
    /// that the text still scrolls.
    private final class DragGate: NSObject, UIGestureRecognizerDelegate {
        var allows: (UIGestureRecognizer) -> Bool = { _ in true }
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { allows(gesture) }
    }

    init(scene: UIWindowScene) {
        super.init(windowScene: scene)
        windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        backgroundColor = .clear
        let host = UIHostingController(rootView: LogsPanel(state: state))
        host.view.backgroundColor = .clear
        host.sizingOptions = []
        rootViewController = host
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        pan.cancelsTouchesInView = false
        dragGate.allows = { [weak self] pan in
            guard let self else { return false }
            return !self.state.expanded || pan.location(in: self).y < 46
        }
        pan.delegate = dragGate
        host.view.addGestureRecognizer(pan)
        state.onLayoutChange = { [weak self] in self?.fit(keepingTop: true) }
        let screen = scene.coordinateSpace.bounds
        frame = CGRect(x: screen.maxX - 100, y: screen.midY - 120, width: 92, height: 34)
        fit(keepingTop: true)
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyPreference() }
        }
        applyPreference()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    isolated deinit {
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        timer?.invalidate()
    }

    private func applyPreference() {
        let shown = LogsWindowPreference.isOn
        guard shown == isHidden else { return }
        isHidden = !shown
        timer?.invalidate()
        timer = nil
        guard shown else { return }
        state.refresh()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state.expanded else { return }
                self.state.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Touches outside the pill or the panel go to Andarium's window.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        clamp()
    }

    private var screenBounds: CGRect {
        windowScene?.coordinateSpace.bounds ?? UIScreen.main.bounds
    }

    private func fit(keepingTop: Bool) {
        let screen = screenBounds
        let size: CGSize = state.expanded
            ? CGSize(width: min(screen.width - 16, 560), height: min(screen.height * 0.55, 460))
            : CGSize(width: 92, height: 34)
        var next = CGRect(origin: frame.origin, size: size)
        // Opening keeps the pill's trailing edge where it was, when it can.
        if state.expanded, frame.width < size.width { next.origin.x = frame.maxX - size.width }
        if !state.expanded, frame.width > size.width { next.origin.x = frame.maxX - size.width }
        frame = next
        clamp()
    }

    private func clamp() {
        let screen = screenBounds.insetBy(dx: 4, dy: 4)
        guard screen.width > 0, screen.height > 0 else { return }
        var next = frame
        next.size.width = min(next.width, screen.width)
        next.size.height = min(next.height, screen.height)
        next.origin.x = min(max(next.minX, screen.minX), screen.maxX - next.width)
        next.origin.y = min(max(next.minY, screen.minY), screen.maxY - next.height)
        if next != frame { frame = next }
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        // In the scene's space: the window moves under the finger.
        let finger = convert(pan.location(in: self), to: windowScene?.coordinateSpace ?? coordinateSpace)
        switch pan.state {
        case .began:
            dragStart = (finger, frame.origin)
        case .changed:
            guard let start = dragStart else { return }
            frame.origin = CGPoint(x: start.origin.x + finger.x - start.finger.x,
                                   y: start.origin.y + finger.y - start.finger.y)
            clamp()
        default:
            dragStart = nil
        }
    }
}

/// What the window draws.
struct LogsPanel: View {
    @Bindable var state: LogsWindowState

    var body: some View {
        Group {
            if state.expanded { panel } else { pill }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
    }

    private var pill: some View {
        Button {
            state.expanded = true
            state.refresh()
            state.onLayoutChange()
        } label: {
            Label("Logs", systemImage: "text.alignleft")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.75), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.25)))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open the logs window")
    }

    private var panel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Picker("Log", selection: $state.source) {
                    ForEach(LogsWindowSource.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .onChange(of: state.source) { state.refresh() }
                Button {
                    state.expanded = false
                    state.onLayoutChange()
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Fold the logs window")
            }
            .padding(8)
            LogTextArea(text: state.text, follow: state.follow)
            HStack(spacing: 14) {
                Toggle("Last run", isOn: $state.previousRun)
                    .toggleStyle(.button)
                    .onChange(of: state.previousRun) { state.refresh() }
                Toggle("Follow", isOn: $state.follow).toggleStyle(.button)
                Spacer()
                Button(state.copied ? "Copied" : "Copy all", systemImage: "doc.on.doc") {
                    UIPasteboard.general.string = fullText()
                    state.copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        state.copied = false
                    }
                }
            }
            .font(.footnote)
            .padding(8)
        }
        .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.2)))
        .foregroundStyle(.white)
    }

    /// Copy takes the whole file, not only the part shown.
    private func fullText() -> String {
        if state.source == .boot, !state.previousRun, let whole = BootLog.read() { return whole }
        if state.source == .install, !state.previousRun, let whole = InstallLog.read() { return whole }
        let text = state.source.files(previousRun: state.previousRun)
            .compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
        return text.isEmpty ? state.text : LogTail.clean(text)
    }
}

/// A read-only text view that keeps to the newest line while following.
private struct LogTextArea: UIViewRepresentable {
    let text: String
    let follow: Bool

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.backgroundColor = .clear
        view.textColor = .white
        view.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        view.textContainerInset = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        view.alwaysBounceVertical = true
        view.dataDetectorTypes = []
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        guard view.text != text else { return }
        let offset = view.contentOffset
        view.text = text
        if follow {
            view.layoutIfNeeded()
            let bottom = max(0, view.contentSize.height - view.bounds.height + view.contentInset.bottom)
            view.setContentOffset(CGPoint(x: 0, y: bottom), animated: false)
        } else {
            view.setContentOffset(offset, animated: false)
        }
    }
}

extension AppEntry {
    /// The logs window of a scene, over its main window, and the capture of
    /// the process's output it shows. A harness launch keeps neither.
    @MainActor
    func showLogsWindow(in scene: UIWindowScene) -> UIWindow? {
        guard overrides.isEmpty, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        else { return nil }
        AppConsoleLog.start()
        return LogsOverlayWindow(scene: scene)
    }
}
