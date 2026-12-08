import Foundation
import Observation

/// How many free tries a day each locked feature gets (JUN-167): saved trims, applied compressions and queued
/// flattens a free user can commit before the paywall. Only counted while the feature is locked for the plan
/// (`TrialUses`); 0 goes straight to the paywall, as before trials.
struct TrialLimits: Equatable, Sendable {
    var videoTrimmer = 1
    var videoCompression = 1
    var livePhotoFlatten = 1

    /// The shipped defaults, from `ShippedDefaults.json` (JUN-128). The memberwise values are only a
    /// starting point for tests and for reading that file.
    static var standard: TrialLimits { ShippedDefaults.bundled.trials }

    /// No free tries: every locked feature asks for the unlock at once.
    static let none = TrialLimits(videoTrimmer: 0, videoCompression: 0, livePhotoFlatten: 0)

    /// Free uses a day of `feature`. Features without trials get none.
    func usesPerDay(_ feature: TierFeature) -> Int {
        TrialTunable(feature: feature)?.value(in: self) ?? 0
    }
}

/// One feature's free uses a day, tunable in Developer mode. Adding one is a case here plus its arms below and
/// its line in `ShippedDefaults.json`; the Admin Tools panel lists every case on its own. The raw values are the
/// features' own.
enum TrialTunable: String, CaseIterable, Identifiable, Sendable, AdminTunable {
    case videoTrimmer
    case videoCompression
    case livePhotoFlatten

    init?(feature: TierFeature) {
        self.init(rawValue: feature.rawValue)
    }

    var id: Self { self }

    var feature: TierFeature {
        switch self {
        case .videoTrimmer: .videoTrimmer
        case .videoCompression: .videoCompression
        case .livePhotoFlatten: .livePhotoFlatten
        }
    }

    var title: String { feature.title }

    /// Shown after the value.
    var unit: String { "per day" }

    var range: ClosedRange<Int> { 0...20 }

    var step: Int { 1 }

    /// Where a saved override lives.
    var defaultsKey: String { "trials.\(rawValue)" }

    func value(in limits: TrialLimits) -> Int {
        switch self {
        case .videoTrimmer: limits.videoTrimmer
        case .videoCompression: limits.videoCompression
        case .livePhotoFlatten: limits.livePhotoFlatten
        }
    }

    func apply(_ value: Int, to limits: inout TrialLimits) {
        switch self {
        case .videoTrimmer: limits.videoTrimmer = value
        case .videoCompression: limits.videoCompression = value
        case .livePhotoFlatten: limits.livePhotoFlatten = value
        }
    }
}

/// The one place the free tries' limits come from. `FeedViewModel` reads `limits`.
///
/// Developer mode can override any `TrialTunable`; overrides are saved in `UserDefaults` and apply
/// live. With Developer mode off they're kept but ignored, so the app runs on `baseline`.
@Observable
@MainActor
final class TrialTunables {
    static let shared = TrialTunables(baseline: .standard, defaults: .standard, devMode: .shared)

    /// The shipped defaults (`ShippedDefaults.json`), shown beside each field as its default.
    let baseline: TrialLimits
    private var overrides: [TrialTunable: Int]
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let devMode: DevMode?

    /// Without `devMode` nothing is ever overridden; without `defaults` overrides only live in memory.
    /// A saved value that matches its default is dropped here, so it shows as the default rather than as a change.
    init(baseline: TrialLimits = .standard, defaults: UserDefaults?, devMode: DevMode?) {
        self.baseline = baseline
        self.defaults = defaults
        self.devMode = devMode
        var saved: [TrialTunable: Int] = [:]
        for tunable in TrialTunable.allCases {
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
    static func fixed(_ limits: TrialLimits = .standard) -> TrialTunables {
        TrialTunables(baseline: limits, defaults: nil, devMode: nil)
    }

    /// Overrides are being applied.
    var appliesOverrides: Bool { devMode?.isEnabled ?? false }

    /// What the app uses right now.
    var limits: TrialLimits {
        guard appliesOverrides else { return baseline }
        var limits = baseline
        for (tunable, value) in overrides { tunable.apply(value, to: &limits) }
        return limits
    }

    /// What was tuned, for "Save as defaults" (JUN-128): the shipped limits with the saved overrides on
    /// top, whether or not Developer mode is on.
    var tunedLimits: TrialLimits {
        var limits = TrialLimits.standard
        for (tunable, value) in overrides { tunable.apply(value, to: &limits) }
        return limits
    }

    func value(_ tunable: TrialTunable) -> Int { tunable.value(in: limits) }

    func defaultValue(_ tunable: TrialTunable) -> Int { tunable.value(in: baseline) }

    /// Clamped to the tunable's range. Setting the default clears the override.
    func set(_ tunable: TrialTunable, _ value: Int) {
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
        for tunable in TrialTunable.allCases { defaults?.removeObject(forKey: tunable.defaultsKey) }
        overrides = [:]
    }

    /// Some value differs from its default.
    var isCustomized: Bool { !overrides.isEmpty }

    private static func clamped(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
