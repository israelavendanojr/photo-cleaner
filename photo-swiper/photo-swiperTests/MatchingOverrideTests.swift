import Foundation
import Testing
@testable import photo_swiper

/// JUN-128: once tuned values ship as the defaults, a value saved on the phone that now matches its
/// default shows as the default, not as a change. Each tunable set drops such an override at launch.
@MainActor
struct MatchingOverrideTests {
    private func devModeOn() -> DevMode { DevMode(environment: .debug, defaults: freshDefaults()) }

    @Test func freeTier() {
        let defaults = freshDefaults()
        defaults.set(FreeTierLimits.standard.allowance.cap, forKey: FreeTierTunable.swipeCap.defaultsKey)
        defaults.set(FreeTierLimits.standard.allowance.refillAmount + 1, forKey: FreeTierTunable.refillAmount.defaultsKey)
        let tier = FreeTierTunables(defaults: defaults, devMode: devModeOn())

        #expect(tier.isCustomized, "A value that still differs stays a change")
        tier.set(.refillAmount, tier.defaultValue(.refillAmount))
        #expect(!tier.isCustomized)
        #expect(defaults.object(forKey: FreeTierTunable.swipeCap.defaultsKey) == nil)
    }

    @Test func aTunedValueSurvivesALaunchWhoseBaselineMatchesIt() {
        // A tuned one-minute refill, then one launch with debug's `-refillSoon` (a one-minute baseline).
        let defaults = freshDefaults()
        defaults.set(1, forKey: FreeTierTunable.refillIntervalMinutes.defaultsKey)
        _ = FreeTierTunables(baseline: FreeTierLimits(allowance: .refillSoon), defaults: defaults, devMode: devModeOn())
        #expect(defaults.object(forKey: FreeTierTunable.refillIntervalMinutes.defaultsKey) as? Int == 1)
        #expect(FreeTierTunables(defaults: defaults, devMode: devModeOn()).value(.refillIntervalMinutes) == 1)
    }

    @Test func featureAvailability() {
        let defaults = freshDefaults()
        let baseline = [TierFeature: PlanAccess].standard
        for feature in TierFeature.allCases {
            defaults.set(baseline[feature]!.free.rawValue, forKey: feature.defaultsKey(.free))
        }
        let differing: FeatureAccess = baseline[.sharing]!.paid == .off ? .unlocked : .off
        defaults.set(differing.rawValue, forKey: TierFeature.sharing.defaultsKey(.paid))
        let features = FeatureAvailabilityTunables(defaults: defaults, devMode: devModeOn())

        #expect(TierFeature.allCases.allSatisfy { defaults.object(forKey: $0.defaultsKey(.free)) == nil })
        #expect(features.planAccess(.sharing).paid == differing, "A value that still differs stays a change")
        features.set(.sharing, on: .paid, baseline[.sharing]!.paid)
        #expect(!features.isCustomized)
    }

    @Test func aMigratedLegacyOverrideIsNotPruned() {
        // Before JUN-87 one key set both plans. Migration writes only the plans that differ.
        let defaults = freshDefaults()
        defaults.set("off", forKey: TierFeature.duplicates.legacyDefaultsKey)
        let features = FeatureAvailabilityTunables(defaults: defaults, devMode: devModeOn())
        #expect(features.planAccess(.duplicates) == PlanAccess(free: .off, paid: .off))
    }

    @Test func topCategories() {
        let defaults = freshDefaults()
        defaults.set(TopCategoriesLimits.standard.count, forKey: TopCategoriesTunable.count.defaultsKey)
        let freeRows = TopCategoriesLimits.standard.freeRows == 0 ? 1 : 0
        defaults.set(freeRows, forKey: TopCategoriesTunable.freeRows.defaultsKey)
        let tunables = TopCategoriesTunables(defaults: defaults, devMode: devModeOn())

        #expect(defaults.object(forKey: TopCategoriesTunable.count.defaultsKey) == nil)
        #expect(tunables.value(.freeRows) == freeRows, "A value that still differs stays a change")
    }

    @Test func compression() {
        let defaults = freshDefaults()
        let standard = CompressionTunable.audioKbps.value(in: .standard)
        defaults.set(standard, forKey: CompressionTunable.audioKbps.defaultsKey)
        let maxKbps = CompressionTunable.maxKbps.value(in: .standard) + 250
        defaults.set(maxKbps, forKey: CompressionTunable.maxKbps.defaultsKey)
        let tunables = CompressionTunables(defaults: defaults, devMode: devModeOn())

        #expect(defaults.object(forKey: CompressionTunable.audioKbps.defaultsKey) == nil)
        #expect(tunables.value(.maxKbps) == maxKbps, "A value that still differs stays a change")
    }
}
