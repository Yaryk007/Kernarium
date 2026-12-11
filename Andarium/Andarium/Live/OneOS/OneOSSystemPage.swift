// SPDX-License-Identifier: GPL-2.0-or-later

import Darwin
import SwiftUI
import UIKit

/// A system's pre-boot checks (activity_environment.xml): the artwork, the
/// four checks, the system's rows, and one fixed action under the page.
/// On iPhone the checks need neither root nor a removed screen lock.
struct OneOSSystemPage: View {
    let system: OneOSSystem
    let boot: (GuestSystemChoice) -> Void
    let setUp: (OneOSSystem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var checks = OneOSChecks()
    @State private var installed = false
    @State private var checking = true
    @State private var askGuidedAccess = false
    @State private var confirmFresh = false
    @State private var confirmRemove = false
    @State private var showDetails = false
    @State private var notice: String?

    private let newLook = OneOSPreferences.newLook

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                OneOSArtworkView(system: system)
                    .frame(height: newLook ? 220 : 356)
                    .clipShape(RoundedRectangle(cornerRadius: OneOSTheme.artworkRadius, style: .continuous))
                    .accessibilityHidden(true)

                VStack(spacing: 0) {
                    if newLook { summaryCard }
                    checkGrid
                    if !installed {
                        OneOSSection {
                            OneOSRow(title: "Set up \(system.name)",
                                     summary: system.downloadBytes.map { "Download · \(OneOSFormat.bytes($0))" },
                                     chevron: true) { setUp(system) }
                        }
                    }
                    OneOSSection(title: "Speed") {
                        OneOSRow(title: "Speed mode",
                                 summary: OneOSPreferences.speedMode ? "On · fastest resolution, quicker animations" : "Off",
                                 chevron: false)
                        OneOSRow(title: "JIT",
                                 summary: checks.jit ? "On · runs at full speed" : "Off · turns on as it boots with StikDebug",
                                 chevron: false)
                    }
                    OneOSSection {
                        OneOSRow(title: "Report issue to OneOS team", chevron: true) { report() }
                    }
                    if installed {
                        OneOSSection(title: "Manage \(system.name)") {
                            OneOSRow(title: "Start fresh", summary: "Erase its apps and data; it stays set up",
                                     chevron: true) { confirmFresh = true }
                            OneOSRow(title: "Remove \(system.name)",
                                     summary: "Delete it from this phone and free its space", chevron: true) {
                                confirmRemove = true
                            }
                        }
                    }
                    if let block = checks.block(for: system, installed: installed) {
                        OneOSSection {
                            OneOSRow(title: block.title, summary: block.line, chevron: false)
                        }
                    }
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            action
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(alignment: .bottom) {
                    // The page fades out behind the fixed action.
                    LinearGradient(stops: [.init(color: OneOSTheme.prebootPage.opacity(0), location: 0),
                                           .init(color: OneOSTheme.prebootPage, location: 0.45)],
                                   startPoint: .top, endPoint: .bottom)
                        .padding(.top, -24)
                        .ignoresSafeArea(edges: .bottom)
                        .allowsHitTesting(false)
                }
        }
        .background(OneOSTheme.prebootPage.ignoresSafeArea())
        .navigationTitle(system.name)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            installed = system.isInstalled
            checking = true
            checks.refresh()
            try? await Task.sleep(for: .milliseconds(450))
            checking = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in checks.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in checks.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in checks.refresh() }
        .onDisappear { UIDevice.current.isBatteryMonitoringEnabled = false }
        .alert("Guided Access is recommended", isPresented: $askGuidedAccess) {
            Button("Boot into \(system.name)") { startBoot() }
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("""
            Guided Access keeps iOS swipes and the Home gesture from leaving \(system.name) by accident. \
            Turn it on in Settings › Accessibility › Guided Access, then triple-click the side button once \
            \(system.name) is running. To come back, triple-click again.
            """)
        }
        .alert("Start \(system.name) fresh?", isPresented: $confirmFresh) {
            Button("Erase", role: .destructive) { startFresh() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This erases the apps, accounts and settings in \(system.name). \(system.name) stays set up and starts like new next time. iOS and its apps and data are not touched.")
        }
        .alert("Remove \(system.name)?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { remove() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes \(system.name) with its apps, accounts and settings from this phone and frees its space. Other systems stay. iOS is not touched. You can set it up again later.")
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    // MARK: Checks

    private var tiles: [OneOSCheckTile.Model] {
        [
            .init(symbol: "bolt.shield", title: "JIT",
                  value: checks.jit ? "Enabled" : "Off · slower",
                  level: checking ? .info : (checks.jit ? .ok : .warn)),
            .init(symbol: "chart.pie.fill", title: "Storage space",
                  value: checks.free.map { "\(OneOSFormat.bytes($0)) free" } ?? "Not checked",
                  level: checking ? .info : checks.storageLevel(for: system, installed: installed)),
            .init(symbol: checks.charging ? "battery.100percent.bolt" : "battery.100percent", title: "Battery",
                  value: checks.batteryText, level: checking ? .info : checks.batteryLevelState),
            .init(symbol: "lock.iphone", title: "Screen lock",
                  value: "Stays on · not needed", level: .ok),
        ]
    }

    private var checkGrid: some View {
        Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                OneOSCheckTile(model: tiles[0])
                OneOSCheckTile(model: tiles[1])
            }
            GridRow {
                OneOSCheckTile(model: tiles[2])
                OneOSCheckTile(model: tiles[3])
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: OneOSTheme.cardRadius, style: .continuous).fill(OneOSTheme.card))
        .padding(.top, newLook ? 20 : 0)
    }

    /// New look: one card that says whether the phone is ready.
    private var summaryCard: some View {
        let block = checks.block(for: system, installed: installed)
        return HStack(spacing: 14) {
            Image(systemName: block == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 30))
                .foregroundStyle(block == nil ? OneOSTheme.ok : OneOSTheme.warn)
            VStack(alignment: .leading, spacing: 3) {
                Text(block == nil ? "Your phone is ready" : block!.title).font(.system(size: 18, weight: .bold))
                Text(block?.line ?? "Every check passed. \(system.name) can start.")
                    .font(.system(size: 14)).foregroundStyle(OneOSTheme.prebootSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: OneOSTheme.cardRadius, style: .continuous).fill(OneOSTheme.card))
        .accessibilityElement(children: .combine)
    }

    // MARK: Action

    @ViewBuilder
    private var action: some View {
        if checking {
            OneOSContainedButton(title: "Boot into \(system.name)", fill: OneOSTheme.prebootPrimary, large: true,
                                 busy: true) {}
                .accessibilityLabel("Checking the phone and prepared system…")
        } else if !installed {
            OneOSContainedButton(title: "Set up", fill: OneOSTheme.prebootPrimary, large: true) { setUp(system) }
        } else if let block = checks.block(for: system, installed: installed), block.stops {
            OneOSContainedButton(title: "What stops the switch", fill: OneOSTheme.prebootPrimary, large: true) {
                notice = block.line
            }
        } else {
            OneOSContainedButton(title: "Boot into \(system.name)", fill: OneOSTheme.prebootPrimary, large: true) {
                if OneOSPreferences.guidedAccessTip && !UIAccessibility.isGuidedAccessEnabled {
                    askGuidedAccess = true
                } else {
                    startBoot()
                }
            }
        }
    }

    private func startBoot() {
        OneOSPreferences.lastSystem = system.choice
        boot(system.choice)
    }

    private func report() {
        let text = [BootLog.read().map { "Last session\n\n" + $0 }, InstallLog.read().map { "Last setup\n\n" + $0 }]
            .compactMap(\.self).joined(separator: "\n\n")
        guard !text.isEmpty else { notice = "Nothing to report yet. Boot \(system.name) first."; return }
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        sheet.popoverPresentationController?.sourceView = top?.view
        top?.present(sheet, animated: true)
    }

    private func startFresh() {
        let library = URL.libraryDirectory
        for name in ["Guest", "CustomGuests"] {
            try? FileManager.default.removeItem(at: library.appendingPathComponent(name, isDirectory: true))
        }
        notice = "\(system.name) starts like new next time."
    }

    private func remove() {
        do {
            try FileManager.default.removeItem(at: SystemInstallation.directory(for: system.choice))
            if OneOSPreferences.lastSystem == system.choice { OneOSPreferences.lastSystem = nil }
            dismiss()
        } catch {
            notice = "Nothing was removed. \(error.localizedDescription)"
        }
    }
}

// MARK: Checks

/// What the page checks before a boot.
struct OneOSChecks {
    struct Block {
        let title: String
        let line: String
        let stops: Bool
    }

    var free: Int64?
    var battery: Float = -1
    var charging = false
    var lowPower = false
    var thermal: ProcessInfo.ThermalState = .nominal
    var jit = false

    static func freeBytes() -> Int64? {
        let values = try? URL.libraryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    mutating func refresh() {
        free = Self.freeBytes()
        UIDevice.current.isBatteryMonitoringEnabled = true
        battery = UIDevice.current.batteryLevel
        charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        thermal = ProcessInfo.processInfo.thermalState
        jit = Self.isTraced()
    }

    var batteryText: String {
        guard battery >= 0 else { return "Not checked" }
        var text = "\(Int((battery * 100).rounded()))%"
        if charging { text += " · Charging" }
        switch thermal {
        case .nominal: text += " · Cool"
        case .fair: text += " · Warm"
        case .serious: text += " · Hot"
        case .critical: text += " · Too hot"
        @unknown default: break
        }
        return text
    }

    var batteryLevelState: OneOSLevel {
        if thermal == .critical { return .block }
        if thermal == .serious || lowPower { return .warn }
        if battery >= 0, battery < 0.15, !charging { return .warn }
        return .ok
    }

    func storageLevel(for system: OneOSSystem, installed: Bool) -> OneOSLevel {
        guard let free else { return .info }
        if !installed, free < system.requiredBytes { return .block }
        return free < 4 << 30 ? .warn : .ok
    }

    /// What stops the boot, in plain words.
    func block(for system: OneOSSystem, installed: Bool) -> Block? {
        if thermal == .critical {
            return Block(title: "Your phone is too hot", line: "Let it cool down, then boot \(system.name).", stops: true)
        }
        if !installed, let free, free < system.requiredBytes {
            return Block(title: "Not enough space",
                         line: "Space needed: \(OneOSFormat.bytes(system.requiredBytes)) · \(OneOSFormat.bytes(free)) free.",
                         stops: false)
        }
        return nil
    }

    /// Whether a debugger holds the process, which is how iOS lets an app use JIT.
    static func isTraced() -> Bool {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0 else { return false }
        return (info.kp_proc.p_flag & 0x0000_0800) != 0  // P_TRACED
    }
}

/// One check (EnvironmentActivity's tile): a 30pt icon, the name at 18 and
/// the value at 14 in preboot grey, on the check surface tinted by its level.
struct OneOSCheckTile: View {
    struct Model {
        let symbol: String
        let title: String
        let value: String
        let level: OneOSLevel
    }

    let model: Model

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: model.symbol)
                .font(.system(size: 22))
                .foregroundStyle(OneOSTheme.icon)
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.title).font(.system(size: 18))
                Text(model.value).font(.system(size: 14)).foregroundStyle(OneOSTheme.prebootSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 85, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: OneOSTheme.cardRadius - 10, style: .continuous)
            .fill(OneOSTheme.tile(model.level)))
        .animation(.easeInOut(duration: 0.25), value: model.level)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.title): \(model.value)")
    }
}

// MARK: Cards and rows

/// PrebootCards.section: an optional category header, then a #17171A card of rows.
struct OneOSSection<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(OneOSTheme.secondary)
                    .padding(.leading, 24)
                    .padding(.top, 24)
                    .padding(.bottom, 10)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows.indices, id: \.self) { index in
                        rows[index]
                        if index < rows.count - 1 {
                            Divider().overlay(.white.opacity(0.1)).padding(.horizontal, 24)
                        }
                    }
                }
            }
                .background(RoundedRectangle(cornerRadius: OneOSTheme.cardRadius, style: .continuous).fill(OneOSTheme.card))
                .clipShape(RoundedRectangle(cornerRadius: OneOSTheme.cardRadius, style: .continuous))
                .padding(.top, title == nil ? 20 : 0)
        }
    }
}

/// PrebootCards.row: the title at 18, the summary at 14 in preboot grey,
/// 52pt high (73 with a summary), and a chevron for a row that opens something.
struct OneOSRow: View {
    let title: String
    var summary: String?
    var symbol: String?
    var chevron = false
    var enabled = true
    var action: (() -> Void)?

    var body: some View {
        Button { action?() } label: {
            HStack(spacing: 16) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 20))
                        .foregroundStyle(OneOSTheme.icon)
                        .frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 18)).foregroundStyle(.white)
                    if let summary, !summary.isEmpty {
                        Text(summary).font(.system(size: 14)).foregroundStyle(OneOSTheme.prebootSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if chevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(OneOSTheme.icon)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(minHeight: summary?.isEmpty == false ? 73 : 52)
            .contentShape(.rect)
        }
        .buttonStyle(OneOSRowStyle())
        .disabled(!enabled || action == nil)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// One UI's row press: the row darkens.
struct OneOSRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.white.opacity(0.08) : .clear)
    }
}

// MARK: Buttons

/// OneUI.ContainedButton: a capsule with bold white text. `large` is the
/// pre-boot action (60pt, 20pt bold, 24pt side padding); otherwise 52pt, 17pt.
struct OneOSContainedButton: View {
    let title: String
    var fill: Color = OneOSTheme.buttonSecondary
    var large = false
    var minWidth: CGFloat = 168
    var busy = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: large ? 20 : 17, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .foregroundStyle(busy ? .clear : .white)
                .padding(.horizontal, 24)
                .frame(minWidth: minWidth, minHeight: large ? 60 : 52)
                .background(Capsule().fill(fill))
                .overlay { if busy { OneOSSpinner(color: .white).frame(width: 28, height: 28) } }
                .contentShape(Capsule())
        }
        .buttonStyle(OneOSPressStyle())
        .disabled(disabled || busy)
        .opacity(disabled ? 0.4 : 1)
    }
}
