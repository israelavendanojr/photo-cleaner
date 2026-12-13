import Foundation
import Observation

extension TipSettings {
    /// The shipped defaults, from `ShippedDefaults.json` (JUN-128). The memberwise values are only a starting
    /// point for tests and for reading that file.
    static var standard: TipSettings { ShippedDefaults.bundled.tips }
}

/// One value Developer mode can tune for first-time tips (JUN-168). Adding one is a case here plus its arms
/// below; the Admin Tools panel lists every case on its own.
enum TipTunable: String, CaseIterable, Identifiable, Sendable, AdminTunable {
    case spacing
    case fullScreenCard
    case pauseMilliseconds
    case reminderGap
    case reminderSpacing

    var id: Self { self }

    var title: String {
        switch self {
        case .spacing: "Swipes between tips"
        case .fullScreenCard: "Full-screen tip on card no."
        case .pauseMilliseconds: "Pause before a tip"
        case .reminderGap: "Unused tip comes back after"
        case .reminderSpacing: "Swipes between comebacks"
        }
    }

    /// Shown after the value.
    var unit: String {
        switch self {
        case .spacing, .reminderGap, .reminderSpacing: "swipes"
        case .fullScreenCard: ""
        case .pauseMilliseconds: "ms"
        }
    }

    var range: ClosedRange<Int> {
        switch self {
        case .spacing: 1...30
        case .fullScreenCard: 1...20
        case .pauseMilliseconds: 0...5000
        case .reminderGap, .reminderSpacing: 10...1000
        }
    }

    var step: Int {
        switch self {
        case .spacing, .fullScreenCard: 1
        case .pauseMilliseconds: 250
        case .reminderGap, .reminderSpacing: 10
        }
    }

    /// Where a saved override lives.
    var defaultsKey: String { "tips.\(rawValue)" }

    func value(in settings: TipSettings) -> Int {
        switch self {
        case .spacing: settings.spacing
        case .fullScreenCard: settings.fullScreenCard
        case .pauseMilliseconds: settings.pauseMilliseconds
        case .reminderGap: settings.reminderGap
        case .reminderSpacing: settings.reminderSpacing
        }
    }

    func apply(_ value: Int, to settings: inout TipSettings) {
        switch self {
        case .spacing: settings.spacing = value
        case .fullScreenCard: settings.fullScreenCard = value
        case .pauseMilliseconds: settings.pauseMilliseconds = value
        case .reminderGap: settings.reminderGap = value
        case .reminderSpacing: settings.reminderSpacing = value
        }
    }
}

/// The one place tips' spacing comes from. `FeedViewModel` reads `settings`.
///
/// Developer mode can override any `TipTunable`; overrides are saved in `UserDefaults` and apply
/// live. With Developer mode off they're kept but ignored, so the app runs on `baseline`.
@Observable
@MainActor
final class TipTunables {
    static let shared = TipTunables(baseline: .standard, defaults: .standard, devMode: .shared)

    /// The shipped defaults (`ShippedDefaults.json`), shown beside each field as its default.
    let baseline: TipSettings
    private var overrides: [TipTunable: Int]
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let devMode: DevMode?

    /// Without `devMode` nothing is ever overridden; without `defaults` overrides only live in memory.
    /// A saved value that matches its default (say, after it shipped as the default, JUN-128) is dropped
    /// here, so it shows as the default rather than as a change.
    init(baseline: TipSettings = .standard, defaults: UserDefaults?, devMode: DevMode?) {
        self.baseline = baseline
        self.defaults = defaults
        self.devMode = devMode
        var saved: [TipTunable: Int] = [:]
        for tunable in TipTunable.allCases {
            if let value = defaults?.object(forKey: tunable.defaultsKey) as? Int {
                let value = Self.clamped(value, to: tunable.range)
                if value == tunable.value(in: baseline) {
                    defaults?.removeObject(forKey: tunable.defaultsKey)
                } else {
                    saved[tunable] = value
                }
            }
        }
        overrides = saved
    }

    /// Fixed values that never change: tests, previews, and mocks given explicit tunables.
    static func fixed(_ settings: TipSettings = .standard) -> TipTunables {
        TipTunables(baseline: settings, defaults: nil, devMode: nil)
    }

    /// Overrides are being applied.
    var appliesOverrides: Bool { devMode?.isEnabled ?? false }

    /// What the app uses right now.
    var settings: TipSettings {
        guard appliesOverrides else { return baseline }
        var settings = baseline
        for (tunable, value) in overrides { tunable.apply(value, to: &settings) }
        return settings
    }

    /// What was tuned, for "Save as defaults" (JUN-128): the shipped settings with the saved overrides on
    /// top, whether or not Developer mode is on.
    var tunedSettings: TipSettings {
        var settings = TipSettings.standard
        for (tunable, value) in overrides { tunable.apply(value, to: &settings) }
        return settings
    }

    func value(_ tunable: TipTunable) -> Int { tunable.value(in: settings) }

    func defaultValue(_ tunable: TipTunable) -> Int { tunable.value(in: baseline) }

    /// Clamped to the tunable's range. Setting the default clears the override.
    func set(_ tunable: TipTunable, _ value: Int) {
        let value = Self.clamped(value, to: tunable.range)
        if value == defaultValue(tunable) {
            overrides[tunable] = nil
            defaults?.removeObject(forKey: tunable.defaultsKey)
        } else {
            overrides[tunable] = value
            defaults?.set(value, forKey: tunable.defaultsKey)
        }
    }

    func resetToDefaults() {
        for tunable in TipTunable.allCases { defaults?.removeObject(forKey: tunable.defaultsKey) }
        overrides = [:]
    }

    /// Some value differs from its default.
    var isCustomized: Bool { !overrides.isEmpty }

    private static func clamped(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
