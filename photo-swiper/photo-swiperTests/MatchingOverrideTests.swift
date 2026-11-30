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

    @Test func featureAvailability() {
        let defaults = freshDefaults()
        let baseline = [TierFeature: PlanAccess].standard
        for feature in TierFeature.allCases {
            defaults.set(baseline[feature]!.free.rawValue, forKey: feature.defaultsKey(.free))
        }
        let features = FeatureAvailabilityTunables(defaults: defaults, devMode: devModeOn())

        #expect(!features.isCustomized)
        #expect(TierFeature.allCases.allSatisfy { defaults.object(forKey: $0.defaultsKey(.free)) == nil })
    }

    @Test func topCategories() {
        let defaults = freshDefaults()
        defaults.set(TopCategoriesLimits.standard.count, forKey: TopCategoriesTunable.count.defaultsKey)
        let tunables = TopCategoriesTunables(defaults: defaults, devMode: devModeOn())

        #expect(!tunables.isCustomized)
        #expect(defaults.object(forKey: TopCategoriesTunable.count.defaultsKey) == nil)
    }

    @Test func compression() {
        let defaults = freshDefaults()
        let standard = CompressionTunable.audioKbps.value(in: .standard)
        defaults.set(standard, forKey: CompressionTunable.audioKbps.defaultsKey)
        let tunables = CompressionTunables(defaults: defaults, devMode: devModeOn())

        #expect(!tunables.isCustomized)
        #expect(defaults.object(forKey: CompressionTunable.audioKbps.defaultsKey) == nil)
    }
}
