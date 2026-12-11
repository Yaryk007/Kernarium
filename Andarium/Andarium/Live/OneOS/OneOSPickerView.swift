// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The OneOS front end: onboarding, then the systems, a system's pre-boot
/// checks, Setting up and Settings. `boot` hands the chosen, installed system
/// to Andarium.
struct OneOSRootView: View {
    let boot: (GuestSystemChoice) -> Void

    @State private var acknowledged = UserDefaults.standard.bool(forKey: OneOSPreferences.acknowledgedKey)
    @State private var path: [OneOSRoute] = []
    @State private var asking: OneOSSystem?
    @State private var picking: OneOSSystem?
    /// The system a picked file is for; kept after the picker closes.
    @State private var pickTarget: OneOSSystem?
    @State private var notice: String?

    var body: some View {
        Group {
            if acknowledged {
                NavigationStack(path: $path) {
                    OneOSPickerView(open: { path.append(.system($0)) },
                                    settings: { path.append(.settings) },
                                    setUp: askSetUp,
                                    pickFile: { pick($0) },
                                    download: { startSetup($0, file: nil, keep: nil) },
                                    progress: { path.append(.setup($0)) })
                        .navigationDestination(for: OneOSRoute.self) { route in
                            switch route {
                            case .system(let system):
                                OneOSSystemPage(system: system, boot: boot, setUp: askSetUp)
                            case .setup(let system):
                                OneOSSetupView(system: system) {
                                    path.removeAll { $0 == .setup(system) }
                                    path.append(.system(system))
                                }
                            case .settings:
                                OneOSSettingsView(pickFile: { pick(OneOSSystem.custom) },
                                                  about: { path.append(.about) })
                            case .about:
                                OneOSAboutView()
                            }
                        }
                }
            } else {
                OneOSOnboardingView {
                    UserDefaults.standard.set(true, forKey: OneOSPreferences.acknowledgedKey)
                    withAnimation(.easeInOut(duration: 0.35)) { acknowledged = true }
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .tint(OneOSTheme.primaryText)
        .background(OneOSTheme.background.ignoresSafeArea())
        // Set up: "Have you downloaded the file?" Yes picks it, No downloads it.
        .alert("Set up \(asking?.name ?? "")", isPresented: Binding(
            get: { asking != nil }, set: { if !$0 { asking = nil } })
        ) {
            if let system = asking {
                Button("Yes") { pick(system) }
                Button("No") { startSetup(system, file: nil, keep: nil) }
                Button("Cancel", role: .cancel) {}
            }
        } message: {
            Text("Have you downloaded the file?")
        }
        .documentCopyPicker(isPresented: Binding(
            get: { picking != nil }, set: { if !$0 { picking = nil } }), types: [.item]
        ) { result in
            guard let system = pickTarget else { return }
            switch result {
            case .success(let copies):
                guard let file = copies.urls.first else { return }
                startSetup(system, file: file, keep: copies.folder)
            case .failure(let failure):
                notice = failure.localizedDescription
            }
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func askSetUp(_ system: OneOSSystem) {
        let job = OneOSSetupJob.shared
        if job.busy {
            if job.system == system { path.append(.setup(system)) }
            else { notice = "OneOS is busy with your phone. Try again in a moment." }
            return
        }
        // A custom image is only ever a file.
        if system.choice == .custom || system.downloadBytes == nil { pick(system) } else { asking = system }
    }

    private func pick(_ system: OneOSSystem) {
        pickTarget = system
        picking = system
    }

    private func startSetup(_ system: OneOSSystem, file: URL?, keep folder: PickedFolder?) {
        let job = OneOSSetupJob.shared
        guard !job.busy else { notice = "OneOS is busy with your phone. Try again in a moment."; return }
        job.start(system, file: file, keep: folder)
        path.append(.setup(system))
    }
}

nonisolated enum OneOSRoute: Hashable, Sendable {
    case system(OneOSSystem)
    case setup(OneOSSystem)
    case settings
    case about
}

/// The toolbar's brand: oneos_boot_icon at 32pt, 12pt to the title, and
/// "OneOS" with "OS" in oneos_blue.
struct OneOSWordmark: View {
    var size: CGFloat = 26

    var body: some View {
        HStack(spacing: 12) {
            if let icon = OneOSArtwork.image("oneos_icon") {
                Image(uiImage: icon)
                    .resizable()
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
            }
            Text("\(Text("One").foregroundStyle(.white))\(Text("OS").foregroundStyle(OneOSTheme.brandBlue))")
                .font(.system(size: size, weight: .bold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("OneOS")
        .accessibilityAddTraits(.isHeader)
    }
}

/// The systems (SystemsActivity). Classic: a flat, endless paging carousel
/// whose side cards shrink by up to 8%. New look: the same cards on a drum
/// that turns by itself. The remembered system is centred; a settled change
/// gives a haptic tick.
struct OneOSPickerView: View {
    let open: (OneOSSystem) -> Void
    let settings: () -> Void
    let setUp: (OneOSSystem) -> Void
    let pickFile: (OneOSSystem) -> Void
    let download: (OneOSSystem) -> Void
    let progress: (OneOSSystem) -> Void

    /// Copies of the list on each side, so the carousel never reaches an end.
    private static let laps = 400

    @State private var systems = OneOSSystem.listed
    @State private var position: Int?
    @State private var revealed = false
    @State private var revision = 0
    @State private var newLook = OneOSPreferences.newLook
    @State private var details: OneOSSystem?
    @State private var confirmFresh: OneOSSystem?
    @State private var confirmRemove: OneOSSystem?
    @State private var lastTouch = Date()
    @State private var job = OneOSSetupJob.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                OneOSWordmark()
                Spacer()
                Button(action: settings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Settings")
            }
            .padding(.leading, 24)
            .padding(.trailing, 14)
            .frame(height: 64)

            GeometryReader { proxy in
                carousel(in: proxy.size)
            }
            .padding(.top, 12)
            .padding(.bottom, 20)
            .opacity(revealed ? 1 : 0)
            .offset(y: revealed ? 0 : 6)
        }
        .background(OneOSTheme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: position.map { $0 % max(systems.count, 1) })
        .onAppear {
            systems = OneOSSystem.listed
            newLook = OneOSPreferences.newLook
            revision += 1
            if position == nil, !systems.isEmpty {
                let last = OneOSPreferences.lastSystem ?? SystemInstallation.activeChoice ?? .oneOSOneui95
                let index = systems.firstIndex { $0.choice == last } ?? min(2, systems.count - 1)
                position = Self.laps * systems.count + index
            }
            withAnimation(.timingCurve(0, 0, 0.2, 1, duration: 0.22)) { revealed = true }
        }
        .onChange(of: position) { _, value in
            guard let value, !systems.isEmpty else { return }
            OneOSPreferences.lastSystem = systems[value % systems.count].choice
        }
        .task(id: newLook) {
            // New look turns by itself: one card every 7 s, while nobody touches it.
            guard newLook else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(7))
                guard Date().timeIntervalSince(lastTouch) >= 7, let current = position else { continue }
                withAnimation(.easeInOut(duration: 0.75)) { position = current + 1 }
            }
        }
        .alert(details?.name ?? "", isPresented: Binding(get: { details != nil }, set: { if !$0 { details = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            if let system = details { Text(detailText(system)) }
        }
        .alert("Start \(confirmFresh?.name ?? "") fresh?", isPresented: Binding(
            get: { confirmFresh != nil }, set: { if !$0 { confirmFresh = nil } })
        ) {
            Button("Erase", role: .destructive) {
                for name in ["Guest", "CustomGuests"] {
                    try? FileManager.default.removeItem(at: URL.libraryDirectory.appendingPathComponent(name, isDirectory: true))
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let name = confirmFresh?.name ?? ""
            Text("This erases the apps, accounts and settings in \(name). \(name) stays set up and starts like new next time. iOS and its apps and data are not touched.")
        }
        .alert("Remove \(confirmRemove?.name ?? "")?", isPresented: Binding(
            get: { confirmRemove != nil }, set: { if !$0 { confirmRemove = nil } })
        ) {
            Button("Remove", role: .destructive) {
                if let system = confirmRemove {
                    try? FileManager.default.removeItem(at: SystemInstallation.directory(for: system.choice))
                    systems = OneOSSystem.listed
                    revision += 1
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let name = confirmRemove?.name ?? ""
            Text("This deletes \(name) with its apps, accounts and settings from this phone and frees its space. Other systems stay. iOS is not touched. You can set it up again later.")
        }
    }

    // MARK: Carousel

    @ViewBuilder
    private func carousel(in size: CGSize) -> some View {
        let aspect: CGFloat = 730 / 1464
        let drum = newLook
        let cardWidth = drum
            ? max(size.width * 0.64, min(216, size.width * 0.86))
            : min(size.height * aspect, size.width * 0.78)
        let cardHeight = min(size.height, cardWidth / aspect)
        let gap: CGFloat = drum ? -cardWidth * 0.18 : 8
        let step = cardWidth + gap
        let viewport = size.width
        let count = systems.count
        let centre = position

        ScrollView(.horizontal) {
            LazyHStack(spacing: gap) {
                ForEach(0..<(count * (Self.laps * 2 + 1)), id: \.self) { index in
                    let system = systems[index % count]
                    OneOSCard(system: system, revision: revision, job: job,
                              open: { open(system) }, setUp: { setUp(system) }, progress: { progress(system) },
                              menu: { menu(for: system) })
                        .frame(width: cardWidth, height: cardHeight)
                        .visualEffect { content, proxy in
                            let frame = proxy.frame(in: .scrollView(axis: .horizontal))
                            let signed = (frame.midX - viewport / 2) / step
                            let distance = min(abs(signed), drum ? 3 : 1)
                            let t = min(distance, 1)
                            let eased = t * t * (3 - 2 * t)
                            return content
                                .scaleEffect(drum ? 1 - 0.12 * min(distance, 2) / 2 : 1 - 0.08 * eased)
                                .rotation3DEffect(.degrees(drum ? -Double(max(-3, min(3, signed))) * 32 : 0),
                                                  axis: (x: 0, y: 1, z: 0), perspective: 1 / 3.2)
                                .brightness(drum ? -0.74 * Double(min(distance, 2.2) / 2.2) : 0)
                                .blur(radius: drum ? 7 * min(distance, 1.5) / 1.5 : 0)
                        }
                        .zIndex(index == centre ? 1 : 0)
                        .id(index)
                }
            }
            .scrollTargetLayout()
            .frame(maxHeight: .infinity)
        }
        .contentMargins(.horizontal, (viewport - cardWidth) / 2, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        .scrollIndicators(.hidden)
        .scrollPosition(id: $position, anchor: .center)
        .scrollClipDisabled()
        .simultaneousGesture(DragGesture(minimumDistance: 2).onChanged { _ in lastTouch = Date() })
    }

    // MARK: More menu

    @ViewBuilder
    private func menu(for system: OneOSSystem) -> some View {
        if system.isInstalled {
            Button("Start fresh") { confirmFresh = system }
            Button("Remove \(system.name)") { confirmRemove = system }
        } else if system.choice != .custom {
            Button("Download") { download(system) }
            Button("I have the file") { pickFile(system) }
            Button("Phone status") { open(system) }
        }
        Button("System details") { details = system }
    }

    private func detailText(_ system: OneOSSystem) -> String {
        var lines = [system.tagline, "\(system.device) build · \(system.status.rawValue)"]
        if let bytes = system.downloadBytes { lines.append("Download: \(OneOSFormat.bytes(bytes))") }
        lines.append("Space needed: \(OneOSFormat.bytes(system.requiredBytes))")
        lines.append(system.isInstalled ? "Set up on this phone" : "Not set up")
        lines.append("Runs inside OneOS on Android 17's kernel. No root, and the screen lock stays on.")
        return lines.joined(separator: "\n")
    }
}

/// A system's card (systems_card.xml): the artwork fills it, clipped to
/// 28pt corners; the badge top-left, the more button top-right, and Set up
/// at the bottom while the system is not set up.
struct OneOSCard<MenuItems: View>: View {
    let system: OneOSSystem
    let revision: Int
    let job: OneOSSetupJob
    let open: () -> Void
    let setUp: () -> Void
    let progress: () -> Void
    @ViewBuilder let menu: () -> MenuItems

    var body: some View {
        let installed = system.isInstalled
        let settingUp = job.busy && job.system == system
        ZStack {
            OneOSArtworkView(system: system)
                .contentShape(.rect)
                .onTapGesture { settingUp ? progress() : open() }
                .accessibilityElement()
                .accessibilityLabel("\(system.name), \(system.device), \(system.status.rawValue)")
                .accessibilityHint(installed ? "Open pre-boot checks for \(system.name)" : "Opens \(system.name)")
                .accessibilityAddTraits(.isButton)

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    badge
                    Spacer(minLength: 12)
                    Menu { menu() } label: {
                        Image(systemName: "ellipsis")
                            .rotationEffect(.degrees(90))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(Circle().fill(OneOSTheme.overlay))
                    }
                    .accessibilityLabel("System options")
                }
                .padding(12)
                Spacer()
                if settingUp {
                    OneOSContainedButton(title: "Setting up · \(job.percent)%", action: progress)
                        .padding(16)
                } else if !installed {
                    OneOSContainedButton(title: "Set up", action: setUp)
                        .padding(16)
                }
            }
        }
        .background(OneOSTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: OneOSTheme.artworkRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OneOSTheme.artworkRadius, style: .continuous)
                .strokeBorder(OneOSTheme.cardStroke, lineWidth: 1)
        )
        .id(revision)
    }

    /// The badge: the phone glyph, 8pt, then the status at 16pt bold.
    private var badge: some View {
        HStack(spacing: 8) {
            Image(systemName: "iphone.gen3")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 20, height: 20)
            Text(system.status.rawValue)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Capsule().fill(OneOSTheme.overlay))
        .accessibilityHidden(true)
    }
}

struct OneOSArtworkView: View {
    let system: OneOSSystem

    var body: some View {
        GeometryReader { proxy in
            if let image = OneOSArtwork.image(system.artwork) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            } else {
                ZStack {
                    LinearGradient(colors: [system.accent, system.accent.opacity(0.35), .black],
                                   startPoint: .top, endPoint: .bottom)
                    Text(system.name)
                        .font(.system(size: 36, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One UI's press: a slight shrink.
struct OneOSPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}
