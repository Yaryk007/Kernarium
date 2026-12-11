// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import UIKit

/// OneOS Settings in One UI's style: pill rows with their description under them.
struct OneOSSettingsView: View {
    let open: (OneOSSystem) -> Void
    let about: () -> Void

    @State private var speedMode = OneOSPreferences.speedMode
    @State private var guidedAccessTip = OneOSPreferences.guidedAccessTip
    @State private var thermal = OneOSPreferences.thermalManager
    @State private var pickingImage = false
    @State private var showStorage = false
    @State private var showRepair = false
    @State private var confirmRemove = false
    @State private var job: Task<Void, Never>?
    @State private var progress: GuestSystemInstallProgress?
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let progress {
                    OneOSSetupProgress(progress: progress, name: "your image")
                        .padding(.bottom, 12)
                }
                if let message {
                    Text(message)
                        .font(.subheadline)
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(OneOSTheme.card))
                        .padding(.bottom, 12)
                }

                OneOSSectionHeader("Setup and space")
                OneOSSettingRow(symbol: "square.and.arrow.down.on.square", title: "Load custom GSI",
                                detail: "Pick the file you downloaded and check it", disabled: job != nil) {
                    pickingImage = true
                }
                OneOSSettingRow(symbol: "chart.pie", title: "Manage OneOS storage",
                                detail: "Systems you set up, and the space each one takes") {
                    showStorage = true
                }
                OneOSSettingRow(symbol: "arrow.clockwise", title: "Repair OneOS systems",
                                detail: "Set a system up again, keeping its apps and data", disabled: job != nil) {
                    showRepair = true
                }
                OneOSSettingRow(symbol: "trash", title: "Remove OneOS data",
                                detail: "Delete the systems, their apps and data, and the logs OneOS put on this iPhone",
                                disabled: job != nil) {
                    confirmRemove = true
                }

                OneOSSectionHeader("Speed")
                OneOSToggleGroup {
                    OneOSToggleRow(title: "Speed mode", isOn: $speedMode)
                } footer: {
                    "Draws Android at the fastest resolution and halves its animations, so the system feels quick on a phone. Turn it off for the sharpest picture."
                }
                OneOSToggleGroup {
                    OneOSToggleRow(title: "Enable OneOS thermal manager", isOn: $thermal)
                } footer: {
                    "iOS slows the phone when it gets hot. While it is hot, OneOS lowers the system’s frame rate so the phone can cool down."
                }

                OneOSSectionHeader("Sessions")
                OneOSToggleGroup {
                    NavigationLink {
                        OneOSLogView(title: "Last session", text: BootLog.read())
                    } label: {
                        HStack {
                            Text("Last session").foregroundStyle(.white)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(OneOSTheme.secondary)
                        }
                        .font(.system(size: 18))
                        .padding(.horizontal, 22)
                        .frame(minHeight: 64)
                    }
                    Divider().overlay(.white.opacity(0.1)).padding(.horizontal, 22)
                    NavigationLink {
                        OneOSLogView(title: "Last setup", text: InstallLog.read())
                    } label: {
                        HStack {
                            Text("Last setup").foregroundStyle(.white)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(OneOSTheme.secondary)
                        }
                        .font(.system(size: 18))
                        .padding(.horizontal, 22)
                        .frame(minHeight: 64)
                    }
                    Divider().overlay(.white.opacity(0.1)).padding(.horizontal, 22)
                    OneOSToggleRow(title: "Recommend Guided Access", isOn: $guidedAccessTip)
                } footer: {
                    "Before a boot, OneOS reminds you to turn on Guided Access so iOS gestures cannot leave the system by accident."
                }

                OneOSSectionHeader("About")
                OneOSSettingRow(symbol: "info.circle", title: "About OneOS",
                                detail: "Version, credits and licences", action: about)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(OneOSTheme.background.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .onChange(of: speedMode) { _, value in OneOSPreferences.speedMode = value }
        .onChange(of: guidedAccessTip) { _, value in OneOSPreferences.guidedAccessTip = value }
        .onChange(of: thermal) { _, value in OneOSPreferences.thermalManager = value }
        .documentCopyPicker(isPresented: $pickingImage, types: [.item]) { result in
            switch result {
            case .success(let copies):
                guard let source = copies.urls.first else { return }
                installCustom(source, keep: copies.folder)
            case .failure(let failure):
                message = failure.localizedDescription
            }
        }
        .sheet(isPresented: $showStorage) { OneOSStorageSheet() }
        .sheet(isPresented: $showRepair) {
            OneOSRepairSheet { system in
                showRepair = false
                repair(system)
            }
        }
        .confirmationDialog("Remove OneOS data?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove everything", role: .destructive) { removeAll() }
        } message: {
            Text("Every system you set up, its apps and data, and OneOS’s logs are deleted. This can’t be undone.")
        }
    }

    private func installCustom(_ source: URL, keep folder: PickedFolder?) {
        let destination = SystemInstallation.directory(for: .custom)
        message = nil
        progress = .working("Checking the image…")
        UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            defer {
                UIApplication.shared.isIdleTimerDisabled = false
                withExtendedLifetime(folder) {}
                job = nil
                progress = nil
            }
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try await GuestSystemInstaller.install(.custom, address: "", local: source, at: destination) { update in
                    progress = update
                }
                message = "Your image is ready. Find it at the end of the picker."
                open(OneOSSystem.custom)
            } catch {
                if !Task.isCancelled { message = error.localizedDescription }
            }
        }
    }

    /// Set a system up again: its disk is replaced, its apps and data stay.
    private func repair(_ system: OneOSSystem) {
        do {
            let folder = SystemInstallation.directory(for: system.choice)
            if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            open(system)
        } catch {
            message = error.localizedDescription
        }
    }

    private func removeAll() {
        let library = URL.libraryDirectory
        let folders = ["AndroidSystems", "AndroidSystemInstalls", "InstalledAndroid", "Guest", "CustomGuests"]
        var failed: [String] = []
        for name in folders {
            let url = library.appendingPathComponent(name, isDirectory: true)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            do { try FileManager.default.removeItem(at: url) } catch { failed.append(name) }
        }
        try? FileManager.default.removeItem(at: BootLog.current)
        try? FileManager.default.removeItem(at: BootLog.previous)
        message = failed.isEmpty ? "OneOS data removed." : "Some data could not be removed: \(failed.joined(separator: ", "))."
    }
}

// MARK: Rows

struct OneOSSectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(OneOSTheme.secondary)
            .padding(.leading, 26)
            .padding(.top, 26)
            .padding(.bottom, 12)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A One UI pill row: icon and title in the pill, the description under it.
struct OneOSSettingRow: View {
    let symbol: String
    let title: String
    let detail: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: action) {
                HStack(spacing: 22) {
                    Image(systemName: symbol)
                        .font(.system(size: 22))
                        .frame(width: 30)
                    Text(title)
                        .font(.system(size: 19))
                    Spacer()
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 26)
                .frame(minHeight: 66)
                .background(Capsule().fill(OneOSTheme.row))
                .contentShape(Capsule())
            }
            .buttonStyle(OneOSPressStyle())
            .disabled(disabled)
            .opacity(disabled ? 0.45 : 1)
            Text(detail)
                .font(.system(size: 15))
                .foregroundStyle(OneOSTheme.secondary)
                .padding(.horizontal, 26)
        }
        .padding(.bottom, 16)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

struct OneOSToggleGroup<Content: View>: View {
    @ViewBuilder let content: Content
    let footer: () -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) { content }
                .background(RoundedRectangle(cornerRadius: 30, style: .continuous).fill(OneOSTheme.row))
            Text(footer())
                .font(.system(size: 15))
                .foregroundStyle(OneOSTheme.secondary)
                .padding(.horizontal, 26)
        }
        .padding(.bottom, 16)
    }
}

struct OneOSToggleRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title).font(.system(size: 18)).foregroundStyle(.white)
        }
        .tint(OneOSTheme.blue)
        .padding(.horizontal, 22)
        .frame(minHeight: 64)
    }
}

// MARK: Sheets

struct OneOSStorageSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var entries: [(system: OneOSSystem, bytes: Int64)] = []
    @State private var confirm: OneOSSystem?

    var body: some View {
        NavigationStack {
            List {
                if entries.isEmpty {
                    Text("No systems are set up yet.").foregroundStyle(.secondary)
                }
                ForEach(entries, id: \.system.id) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.system.name)
                            Text(entry.system.device).font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file))
                            .foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { confirm = entry.system }
                    }
                }
            }
            .navigationTitle("OneOS storage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await load() }
            .confirmationDialog("Delete \(confirm?.name ?? "")?", isPresented: Binding(
                get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible
            ) {
                Button("Delete system", role: .destructive) {
                    if let system = confirm {
                        try? FileManager.default.removeItem(at: SystemInstallation.directory(for: system.choice))
                        Task { await load() }
                    }
                }
            } message: {
                Text("Its disk is deleted. Set it up again from the picker.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private func load() async {
        let systems = (OneOSSystem.all + [OneOSSystem.custom]).filter(\.isInstalled)
        let folders = systems.map { SystemInstallation.directory(for: $0.choice) }
        let sizes = await Task.detached(priority: .utility) {
            folders.map { Self.size(of: $0) }
        }.value
        entries = zip(systems, sizes).map { (system: $0.0, bytes: $0.1) }
    }

    nonisolated private static func size(of folder: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isRegularFile == true { total += Int64(values?.totalFileAllocatedSize ?? 0) }
        }
        return total
    }
}

struct OneOSRepairSheet: View {
    @Environment(\.dismiss) private var dismiss
    let repair: (OneOSSystem) -> Void

    var body: some View {
        NavigationStack {
            List {
                let installed = OneOSSystem.all.filter(\.isInstalled)
                if installed.isEmpty {
                    Text("No systems are set up yet.").foregroundStyle(.secondary)
                }
                ForEach(installed) { system in
                    Button {
                        repair(system)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(system.name).foregroundStyle(.primary)
                            Text(system.device).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Repair a system")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}

struct OneOSLogView: View {
    let title: String
    let text: String?

    var body: some View {
        ScrollView {
            Text(text ?? "Nothing recorded yet.")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(text == nil ? OneOSTheme.secondary : .white)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
        .background(OneOSTheme.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let text {
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: text) { Image(systemName: "square.and.arrow.up") }
                }
            }
        }
    }
}

// MARK: About

struct OneOSAboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                OneOSWordmark(size: 40).padding(.top, 20)
                Text("Version \(version)").foregroundStyle(OneOSTheme.secondary)
                credit("OneOS", "Fahad Ali Javed and contributors · Apache License 2.0",
                       "https://github.com/fahadalijaved/OneOS",
                       "The app this one follows: its design, its artwork and its systems.")
                credit("OneLineage", "WeWaffles", "https://github.com/WeWaffles/OneLineage",
                       "Where OneOS started.")
                credit("MysticGSI", "The MysticGSI Authors · Apache License 2.0",
                       "https://github.com/MysticGSI/mysticgsi", "Builds the OneOS system images.")
                credit("Kernarium and Andarium", "imxieyi and contributors · GPL 2.0 or later",
                       "https://github.com/imxieyi/Kernarium",
                       "The virtual machine that runs every system on iPhone.")
                Text("""
                On iPhone each system runs inside this app, so nothing is flashed, \
                no root is needed and your passcode stays on. The systems belong to \
                their makers; nothing here is supported by Samsung, Google, OPPO, \
                Xiaomi, Nothing, OnePlus or vivo.
                """)
                .font(.footnote)
                .foregroundStyle(OneOSTheme.secondary)
                .padding(.horizontal, 10)
            }
            .padding(16)
        }
        .background(OneOSTheme.background.ignoresSafeArea())
        .navigationTitle("About OneOS")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func credit(_ name: String, _ who: String, _ link: String, _ what: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.system(size: 18, weight: .semibold))
            Text(who).font(.subheadline).foregroundStyle(OneOSTheme.secondary)
            Text(what).font(.subheadline)
            if let url = URL(string: link) {
                Link(link.replacingOccurrences(of: "https://", with: ""), destination: url)
                    .font(.footnote)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(OneOSTheme.row))
    }
}

// MARK: Before you start

struct OneOSOnboardingView: View {
    let done: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    OneOSWordmark(size: 38).padding(.top, 40)
                    Text("Before you start")
                        .font(.system(size: 34, weight: .bold))
                    point("iphone.gen3", "Another Android, next to iOS",
                          "OneOS runs One UI, ColorOS, HyperOS and more inside this app. iOS stays as it is; nothing is flashed.")
                    point("lock.open", "No root, keep your passcode",
                          "Each system runs in a virtual machine, so you don’t need root and you don’t remove your screen lock.")
                    point("bolt", "JIT makes it fast",
                          "With JIT on (StikDebug), systems run many times faster. Without it they still boot, slowly.")
                    point("hand.raised", "Guided Access is recommended",
                          "Turn on Guided Access in Settings › Accessibility, and triple-click the side button after booting, so iOS swipes don’t leave the system.")
                    point("exclamationmark.triangle", "Experimental",
                          "Systems other than LineageOS are experimental and may not finish booting. Their apps and data stay inside this app.")
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 30)
            }
            OneOSPillButton(title: "Continue", style: .primary, action: done)
                .padding(.vertical, 20)
        }
        .background(OneOSTheme.background.ignoresSafeArea())
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(OneOSTheme.lightBlue)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 18, weight: .semibold))
                Text(text).font(.system(size: 15)).foregroundStyle(OneOSTheme.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
