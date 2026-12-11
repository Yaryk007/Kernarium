// SPDX-License-Identifier: GPL-2.0-or-later

import Darwin
import SwiftUI
import UIKit

/// A system's page: its artwork, the checks before booting, and one fixed
/// action at the bottom: Set up, or Boot into it.
struct OneOSSystemPage: View {
    let system: OneOSSystem
    let boot: (GuestSystemChoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var checks = OneOSChecks()
    @State private var installed = false
    @State private var job: Task<Void, Never>?
    @State private var progress: GuestSystemInstallProgress?
    @State private var error: String?
    @State private var askGuidedAccess = false

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 18) {
                    OneOSArtworkView(system: system)
                        .frame(height: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                        .overlay(alignment: .bottomLeading) {
                            Text(system.tagline)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Capsule().fill(.black.opacity(0.55)))
                                .padding(16)
                        }

                    if let progress {
                        OneOSSetupProgress(progress: progress, name: system.name)
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .padding(18)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(OneOSTheme.bad))
                    }

                    OneOSCheckGrid(checks: checks, system: system, installed: installed)

                    OneOSInfoCard(system: system, installed: installed)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 130)
            }
            .scrollIndicators(.hidden)

            // The content fades behind the fixed action.
            LinearGradient(colors: [.clear, .black.opacity(0.92), .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 140)
                .allowsHitTesting(false)
                .ignoresSafeArea(edges: .bottom)

            action
                .padding(.bottom, 18)
        }
        .background(OneOSTheme.background.ignoresSafeArea())
        .navigationTitle(system.device.isEmpty ? system.name : "\(system.name)")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(job != nil)
        .onAppear {
            installed = system.isInstalled
            checks.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
            checks.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)) { _ in
            checks.refresh()
        }
        .onDisappear { UIDevice.current.isBatteryMonitoringEnabled = false }
        .alert("Guided Access is recommended", isPresented: $askGuidedAccess) {
            Button("Boot into \(system.name)") { boot(system.choice) }
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("""
            Guided Access stops iOS swipes and the Home gesture from leaving \(system.name) by accident. \
            Turn it on in Settings › Accessibility › Guided Access, then triple-click the side button once \
            \(system.name) is running.
            """)
        }
    }

    @ViewBuilder
    private var action: some View {
        if job != nil {
            OneOSPillButton(title: "Cancel setup", style: .secondary) {
                job?.cancel()
            }
        } else if installed {
            OneOSPillButton(title: "Boot into \(system.name)", style: .primary, disabled: !checks.canBoot) {
                if OneOSPreferences.guidedAccessTip && !UIAccessibility.isGuidedAccessEnabled {
                    askGuidedAccess = true
                } else {
                    boot(system.choice)
                }
            }
        } else if system.choice == .custom {
            OneOSPillButton(title: "Load in Settings", style: .secondary) { dismiss() }
        } else {
            OneOSPillButton(title: "Set up \(system.name)", style: .primary,
                            disabled: checks.freeBytes.map { $0 < system.requiredBytes } ?? false) {
                setUp()
            }
        }
    }

    private func setUp() {
        let choice = system.choice
        let destination = SystemInstallation.directory(for: choice)
        error = nil
        progress = .working("Preparing…")
        UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            defer {
                UIApplication.shared.isIdleTimerDisabled = false
                job = nil
                checks.refresh()
            }
            do {
                try await GuestSystemInstaller.install(choice, address: "", local: nil, at: destination) { update in
                    progress = update
                }
                progress = nil
                installed = system.isInstalled
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                progress = nil
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
        }
    }
}

// MARK: Checks

/// What the page checks before a boot. On iOS nothing needs root or a removed
/// passcode: the system runs in Andarium's virtual machine.
struct OneOSChecks {
    var freeBytes: Int64?
    var batteryLevel: Float = -1
    var batteryState: UIDevice.BatteryState = .unknown
    var thermal: ProcessInfo.ThermalState = .nominal
    var memoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    var debuggerAttached = false
    var lowPower = false

    var canBoot: Bool { thermal != .critical }

    mutating func refresh() {
        let values = try? URL.libraryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        freeBytes = values?.volumeAvailableCapacityForImportantUsage
        UIDevice.current.isBatteryMonitoringEnabled = true
        batteryLevel = UIDevice.current.batteryLevel
        batteryState = UIDevice.current.batteryState
        thermal = ProcessInfo.processInfo.thermalState
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        debuggerAttached = Self.isTraced()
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

struct OneOSCheckGrid: View {
    let checks: OneOSChecks
    let system: OneOSSystem
    let installed: Bool

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            OneOSCheckTile(symbol: "bolt.fill", title: "JIT", detail: jitDetail,
                           tint: checks.debuggerAttached ? OneOSTheme.good : OneOSTheme.pending)
            OneOSCheckTile(symbol: "chart.pie.fill", title: "Storage space", detail: storageDetail, tint: storageTint)
            OneOSCheckTile(symbol: batterySymbol, title: "Battery", detail: batteryDetail, tint: batteryTint)
            OneOSCheckTile(symbol: "thermometer.medium", title: "Temperature", detail: thermalDetail, tint: thermalTint)
            OneOSCheckTile(symbol: "memorychip.fill", title: "Memory",
                           detail: ByteCountFormatter.string(fromByteCount: Int64(checks.memoryBytes), countStyle: .memory),
                           tint: checks.memoryBytes >= 7 << 30 ? OneOSTheme.good : OneOSTheme.warn)
            OneOSCheckTile(symbol: "lock.open.fill", title: "Root and passcode", detail: "Not needed on iPhone",
                           tint: OneOSTheme.good)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 34, style: .continuous).fill(OneOSTheme.card))
    }

    private var jitDetail: String {
        checks.debuggerAttached ? "Enabled" : "Turns on as it boots"
    }

    private var storageDetail: String {
        guard let free = checks.freeBytes else { return "Checking…" }
        let text = ByteCountFormatter.string(fromByteCount: free, countStyle: .file) + " free"
        if !installed, free < system.requiredBytes {
            return text + " · needs " + ByteCountFormatter.string(fromByteCount: system.requiredBytes, countStyle: .file)
        }
        return text
    }

    private var storageTint: Color {
        guard let free = checks.freeBytes else { return OneOSTheme.pending }
        if !installed, free < system.requiredBytes { return OneOSTheme.bad }
        return free < 8 << 30 ? OneOSTheme.warn : OneOSTheme.good
    }

    private var batterySymbol: String {
        checks.batteryState == .charging || checks.batteryState == .full ? "battery.100.bolt" : "battery.75"
    }

    private var batteryDetail: String {
        guard checks.batteryLevel >= 0 else { return "Unknown" }
        var parts = ["\(Int((checks.batteryLevel * 100).rounded()))%"]
        if checks.batteryState == .charging { parts.append("Charging") }
        if checks.lowPower { parts.append("Low Power Mode") }
        return parts.joined(separator: " · ")
    }

    private var batteryTint: Color {
        if checks.batteryLevel >= 0, checks.batteryLevel < 0.15, checks.batteryState != .charging { return OneOSTheme.bad }
        if checks.lowPower { return OneOSTheme.warn }
        return OneOSTheme.good
    }

    private var thermalDetail: String {
        switch checks.thermal {
        case .nominal: "Cool"
        case .fair: "Warm"
        case .serious: "Hot · runs slower"
        case .critical: "Too hot to boot"
        @unknown default: "Unknown"
        }
    }

    private var thermalTint: Color {
        switch checks.thermal {
        case .nominal, .fair: OneOSTheme.good
        case .serious: OneOSTheme.warn
        default: OneOSTheme.bad
        }
    }
}

struct OneOSCheckTile: View {
    let symbol: String
    let title: String
    let detail: String
    let tint: Color

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 14))
                    .foregroundStyle(OneOSTheme.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(tint))
        .accessibilityElement(children: .combine)
    }
}

struct OneOSInfoCard: View {
    let system: OneOSSystem
    let installed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("Device build", system.device)
            Divider().overlay(.white.opacity(0.08)).padding(.leading, 20)
            row("Status", installed ? "Installed" : system.status.rawValue)
            if let bytes = system.downloadBytes {
                Divider().overlay(.white.opacity(0.08)).padding(.leading, 20)
                row("Download", ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
            }
            Divider().overlay(.white.opacity(0.08)).padding(.leading, 20)
            row("Runs as", "Virtual machine · Android 17")
        }
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(OneOSTheme.row))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.white)
            Spacer()
            Text(value).foregroundStyle(OneOSTheme.secondary).multilineTextAlignment(.trailing)
        }
        .font(.system(size: 16))
        .padding(.horizontal, 20)
        .frame(minHeight: 54)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Setup progress

/// The setup ring: what is happening, and how much of it is done.
struct OneOSSetupProgress: View {
    let progress: GuestSystemInstallProgress
    let name: String

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                Circle().stroke(.white.opacity(0.12), lineWidth: 7)
                if let fraction {
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(OneOSTheme.lightBlue, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.3), value: fraction)
                    Text("\(Int(fraction * 100))%")
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                } else {
                    ProgressView().controlSize(.regular)
                }
            }
            .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text("Setting up \(name)")
                    .font(.system(size: 17, weight: .semibold))
                Text(detail)
                    .font(.system(size: 14).monospacedDigit())
                    .foregroundStyle(OneOSTheme.secondary)
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(OneOSTheme.card))
        .accessibilityElement(children: .combine)
    }

    private var fraction: Double? {
        switch progress {
        case .working: nil
        case .step(_, let fraction): min(max(fraction, 0), 1)
        case .downloading(_, let received, let total, _):
            total.flatMap { $0 > 0 ? min(Double(received) / Double($0), 1) : nil }
        }
    }

    private var detail: String {
        switch progress {
        case .working(let text): return text
        case .step(let text, _): return text
        case .downloading(let text, let received, let total, let speed):
            var parts = [text]
            let done = ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
            if let total { parts.append("\(done) of \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))") }
            else { parts.append(done) }
            if let speed { parts.append("\(ByteCountFormatter.string(fromByteCount: speed, countStyle: .file))/s") }
            return parts.joined(separator: "\n")
        }
    }
}

// MARK: Buttons

struct OneOSPillButton: View {
    enum Style { case primary, secondary, destructive }

    let title: String
    var style: Style = .primary
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 19, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(.white)
                .padding(.horizontal, 34)
                .frame(minWidth: 230, minHeight: 60)
                .background(Capsule().fill(fill))
        }
        .buttonStyle(OneOSPressStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
    }

    private var fill: Color {
        switch style {
        case .primary: OneOSTheme.blue
        case .secondary: Color(white: 0.22)
        case .destructive: Color(red: 0.75, green: 0.22, blue: 0.22)
        }
    }
}
