// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import UIKit

/// The OneOS front end: Before you start, then the picker, a system's page
/// and Settings. `boot` hands the chosen, installed system to Andarium.
struct OneOSRootView: View {
    let boot: (GuestSystemChoice) -> Void

    @State private var acknowledged = UserDefaults.standard.bool(forKey: OneOSPreferences.acknowledgedKey)
    @State private var path: [OneOSRoute] = []

    var body: some View {
        Group {
            if acknowledged {
                NavigationStack(path: $path) {
                    OneOSPickerView(open: { path.append(.system($0)) }, settings: { path.append(.settings) })
                        .navigationDestination(for: OneOSRoute.self) { route in
                            switch route {
                            case .system(let system):
                                OneOSSystemPage(system: system, boot: boot)
                            case .settings:
                                OneOSSettingsView(open: { path.append(.system($0)) }, about: { path.append(.about) })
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
        .tint(OneOSTheme.blue)
        .background(OneOSTheme.background.ignoresSafeArea())
    }
}

nonisolated enum OneOSRoute: Hashable, Sendable {
    case system(OneOSSystem)
    case settings
    case about
}

/// The wordmark: the icon, "One" in white and "OS" in blue.
struct OneOSWordmark: View {
    var size: CGFloat = 34

    var body: some View {
        HStack(spacing: size * 0.4) {
            if let icon = OneOSArtwork.image("oneos_icon") {
                Image(uiImage: icon)
                    .resizable()
                    .frame(width: size * 1.25, height: size * 1.25)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.36, style: .continuous))
                    .accessibilityHidden(true)
            }
            Text("\(Text("One").foregroundStyle(.white))\(Text("OS").foregroundStyle(OneOSTheme.lightBlue))")
                .font(.system(size: size, weight: .bold))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("OneOS")
        .accessibilityAddTraits(.isHeader)
    }
}

/// The OS picker: large artwork cards in a carousel, the last chosen one
/// centred. Cards shrink and dim as they leave the centre; a selection change
/// gives a haptic tick.
struct OneOSPickerView: View {
    let open: (OneOSSystem) -> Void
    let settings: () -> Void

    @State private var systems = OneOSSystem.listed
    @State private var centred: String?
    @State private var revision = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                OneOSWordmark()
                Spacer()
                Button(action: settings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 24, weight: .regular))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .contentShape(.rect)
                }
                .accessibilityLabel("Settings")
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 18)

            GeometryReader { proxy in
                let cardWidth = min(proxy.size.width * 0.66, 420)
                let cardHeight = min(proxy.size.height - 40, cardWidth * 2.0)
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 14) {
                        ForEach(systems) { system in
                            OneOSCard(system: system, revision: revision, open: { open(system) })
                                .frame(width: cardWidth, height: cardHeight)
                                .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                    content
                                        .scaleEffect(1 - abs(phase.value) * 0.12)
                                        .opacity(1 - abs(phase.value) * 0.35)
                                }
                                .id(system.id)
                        }
                    }
                    .scrollTargetLayout()
                    .frame(maxHeight: .infinity)
                }
                .contentMargins(.horizontal, (proxy.size.width - cardWidth) / 2, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                .scrollIndicators(.hidden)
                .scrollPosition(id: $centred, anchor: .center)
            }

            if let current = systems.first(where: { $0.id == centred }) {
                VStack(spacing: 4) {
                    Text(current.name)
                        .font(.title3.weight(.semibold))
                    Text(current.isInstalled ? "\(current.device) · Ready" : current.device)
                        .font(.subheadline)
                        .foregroundStyle(OneOSTheme.secondary)
                }
                .padding(.vertical, 18)
                .animation(.snappy, value: centred)
                .accessibilityElement(children: .combine)
            }
        }
        .background(OneOSTheme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: centred)
        .onAppear {
            systems = OneOSSystem.listed
            revision += 1
            if centred == nil {
                let last = OneOSPreferences.lastSystem ?? SystemInstallation.activeChoice ?? .oneOSOneui95
                centred = (OneOSSystem.listed.first { $0.choice == last } ?? systems.first)?.id
            }
        }
        .onChange(of: centred) { _, id in
            if let choice = systems.first(where: { $0.id == id })?.choice { OneOSPreferences.lastSystem = choice }
        }
    }
}

/// A system's card: its artwork, the status chip and the "more" menu.
struct OneOSCard: View {
    let system: OneOSSystem
    let revision: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            ZStack(alignment: .top) {
                OneOSArtworkView(system: system)
                HStack(alignment: .top) {
                    OneOSStatusChip(system: system)
                    Spacer()
                    Menu {
                        Button("Open", systemImage: "arrow.up.right", action: open)
                        if system.isInstalled {
                            Label("Installed", systemImage: "checkmark.circle")
                        } else if let bytes = system.downloadBytes {
                            Label("Download \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))",
                                  systemImage: "arrow.down.circle")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .rotationEffect(.degrees(90))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 52, height: 52)
                            .background(Circle().fill(.black.opacity(0.72)))
                    }
                    .accessibilityLabel("More for \(system.name)")
                }
                .padding(14)
            }
            .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 40, style: .continuous)
                    .strokeBorder(.white.opacity(0.10), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
        }
        .buttonStyle(OneOSPressStyle())
        .accessibilityLabel("\(system.name), \(system.device), \(system.status.rawValue)")
        .accessibilityHint(system.isInstalled ? "Opens the checks before booting" : "Opens setup")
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

struct OneOSStatusChip: View {
    let system: OneOSSystem

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: system.isInstalled ? "checkmark.circle.fill" : "iphone.gen3")
                .font(.system(size: 17, weight: .semibold))
            Text(system.isInstalled ? "Ready" : system.status.rawValue)
                .font(.system(size: 18, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .frame(height: 52)
        .background(Capsule().fill(.black.opacity(0.72)))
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
