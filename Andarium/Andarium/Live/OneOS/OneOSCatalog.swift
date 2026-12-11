// SPDX-License-Identifier: GPL-2.0-or-later
// The OneOS front end for iOS. Its look follows OneOS by Fahad Ali Javed
// (https://github.com/fahadalijaved/OneOS, Apache License 2.0); the systems run in
// Andarium's virtual machine, so nothing on the iPhone is replaced and neither
// root nor removing the passcode is needed.

import SwiftUI
import UIKit

/// What the OneOS picker shows of a system Andarium can install.
nonisolated struct OneOSSystem: Identifiable, Hashable, Sendable {
    /// The card's badge, as OneOS words it.
    enum Status: String, Sendable {
        case optimised = "Optimised"
        case experimental = "Experimental"
    }

    let choice: GuestSystemChoice
    let name: String
    let device: String
    let tagline: String
    let artwork: String
    let status: Status
    let accent: Color

    var id: String { choice.rawValue }

    static func == (lhs: OneOSSystem, rhs: OneOSSystem) -> Bool { lhs.choice == rhs.choice }
    func hash(into hasher: inout Hasher) { hasher.combine(choice) }

    var isInstalled: Bool {
        SystemInstallation.selection(in: SystemInstallation.directory(for: choice)) == choice
    }

    /// Download size, where the catalog knows it.
    var downloadBytes: Int64? {
        if choice == .lineage || choice == .lineageGApps { return SystemInstallation.officialBytes }
        return choice.oneOSImage?.bytes
    }

    /// Room a setup needs: the download, its unpacked disk and some to spare.
    var requiredBytes: Int64 {
        guard let download = downloadBytes else { return 12 << 30 }
        return download * 3 + (2 << 30)
    }

    static let all: [OneOSSystem] = [
        .init(choice: .oneOSOneui95, name: "One UI 9.5", device: "Galaxy S26 Ultra",
              tagline: "Samsung’s One UI, inside your iPhone.", artwork: "oneos_oneui",
              status: .experimental, accent: Color(red: 0.24, green: 0.44, blue: 0.88)),
        .init(choice: .oneOSFindN6, name: "ColorOS 17", device: "Find N6",
              tagline: "Silky Smooth. Flow with AI.", artwork: "oneos_coloros",
              status: .experimental, accent: Color(red: 0.55, green: 0.42, blue: 0.86)),
        .init(choice: .oneOSFindX9UIn1105, name: "ColorOS 17", device: "Find X9 Ultra",
              tagline: "Silky Smooth. Flow with AI.", artwork: "oneos_coloros",
              status: .experimental, accent: Color(red: 0.55, green: 0.42, blue: 0.86)),
        .init(choice: .oneOSOxygen17Pad, name: "ColorOS 17", device: "OnePlus Pad 4",
              tagline: "Silky Smooth. Flow with AI.", artwork: "oneos_coloros",
              status: .experimental, accent: Color(red: 0.55, green: 0.42, blue: 0.86)),
        .init(choice: .oneOSHyperosHongkong, name: "HyperOS 4", device: "Global",
              tagline: "Xiaomi HyperOS, global build.", artwork: "oneos_hyperos_global",
              status: .experimental, accent: Color(red: 0.95, green: 0.45, blue: 0.20)),
        .init(choice: .oneOSHyperosLhasa, name: "HyperOS", device: "Xiaomi 18 Fold",
              tagline: "Xiaomi HyperOS.", artwork: "oneos_hyperos",
              status: .experimental, accent: Color(red: 0.95, green: 0.45, blue: 0.20)),
        .init(choice: .oneOSNothingMetroid, name: "Nothing OS 5.0", device: "Nothing Phone",
              tagline: "Dots, glyphs and nothing else.", artwork: "oneos_nothing",
              status: .experimental, accent: Color(red: 0.85, green: 0.12, blue: 0.16)),
        .init(choice: .oneOSNothingAsteroids, name: "Nothing OS 5.0", device: "Phone (A series)",
              tagline: "Dots, glyphs and nothing else.", artwork: "oneos_nothing",
              status: .experimental, accent: Color(red: 0.85, green: 0.12, blue: 0.16)),
        .init(choice: .oneOSPixelYogi, name: "Pixel UI", device: "Pixel 11 Fold",
              tagline: "Google’s own Android.", artwork: "oneos_pixel18",
              status: .experimental, accent: Color(red: 0.26, green: 0.52, blue: 0.96)),
        .init(choice: .oneOSPixelKodiak, name: "Pixel UI", device: "Pixel 11 Pro",
              tagline: "Google’s own Android.", artwork: "oneos_pixel18",
              status: .experimental, accent: Color(red: 0.26, green: 0.52, blue: 0.96)),
        .init(choice: .oneOSPixelKomodo, name: "Pixel UI", device: "Pixel 9 Pro XL",
              tagline: "Google’s own Android.", artwork: "oneos_pixel",
              status: .experimental, accent: Color(red: 0.26, green: 0.52, blue: 0.96)),
        .init(choice: .oneOSOxygen16, name: "OxygenOS 16", device: "OnePlus",
              tagline: "Fast and smooth.", artwork: "oneos_oxygenos",
              status: .experimental, accent: Color(red: 0.90, green: 0.10, blue: 0.20)),
        .init(choice: .oneOSOriginos7, name: "OriginOS 7", device: "vivo",
              tagline: "vivo’s OriginOS.", artwork: "oneos_originos",
              status: .experimental, accent: Color(red: 0.20, green: 0.55, blue: 0.95)),
        .init(choice: .oneOSInfinityx, name: "Infinity-X 4.1", device: "Find X9 Ultra",
              tagline: "Clean AOSP, endless polish.", artwork: "oneos_infinity",
              status: .experimental, accent: Color(red: 0.30, green: 0.45, blue: 0.95)),
        .init(choice: .oneOSPixelosOnyx, name: "PixelOS 17", device: "POCO F7",
              tagline: "Pixel feel, any phone.", artwork: "oneos_pixelos",
              status: .experimental, accent: Color(red: 0.25, green: 0.70, blue: 0.85)),
        .init(choice: .oneOSEvoxGarnet, name: "Evolution X 17", device: "Redmi Note 13 Pro",
              tagline: "Pixel goodies, evolved.", artwork: "oneos_evox",
              status: .experimental, accent: Color(red: 0.45, green: 0.35, blue: 0.95)),
        .init(choice: .oneOSLineage24, name: "LineageOS 24", device: "OnePlus 15",
              tagline: "Open, private, yours.", artwork: "oneos_lineage",
              status: .experimental, accent: Color(red: 0.10, green: 0.70, blue: 0.60)),
        .init(choice: .lineage, name: "LineageOS 24", device: "Andarium official",
              tagline: "The tuned guest. Fastest on iPhone.", artwork: "oneos_lineage",
              status: .optimised, accent: Color(red: 0.10, green: 0.70, blue: 0.60)),
    ]

    static func system(for choice: GuestSystemChoice) -> OneOSSystem? {
        all.first { $0.choice == choice }
    }

    /// A custom image the person loaded, shown once it is installed.
    static let custom = OneOSSystem(
        choice: .custom, name: "Custom GSI", device: "Loaded from Files",
        tagline: "An Andarium-compatible Android image.", artwork: "oneos_android18",
        status: .experimental, accent: Color(red: 0.45, green: 0.50, blue: 0.60))

    /// The systems the picker lists: the catalog, then a custom image once one is installed.
    static var listed: [OneOSSystem] {
        all + (custom.isInstalled ? [custom] : [])
    }
}

nonisolated enum OneOSArtwork {
    nonisolated(unsafe) private static let cache = NSCache<NSString, UIImage>()

    static func image(_ name: String) -> UIImage? {
        if let cached = cache.object(forKey: name as NSString) { return cached }
        for ext in ["webp", "png"] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext),
               let image = UIImage(contentsOfFile: url.path) {
                cache.setObject(image, forKey: name as NSString)
                return image
            }
        }
        return nil
    }
}

/// OneOS's night palette and sizes (values-night/colors*.xml, dimens.xml).
nonisolated enum OneOSTheme {
    static func hex(_ value: UInt32, alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255, opacity: alpha)
    }

    static let background = hex(0x000000)        // oneos_page_background
    static let prebootPage = hex(0x010102)       // preboot_page
    static let card = hex(0x17171A)              // preboot_card, catalog_card_bg
    static let checkSurface = hex(0x2E2E30)      // oneos_check_surface
    static let prebootSecondary = hex(0x848487)  // preboot_secondary
    static let prebootPrimary = hex(0x387AFF)    // preboot_primary
    static let primary = hex(0x2F6FE0)           // oneos_primary
    static let primaryText = hex(0x6E9BFF)       // oneos_primary_text
    static let brandBlue = hex(0x1C5FD6)         // oneos_blue
    static let secondary = hex(0xA6A6A6)         // oneos_text_secondary
    static let body = hex(0xD0D0D0)              // oneos_text_body
    static let icon = hex(0xD0D0D0)              // oneos_icon
    static let buttonSecondary = hex(0x333333)   // oneos_button_secondary_bg
    static let ringTrack = hex(0x2C313A)         // oneos_ring_track
    static let stepPending = hex(0x6B7280)       // oneos_step_pending
    static let overlay = hex(0x010102, alpha: 0.6) // catalog_overlay_bg (#99010102)
    static let cardStroke = Color.white.opacity(0.2) // #33FFFFFF
    static let ok = hex(0x3EB66E)                // oui functional green
    static let warn = hex(0xE7832B)              // oui functional orange
    static let block = hex(0xF0433E)             // oui functional red
    static let onboardingTop = hex(0x00233F)
    static let onboardingCenter = hex(0x081928)
    static let onboardingBottom = hex(0x101010)

    /// sesl_rounded_corner_radius: the corners of every One UI card.
    static let cardRadius: CGFloat = 26
    /// catalog_card_clip: the artwork's corners.
    static let artworkRadius: CGFloat = 28

    /// A check tile tinted by its level: 16% of the level's colour over the neutral surface.
    static func tile(_ level: OneOSLevel) -> Color {
        switch level {
        case .ok, .info: checkSurface
        case .warn: hex(0x4B3E33)
        case .block: hex(0x4E2F31)
        }
    }
}

nonisolated enum OneOSLevel: Sendable { case ok, info, warn, block }

/// Settings the OneOS front end keeps.
nonisolated enum OneOSPreferences {
    static let acknowledgedKey = "oneosAcknowledgedBeforeYouStart"
    static let lastSystemKey = "oneosLastSystem"
    static let speedModeKey = "oneosSpeedMode"
    static let guidedAccessTipKey = "oneosGuidedAccessTip"
    static let thermalKey = "oneosThermalManager"
    static let newLookKey = "oneosNewLook"

    static var speedMode: Bool {
        get { UserDefaults.standard.object(forKey: speedModeKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: speedModeKey) }
    }
    static var guidedAccessTip: Bool {
        get { UserDefaults.standard.object(forKey: guidedAccessTipKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: guidedAccessTipKey) }
    }
    static var thermalManager: Bool {
        get { UserDefaults.standard.object(forKey: thermalKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: thermalKey) }
    }
    /// Interface style: Classic (false, the default) or New look.
    static var newLook: Bool {
        get { UserDefaults.standard.bool(forKey: newLookKey) }
        set { UserDefaults.standard.set(newValue, forKey: newLookKey) }
    }
    static var lastSystem: GuestSystemChoice? {
        get { UserDefaults.standard.string(forKey: lastSystemKey).flatMap(GuestSystemChoice.init(rawValue:)) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: lastSystemKey) }
    }
}
