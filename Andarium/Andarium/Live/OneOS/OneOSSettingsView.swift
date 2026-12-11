// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import UIKit

/// OneOS Settings (SettingsPreferenceFragment): One UI preference categories,
/// each a card of rows with their summaries.
struct OneOSSettingsView: View {
    let pickFile: () -> Void
    let about: () -> Void

    @State private var speedMode = OneOSPreferences.speedMode
    @State private var guidedAccessTip = OneOSPreferences.guidedAccessTip
    @State private var heatCap = OneOSPreferences.thermalManager
    @State private var newLook = OneOSPreferences.newLook
    @State private var showStorage = false
    @State private var showRepair = false
    @State private var confirmRemove = false
    @State private var showStyle = false
    @State private var notice: String?
    @State private var free = OneOSChecks.freeBytes()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                OneOSSection(title: "Setup and space") {
                    OneOSRow(title: "Use a downloaded file", summary: "Pick the file you downloaded and check it",
                             symbol: "folder", action: pickFile)
                    OneOSRow(title: "Free up space",
                             summary: free.map { "\(OneOSFormat.bytes($0)) free · systems you set up" }
                                ?? "Systems you set up, and the space each one takes",
                             symbol: "chart.pie") { showStorage = true }
                    OneOSRow(title: "Repair or start fresh",
                             summary: "Set it up again, keeping its apps and data or starting fresh",
                             symbol: "arrow.clockwise") { showRepair = true }
                    OneOSRow(title: "Remove OneOS data",
                             summary: "Remove every system and log OneOS put on this phone. To remove just one system, use its card.",
                             symbol: "trash", enabled: !OneOSSetupJob.shared.busy) { confirmRemove = true }
                }

                OneOSSection(title: "Sessions") {
                    NavigationLink {
                        OneOSLogView(title: "Last session", text: BootLog.read())
                    } label: {
                        OneOSRowLabel(title: "Last session", summary: nil)
                    }
                    .buttonStyle(OneOSRowStyle())
                    OneOSToggleRow(title: "Cool down when hot",
                                   summary: "Android's heat control doesn't reach the iPhone. When the iPhone gets hot, OneOS slows the system until the phone cools down.",
                                   isOn: $heatCap)
                    OneOSToggleRow(title: "Speed mode",
                                   summary: "Draws the system at the fastest resolution and shortens its animations, so it feels quick on a phone. Turn it off for the sharpest picture.",
                                   isOn: $speedMode)
                    OneOSToggleRow(title: "Recommend Guided Access",
                                   summary: "Before a boot, OneOS reminds you to turn on Guided Access, so iOS swipes can't leave the system by accident.",
                                   isOn: $guidedAccessTip)
                    NavigationLink {
                        OneOSLogView(title: "Session logs", text: InstallLog.read())
                    } label: {
                        OneOSRowLabel(title: "Session logs",
                                      summary: "Share them with the OneOS team. Personal info is removed first.")
                    }
                    .buttonStyle(OneOSRowStyle())
                }

                OneOSSection(title: "Appearance") {
                    OneOSRow(title: "Interface style",
                             summary: "\(newLook ? "New look" : "Classic"). Screens change the next time they open.") {
                        showStyle = true
                    }
                }

                OneOSSection(title: "Help and about") {
                    OneOSRow(title: "About OneOS", action: about)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(OneOSTheme.background.ignoresSafeArea())
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.large)
        .onAppear { free = OneOSChecks.freeBytes() }
        .onChange(of: speedMode) { _, value in OneOSPreferences.speedMode = value }
        .onChange(of: guidedAccessTip) { _, value in OneOSPreferences.guidedAccessTip = value }
        .onChange(of: heatCap) { _, value in OneOSPreferences.thermalManager = value }
        .onChange(of: newLook) { _, value in OneOSPreferences.newLook = value }
        .confirmationDialog("Interface style", isPresented: $showStyle, titleVisibility: .visible) {
            Button("Classic") { newLook = false }
            Button("New look") { newLook = true }
        }
        .sheet(isPresented: $showStorage, onDismiss: { free = OneOSChecks.freeBytes() }) { OneOSStorageSheet() }
        .sheet(isPresented: $showRepair) {
            OneOSRepairSheet { system in
                showRepair = false
                repair(system)
            }
        }
        .alert("Remove all OneOS data?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { removeAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes everything OneOS put on this phone: every system you set up, with the apps and accounts in it, and the session logs. iOS and its apps and data are not touched. OneOS stays installed, and downloaded system files stay where you saved them. This can't be undone.")
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    /// Set a system up again: its disk is made again, its apps and data stay.
    private func repair(_ system: OneOSSystem) {
        do {
            let folder = SystemInstallation.directory(for: system.choice)
            if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            notice = "Tap Set up on \(system.name)'s card to set it up again. Its apps and data stay."
        } catch {
            notice = error.localizedDescription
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
        OneOSPreferences.lastSystem = nil
        free = OneOSChecks.freeBytes()
        notice = failed.isEmpty ? "OneOS data removed." : "Some data could not be removed: \(failed.joined(separator: ", "))."
    }
}

/// A row's text, for rows that are navigation links.
struct OneOSRowLabel: View {
    let title: String
    let summary: String?

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 18)).foregroundStyle(.white)
                if let summary {
                    Text(summary).font(.system(size: 14)).foregroundStyle(OneOSTheme.prebootSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .frame(minHeight: summary == nil ? 52 : 73)
        .contentShape(.rect)
    }
}

/// SwitchPreferenceCompat: the title and summary, then One UI's switch.
struct OneOSToggleRow: View {
    let title: String
    var summary: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 18)).foregroundStyle(.white)
                if let summary {
                    Text(summary).font(.system(size: 14)).foregroundStyle(OneOSTheme.prebootSecondary)
                }
            }
        }
        .tint(OneOSTheme.prebootPrimary)
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .frame(minHeight: summary == nil ? 52 : 73)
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
                    Text("No systems are set up yet.").foregroundStyle(OneOSTheme.secondary)
                }
                ForEach(entries, id: \.system.id) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.system.name)
                            Text(entry.system.device).font(.footnote).foregroundStyle(OneOSTheme.secondary)
                        }
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file))
                            .foregroundStyle(OneOSTheme.secondary)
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
                Text("Its disk, apps and data are deleted. Set it up again from its card.")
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
                    Text("No systems are set up yet.").foregroundStyle(OneOSTheme.secondary)
                }
                ForEach(installed) { system in
                    Button {
                        repair(system)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(system.name).foregroundStyle(.primary)
                            Text(system.device).font(.footnote).foregroundStyle(OneOSTheme.secondary)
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
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(OneOSTheme.card))
    }
}

