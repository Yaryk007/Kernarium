// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import UIKit

/// OnboardingActivity: Welcome to OneOS → Prerequisites → Before you start,
/// on the blue radial glow. On iPhone nothing needs root or a removed screen lock.
struct OneOSOnboardingView: View {
    let done: () -> Void

    @State private var page = 0
    @State private var titleStart = Date()
    @State private var buttonShown = false
    @State private var contentShown = true
    @State private var jit = OneOSChecks.isTraced()

    private var title: String {
        switch page {
        case 0: "Welcome to OneOS"
        case 1: "Prerequisites"
        default: "Before you start"
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                background(height: proxy.size.height)
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(spacing: 0) {
                            if page == 0 {
                                Spacer(minLength: 0)
                                if let icon = OneOSArtwork.image("oneos_icon") {
                                    Image(uiImage: icon)
                                        .resizable()
                                        .frame(width: 112, height: 112)
                                        .padding(.bottom, 24)
                                        .accessibilityHidden(true)
                                }
                            }
                            OneOSAnimatedTitle(text: title, start: titleStart, animated: page == 0)
                                .padding(.top, page == 0 ? 0 : 94)
                            if page > 0 {
                                VStack(spacing: 0) { rows }
                                    .padding(.top, 52)
                            }
                            if page == 0 { Spacer(minLength: 0) }
                        }
                        .frame(maxWidth: min(480, proxy.size.width - 48))
                        .frame(maxWidth: .infinity, minHeight: page == 0 ? proxy.size.height - 110 : nil)
                        .padding(.top, 12)
                        .padding(.bottom, 24)
                        .opacity(contentShown ? 1 : 0)
                        .offset(y: contentShown ? 0 : 18)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)

                    Button(action: next) {
                        Text(page == 0 ? "Get started" : "Continue")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 268)
                            .frame(minHeight: 58)
                            .background(Capsule().fill(OneOSTheme.primary))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(OneOSPressStyle())
                    .opacity(buttonShown ? 1 : 0)
                    .offset(y: buttonShown ? 0 : proxy.size.height * 0.08)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: page) {
            guard page == 0 else { return }
            buttonShown = false
            titleStart = Date()
            // The button rises once the last letter has settled.
            let letters = Double(title.count)
            try? await Task.sleep(for: .seconds(letters * OneOSAnimatedTitle.stagger + 1.0 + 0.18))
            withAnimation(.spring(response: 0.63, dampingFraction: 0.65)) { buttonShown = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            jit = OneOSChecks.isTraced()
        }
    }

    private func background(height: CGFloat) -> some View {
        ZStack {
            RadialGradient(stops: [.init(color: OneOSTheme.onboardingTop, location: 0),
                                   .init(color: OneOSTheme.onboardingCenter, location: 0.5),
                                   .init(color: OneOSTheme.onboardingBottom, location: 1)],
                           center: .top, startRadius: 0, endRadius: max(900, height))
            // Before you start: the glow settles toward the top.
            LinearGradient(stops: [.init(color: OneOSTheme.hex(0x010101, alpha: 0), location: 0),
                                   .init(color: OneOSTheme.hex(0x010101), location: 0.5),
                                   .init(color: OneOSTheme.hex(0x010101), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .opacity(page == 2 ? 1 : 0)
                .animation(.easeOut(duration: 1.1).delay(0.15), value: page)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var rows: some View {
        if page == 1 {
            OneOSOnboardingRow(symbol: "bolt.shield", title: "JIT",
                               summary: "Systems run fastest with JIT, which StikDebug turns on as a system boots. Without it they still start, slowly.",
                               status: jit ? "On · ready" : "Off · turns on as it boots", first: true)
            OneOSOnboardingRow(symbol: "lock.iphone", title: "Screen lock",
                               summary: "Your passcode, Face ID and Touch ID stay on. Each system runs inside OneOS, so iOS's data is never at risk.",
                               status: "Stays on · ready")
            OneOSOnboardingRow(symbol: "checkmark.shield", title: "Root",
                               summary: "Not needed on iPhone. Nothing is flashed or rooted.",
                               status: nil)
        } else {
            OneOSOnboardingRow(symbol: "info.circle", title: "OneOS is experimental",
                               summary: "The app runs another system on your iPhone without flashing. Things may break.",
                               status: nil, first: true)
            OneOSOnboardingRow(symbol: "folder", title: "Back up your data",
                               summary: "Apps and data in each system stay inside OneOS. Removing OneOS deletes them, so back up what matters.",
                               status: nil)
            OneOSOnboardingRow(symbol: "hand.raised", title: "Guided Access is recommended",
                               summary: "Turn it on in Settings › Accessibility › Guided Access and triple-click the side button after booting, so iOS swipes don't leave the system.",
                               status: nil)
            OneOSOnboardingRow(symbol: "internaldrive", title: "Data and apps",
                               summary: "Apps in the other system can't reach iOS's data. Install only apps you trust all the same.",
                               status: nil)
        }
    }

    private func next() {
        guard page < 2 else { done(); return }
        contentShown = false
        page += 1
        withAnimation(.timingCurve(0, 0, 0.2, 1, duration: 0.32)) { contentShown = true }
    }
}

/// A CardItemView row: the icon, the title, the summary and the status, with
/// a divider above every row but the first.
struct OneOSOnboardingRow: View {
    let symbol: String
    let title: String
    let summary: String
    let status: String?
    var first = false

    var body: some View {
        VStack(spacing: 0) {
            if !first { Divider().overlay(.white.opacity(0.12)).padding(.leading, 62) }
            HStack(alignment: .top, spacing: 18) {
                Image(systemName: symbol)
                    .font(.system(size: 22))
                    .foregroundStyle(OneOSTheme.icon)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 18)).foregroundStyle(.white)
                    Text([summary, status].compactMap(\.self).joined(separator: "\n"))
                        .font(.system(size: 14))
                        .foregroundStyle(OneOSTheme.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
        }
        .accessibilityElement(children: .combine)
    }
}

/// AnimatedTitleView: each letter fades in and slides from the right out of
/// a blur, 7 frames after the one before it.
struct OneOSAnimatedTitle: View {
    static let stagger = 7.0 / 60.0
    private static let fade = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.333, y: 0),
                                               endControlPoint: UnitPoint(x: 0.667, y: 1))
    private static let move = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.22, y: 0.25),
                                               endControlPoint: UnitPoint(x: 0, y: 1))

    let text: String
    let start: Date
    let animated: Bool

    var body: some View {
        let letters = Array(text)
        let total = Double(letters.count) * Self.stagger + 1.0
        TimelineView(.animation(paused: !animated || Date().timeIntervalSince(start) > total)) { context in
            let elapsed = animated ? context.date.timeIntervalSince(start) : .greatestFiniteMagnitude
            HStack(spacing: 0) {
                ForEach(letters.indices, id: \.self) { index in
                    let local = elapsed - Double(index) * Self.stagger
                    let alpha = Self.fade.value(at: min(max(local / 0.5, 0), 1))
                    let movement = Self.move.value(at: min(max(local / 1.0, 0), 1))
                    Text(String(letters[index]))
                        .opacity(alpha)
                        .offset(x: 80 * (1 - movement))
                        .blur(radius: 14 * (1 - movement))
                }
            }
            .font(.system(size: 32, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
}
