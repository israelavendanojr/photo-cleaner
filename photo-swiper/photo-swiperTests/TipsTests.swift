import Foundation
import Testing
@testable import photo_swiper

/// First-time feature tips (JUN-168): which tip a moment shows, retiring, spacing, access-dependent wording,
/// covers, and that onboarding never shows one.
@MainActor
struct TipsTests {
    private static func access(_ map: [TierFeature: FeatureAccess] = [:]) -> (TierFeature) -> FeatureAccess {
        { map[$0] ?? .unlocked }
    }

    private func pick(_ moment: TipMoment, _ history: TipHistory = TipHistory(), settings: TipSettings = TipSettings(),
                      access: [TierFeature: FeatureAccess] = [:]) -> TipScheduler.Pick? {
        TipScheduler.tip(for: moment, history: history, settings: settings, access: Self.access(access))
    }

    // MARK: Which tip

    @Test func eachP0CardTypeHasItsTipTheFirstTime() {
        #expect(pick(.card(.similar))?.tip == .similarShots)
        #expect(pick(.card(.duplicates))?.tip == .groupedSet)
        #expect(pick(.card(.batch))?.tip == .groupedSet)
        #expect(pick(.deleted)?.tip == .bin)
    }

    @Test func theFullScreenTipWaitsForTheNthCard() {
        let settings = TipSettings(spacing: 5, fullScreenCard: 3)
        #expect(pick(.card(.photo), TipHistory(swipeCount: 0), settings: settings) == nil)
        #expect(pick(.card(.photo), TipHistory(swipeCount: 1), settings: settings) == nil)
        #expect(pick(.card(.photo), TipHistory(swipeCount: 2), settings: settings)?.tip == .fullScreen, "The third card")
        #expect(pick(.card(.video), TipHistory(swipeCount: 7), settings: settings)?.tip == .fullScreen, "Or any card after")
    }

    // MARK: Retiring

    @Test func aRetiredTipNeverShows() {
        let history = TipHistory(retired: [.similarShots, .bin])
        #expect(pick(.card(.similar), history) == nil)
        #expect(pick(.deleted, history) == nil)
    }

    @Test func usingAFeatureRetiresItsTipEvenUnseen() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.featureUsed(.groupedSet)
        #expect(tips.consider(.card(.duplicates), settings: TipSettings(), access: Self.access()) == nil)
    }

    @Test func aShownTipIsRetiredAndSaved() {
        let defaults = freshDefaults()
        let tips = TipCoordinator(defaults: defaults, isEnabled: true)
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == .bin)
        tips.dismiss()
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == nil)

        let relaunched = TipCoordinator(defaults: defaults, isEnabled: true)
        #expect(relaunched.history.retired.contains(.bin), "Remembered across launches")
    }

    // MARK: Spacing

    @Test func tipsAreSpacedBySwipes() {
        let settings = TipSettings(spacing: 5, fullScreenCard: 1)
        #expect(pick(.card(.photo), TipHistory(swipeCount: 8, lastTipAt: 4), settings: settings) == nil, "4 swipes since")
        #expect(pick(.card(.photo), TipHistory(swipeCount: 9, lastTipAt: 4), settings: settings)?.tip == .fullScreen)
    }

    @Test func p0CardTypesAndTheBinSkipSpacing() {
        let history = TipHistory(swipeCount: 5, lastTipAt: 5)
        #expect(pick(.card(.similar), history)?.tip == .similarShots)
        #expect(pick(.card(.batch), history)?.tip == .groupedSet)
        #expect(pick(.deleted, history)?.tip == .bin)
    }

    @Test func oneTipAtATime() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        #expect(tips.consider(.card(.similar), settings: TipSettings(), access: Self.access()) == .similarShots)
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == nil, "Not over another tip")
    }

    @Test func aSwipeDismissesAndCounts() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.consider(.card(.similar), settings: TipSettings(), access: Self.access())
        tips.swiped()
        #expect(tips.showing == nil)
        #expect(tips.history.swipeCount == 1)
    }

    // MARK: Access

    @Test func anOffFeatureGetsNoTip() {
        #expect(pick(.card(.similar), access: [.similarShots: .off]) == nil)
        #expect(pick(.card(.duplicates), access: [.duplicates: .off]) == nil)
        #expect(pick(.card(.batch), access: [.screenshotBatches: .off]) == nil)
        #expect(pick(.card(.duplicates), access: [.screenshotBatches: .off])?.tip == .groupedSet, "Only the card's own feature counts")
    }

    @Test func aLockedFeatureStillGetsATipThatOnlyDescribesIt() {
        let locked = pick(.card(.similar), access: [.similarShots: .locked])
        #expect(locked?.access == .locked)
        let text = TipCopy.text(for: .similarShots, access: .locked)
        #expect(text == TipCopy.text(for: .similarShots, access: .unlocked))
        #expect(!text.localizedCaseInsensitiveContains("unlock") && !text.localizedCaseInsensitiveContains("upgrade"), "Tips never sell")
    }

    @Test func freeUsesLeftMentionsTheFreeTry() {
        #expect(TipCopy.text(for: .videoEdit, access: .freeUsesLeft(1)).hasSuffix("Try it free, 1 left today."))
    }

    @Test(arguments: FeatureTip.allCases)
    func everyTipIsShort(_ tip: FeatureTip) {
        #expect(TipCopy.text(for: tip).count <= 80, "One or two short lines")
    }

    // MARK: Covers, onboarding and turning off

    @Test func nothingShowsUnderACoverAndACoverHidesTheTip() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.cover(.paywall, isUp: true)
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == nil)
        tips.cover(.paywall, isUp: false)
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == .bin)
        tips.cover(.menu, isUp: true)
        #expect(tips.showing == nil)
    }

    @Test func tipsOffShowNothing() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: false)
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == nil)
    }

    @Test func theFirstDeleteInTheFeedShowsTheBinTip() async {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        #expect(vm.phase == .feed)
        vm.decideCurrent(.left)
        #expect(vm.tip?.tip == .bin)
        vm.tipDismissed()
        #expect(vm.tip == nil)
        vm.decideCurrent(.left)
        #expect(vm.tip == nil, "Once")
    }

    @Test func aSimilarShotsCardArrivingShowsItsTip() {
        let vm = FeedViewModel.mock(startingAt: .similar)
        // The mock keeps its tips in the test host's standard defaults, which other tests swipe through.
        vm.tips.resetAll()
        #expect(vm.phase == .feed)
        #expect(vm.currentCard.map(TipCardKind.init) == .similar)
        vm.tipCardArrived()
        #expect(vm.tip?.tip == .similarShots)
    }

    @Test func openingTheBinRetiresItsTip() async {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        vm.tipFeatureUsed(.bin)
        vm.decideCurrent(.left)
        #expect(vm.tip == nil)
    }

    @Test func onboardingNeverShowsATip() async {
        let library = FakeLibrary()
        library.needsPrompt = true
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        #expect(vm.phase == .onboarding)
        vm.considerTip(.deleted)
        vm.considerTip(.card(.similar))
        #expect(vm.tip == nil)
    }

    @Test func replayResetsEveryTip() {
        let defaults = freshDefaults()
        let tips = TipCoordinator(defaults: defaults, isEnabled: true)
        tips.consider(.deleted, settings: TipSettings(), access: Self.access())
        tips.featureUsed(.similarShots)
        tips.resetAll()
        #expect(tips.history == TipHistory())
        #expect(TipCoordinator(defaults: defaults, isEnabled: true).history == TipHistory())
    }
}
