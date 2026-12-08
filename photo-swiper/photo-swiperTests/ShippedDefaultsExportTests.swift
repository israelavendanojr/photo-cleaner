import Foundation
import Testing
@testable import photo_swiper

/// JUN-128: Admin Tools' "Save as defaults" exports every value of the six tunable sets, changed or
/// not, as tuned (never as launch arguments such as `-refillSoon` set them), in the format
/// `ShippedDefaults.json` is read in.
@MainActor
struct ShippedDefaultsExportTests {
    private func devModeOn() -> DevMode { DevMode(environment: .debug, defaults: freshDefaults()) }

    @Test func encodingAndDecodingRoundTrips() throws {
        var defaults = ShippedDefaults.bundled
        defaults.freeTier.allowance.cap = 35
        defaults.features[.duplicates] = PlanAccess(free: .locked, paid: .unlocked)
        defaults.topCategories.freeRows = 2
        defaults.compression.audioBitrate = 96_000
        defaults.trials.livePhotoFlatten = 4
        #expect(try ShippedDefaults.decode(defaults.encoded()) == defaults)
    }

    @Test func theExportIsSortedOneValuePerLine() throws {
        let lines = try #require(String(bytes: ShippedDefaults.bundled.encoded(), encoding: .utf8)).split(separator: "\n")
        let tierKeys = lines.compactMap { line -> String? in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return FreeTierTunable.allCases.map(\.rawValue).first { trimmed.hasPrefix("\"\($0)\"") }
        }
        #expect(tierKeys == FreeTierTunable.allCases.map(\.rawValue).sorted(), "Sorted keys, one per line, so a change diffs as one line")
    }

    @Test func theExportIncludesUnchangedValues() throws {
        let tier = FreeTierTunables(defaults: freshDefaults(), devMode: devModeOn())
        tier.set(.swipeCap, 40)
        let exported = ShippedDefaults.tuned(
            freeTier: tier,
            features: FeatureAvailabilityTunables(defaults: freshDefaults(), devMode: devModeOn()),
            topCategories: TopCategoriesTunables(defaults: freshDefaults(), devMode: devModeOn()),
            compression: CompressionTunables(defaults: freshDefaults(), devMode: devModeOn()),
            tips: TipTunables(defaults: freshDefaults(), devMode: devModeOn()),
            trials: TrialTunables(defaults: freshDefaults(), devMode: devModeOn())
        )
        var expected = ShippedDefaults.bundled
        expected.freeTier.allowance.cap = 40
        #expect(exported == expected)
        let json = try #require(try JSONSerialization.jsonObject(with: exported.encoded()) as? [String: Any])
        #expect((json["freeTier"] as? [String: Int])?.count == FreeTierTunable.allCases.count)
    }

    @Test func theExportUsesTunedValuesNotLaunchArguments() {
        // `-refillSoon YES` makes the baseline refill every minute; the export must not ship that.
        var launch = FreeTierLimits.standard
        launch.allowance = .refillSoon
        let tier = FreeTierTunables(baseline: launch, defaults: freshDefaults(), devMode: devModeOn())
        tier.set(.freeBinMB, 750)
        #expect(tier.limits.allowance.refillInterval == 60)

        #expect(tier.tunedLimits.allowance.refillInterval == FreeTierLimits.standard.allowance.refillInterval)
        #expect(tier.tunedLimits.freeBinBytes == 750_000_000)
    }

    @Test func theExportFollowsEverySet() {
        let defaults = freshDefaults()
        let devMode = devModeOn()
        let features = FeatureAvailabilityTunables(defaults: defaults, devMode: devMode)
        features.set(.sharing, on: .free, .off)
        let topCategories = TopCategoriesTunables(defaults: defaults, devMode: devMode)
        topCategories.set(.count, 5)
        let compression = CompressionTunables(defaults: defaults, devMode: devMode)
        compression.set(.maxKbps, 1_500)
        let tips = TipTunables(defaults: defaults, devMode: devMode)
        tips.set(.spacing, 9)
        let trials = TrialTunables(defaults: defaults, devMode: devMode)
        trials.set(.videoTrimmer, 0)

        let exported = ShippedDefaults.tuned(freeTier: FreeTierTunables(defaults: defaults, devMode: devMode),
                                             features: features, topCategories: topCategories, compression: compression,
                                             tips: tips, trials: trials)
        #expect(exported.tips.spacing == 9)
        #expect(exported.trials.videoTrimmer == 0)
        #expect(exported.features[.sharing]?.free == .off)
        #expect(exported.topCategories.count == 5)
        #expect(CompressionTunable.maxKbps.value(in: exported.compression) == 1_500)
    }

    @Test func theExportIgnoresWhetherDeveloperModeIsOn() {
        let defaults = freshDefaults()
        let devMode = devModeOn()
        let tier = FreeTierTunables(defaults: defaults, devMode: devMode)
        tier.set(.swipeCap, 40)
        devMode.setEnabled(false)
        #expect(tier.limits == .standard)
        #expect(tier.tunedLimits.allowance.cap == 40, "What was tuned is exported either way")
    }
}
