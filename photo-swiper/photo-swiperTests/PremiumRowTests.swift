import Foundation
import Testing
@testable import photo_swiper

/// The paywall's first row, "Premium features" (JUN-154): built from what's locked on free right now,
/// never from fixed text, so it stays true when Admin Tools changes a feature's access.
@MainActor
struct PremiumRowTests {

    // MARK: Which features are listed

    @Test func theShippedDefaultsLockVideoEditsFlattenFiltersSortAndTopCategories() {
        #expect(FeatureAvailabilityTunables.fixed().lockedOnFree
            == [.videoTrimmer, .videoCompression, .livePhotoFlatten, .feedFilters, .feedSort, .topCategories])
    }

    /// Only locked-on-free and unlocked-when-paid counts: off on free isn't something the unlock adds,
    /// and a feature off when paid isn't something it gives.
    @Test func onlyFeaturesTheUnlockActuallyOpensAreListed() {
        var access = [TierFeature: PlanAccess]()
        for feature in TierFeature.allCases { access[feature] = .everyone }
        access[.sharing] = PlanAccess(free: .locked, paid: .unlocked)
        access[.duplicates] = PlanAccess(free: .off, paid: .unlocked)
        access[.feedSort] = PlanAccess(free: .locked, paid: .off)
        #expect(FeatureAvailabilityTunables.fixed(access).lockedOnFree == [.sharing])
    }

    @Test func nothingLockedMeansNothingListed() {
        var access = [TierFeature: PlanAccess]()
        for feature in TierFeature.allCases { access[feature] = .everyone }
        #expect(FeatureAvailabilityTunables.fixed(access).lockedOnFree.isEmpty)
    }

    /// A Developer-mode override is what the paywall should describe.
    @Test func anOverrideChangesTheList() {
        let defaults = freshDefaults()
        let features = FeatureAvailabilityTunables(defaults: defaults, devMode: DevMode(environment: .debug, defaults: defaults))
        features.set(.sharing, on: .free, .locked)
        features.set(.feedSort, on: .free, .unlocked)
        #expect(features.lockedOnFree == [.videoTrimmer, .videoCompression, .livePhotoFlatten, .feedFilters, .topCategories, .sharing])
    }

    // MARK: The row's words

    @Test func noLockedFeaturesHidesTheRow() {
        #expect(UnlockCopy.premiumFeatures([]) == nil)
    }

    @Test(arguments: [
        ([TierFeature.feedFilters], "Feed filters."),
        ([.feedFilters, .feedSort], "Feed filters and feed sort."),
        ([.feedFilters, .feedSort, .topCategories], "Feed filters, feed sort and Top categories."),
        ([.topCategories, .sharing], "Top categories and sharing."),
        ([.sharing, .videoTrimmer, .livePhotoFlatten, .similarShots], "Sharing, Video Trimmer, Live Photo flatten and similar shots."),
    ])
    func theDetailListsTheFeaturesInASentence(features: [TierFeature], detail: String) throws {
        let row = try #require(UnlockCopy.premiumFeatures(features))
        #expect(row.title == "Premium features")
        #expect(row.systemImage == "sparkles")
        #expect(row.detail == detail)
    }

    /// The row goes first, above the two benefits that are always true.
    @Test func thePremiumRowLeadsTheBenefits() {
        let rows = UnlockCopy.benefits(locked: [.feedSort])
        #expect(rows.map(\.title) == ["Premium features", "Unlimited swipes", "No pile limit"])
        #expect(UnlockCopy.benefits(locked: []).map(\.title) == ["Unlimited swipes", "No pile limit"])
    }
}
