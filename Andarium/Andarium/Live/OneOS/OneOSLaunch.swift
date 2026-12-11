// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import Foundation

/// Hands a booted OneOS choice to Andarium: applies the OneOS settings to the
/// model, then starts the system once Home has laid out its display.
enum OneOSLaunch {
    /// Shell commands a booted guest takes when Speed mode is on: half-length
    /// animations and fewer background scans.
    nonisolated static let speedCommands = [
        "settings put global window_animation_scale 0.5",
        "settings put global transition_animation_scale 0.5",
        "settings put global animator_duration_scale 0.5",
        "settings put global wifi_scan_always_enabled 0",
        "settings put global ble_scan_always_enabled 0",
        "device_config put activity_manager max_cached_processes 12",
    ].joined(separator: "; ")

    static func begin(_ model: AppModel) {
        if OneOSPreferences.speedMode {
            let choices = model.resolutionChoices
            model.chooseResolution(choices.scale(at: 0))
        }
        model.setHeatLimit(OneOSPreferences.thermalManager)
        Task { @MainActor in
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(20)
            while clock.now < deadline {
                if case .home = model.phase, model.displayPoints != nil,
                   model.plan.allowsStart, model.host.runsGuestGraphics {
                    model.start(.normal)
                    return
                }
                guard case .home = model.phase else { return }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
    }
}
