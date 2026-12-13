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
        #expect(tips.showing.map(tips.displayed) == true)
        #expect(tips.dismiss() == .bin)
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

    @Test func theFirstDeleteInTheFeedShowsTheBinTip() async throws {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        #expect(vm.phase == .feed)
        vm.decideCurrent(.left)
        let pick = try #require(vm.tip)
        #expect(pick.tip == .bin)
        vm.tipDisplayed(pick)
        vm.tipDismissed()
        #expect(vm.tip == nil)
        vm.decideCurrent(.left)
        #expect(vm.tip == nil, "Once")
    }

    @Test func aSimilarShotsCardArrivingShowsItsTip() {
        let vm = FeedViewModel.mock(startingAt: .similar, defaults: freshDefaults())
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
        if let pick = tips.showing { tips.displayed(pick) }
        tips.featureUsed(.similarShots)
        tips.resetAll()
        #expect(tips.history == TipHistory())
        #expect(TipCoordinator(defaults: defaults, isEnabled: true).history == TipHistory())
    }

    // MARK: Full screen (P1)

    private static let video = TipMoment.viewer(.video(canTrim: true, canCompress: true))
    private static let livePhoto = TipMoment.viewer(.photo(isLive: true, canFlatten: true))
    private static let photo = TipMoment.viewer(.photo(isLive: false, canFlatten: false))

    @Test func eachViewerHasItsOwnTip() {
        #expect(pick(Self.video)?.tip == .videoEdit)
        #expect(pick(Self.livePhoto)?.tip == .livePhoto)
        #expect(pick(Self.photo)?.tip == .fullScreenSwipe)
        #expect(pick(Self.video, TipHistory(retired: [.videoEdit]))?.tip == .fullScreenSwipe, "Swiping is next")
    }

    @Test func viewerTipsWaitTheirTurn() {
        #expect(pick(Self.video, TipHistory(swipeCount: 3, lastTipAt: 1)) == nil, "P1 tips keep the spacing")
    }

    @Test func aVideoThatCantBeEditedGetsNoEditingTip() {
        #expect(pick(.viewer(.video(canTrim: false, canCompress: false)))?.tip == .fullScreenSwipe,
                "Slow motion, Cinematic: no handles, no Compress, no tip about them")
    }

    @Test func aVideosTipNamesOnlyWhatItOffers() throws {
        let both = try #require(pick(Self.video))
        #expect(TipCopy.text(for: both.tip, access: both.access, features: both.features) == "Drag the handles to trim. Compress to shrink it.")
        #expect(both.target == nil)
        let trimOnly = try #require(pick(.viewer(.video(canTrim: true, canCompress: false))))
        #expect(TipCopy.text(for: trimOnly.tip, features: trimOnly.features) == "Drag the handles to trim.")
        let compressOnly = try #require(pick(.viewer(.video(canTrim: false, canCompress: true))))
        #expect(TipCopy.text(for: compressOnly.tip, features: compressOnly.features) == "Compress to shrink it.")
        #expect(compressOnly.target == .fullScreenCompress, "Points at Compress, at the top")
        let planOff = pick(Self.video, access: [.videoTrimmer: .off, .videoCompression: .off])
        #expect(planOff?.tip == .fullScreenSwipe)
    }

    @Test func editingAccessDecidesTheWording() {
        #expect(pick(Self.video, access: [.videoTrimmer: .locked, .videoCompression: .locked])?.access == .locked)
        #expect(pick(Self.video, access: [.videoTrimmer: .locked, .videoCompression: .unlocked])?.access == .unlocked,
                "Unlocked if either is")
    }

    @Test func aLivePhotosTipFollowsFlatten() throws {
        let full = try #require(pick(Self.livePhoto))
        #expect(TipCopy.text(for: full.tip, features: full.features) == "Hold to play. Flatten to keep just the photo.")
        let locked = try #require(pick(Self.livePhoto, access: [.livePhotoFlatten: .locked]))
        #expect(locked.access == .locked)
        #expect(TipCopy.text(for: locked.tip, access: locked.access, features: locked.features)
            == TipCopy.text(for: full.tip, features: full.features), "Locked only describes")
        let noFlatten = try #require(pick(.viewer(.photo(isLive: true, canFlatten: false))))
        #expect(TipCopy.text(for: noFlatten.tip, features: noFlatten.features) == "Hold to play.")
    }

    @Test func aViewersTipShowsInsideItsCoverOnly() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.cover(.preview, isUp: true)
        #expect(tips.consider(Self.video, settings: TipSettings(), access: Self.access()) == nil, "Not from the feed")
        #expect(tips.consider(Self.video, settings: TipSettings(), access: Self.access(), inside: .preview) == .videoEdit)
        tips.cover(.paywall, isUp: true)
        #expect(tips.showing == nil, "The viewer's own paywall takes it away")
        #expect(tips.consider(Self.video, settings: TipSettings(), access: Self.access(), inside: .preview) == nil)
    }

    @Test func closingTheViewerTakesItsTipAway() throws {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.cover(.preview, isUp: true)
        tips.consider(Self.photo, settings: TipSettings(), access: Self.access(), inside: .preview)
        tips.displayed(try #require(tips.showing))
        tips.cover(.preview, isUp: false)
        #expect(tips.showing == nil, "Even closed without a touch")
    }

    @Test func openingFullScreenRetiresItsTipAndShowsTheViewersOnceReady() async throws {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        let item = try #require(vm.currentCard?.items.first)
        vm.tipFullScreen(item)
        #expect(vm.tips.history.retired.contains(.fullScreen))
        vm.considerTip(.deleted)
        #expect(vm.tip == nil, "Nothing from the feed while the viewer is up")
        vm.tipViewerReady(.photo(isLive: false, canFlatten: false), itemID: item.id)
        #expect(vm.tip?.tip == .fullScreenSwipe)
        vm.tipFullScreen(nil)
        #expect(vm.tip == nil)
        vm.considerTip(.deleted)
        #expect(vm.tip?.tip == .bin)
    }

    // MARK: Filter and sort, Top Categories (P2)

    @Test func theFilterAndSortTipWaitsForSwipe20() {
        let settings = TipSettings(spacing: 5, fullScreenCard: 1)
        let retired: Set<FeatureTip> = [.fullScreen]
        #expect(pick(.card(.photo), TipHistory(retired: retired, swipeCount: 19), settings: settings) == nil)
        #expect(pick(.card(.photo), TipHistory(retired: retired, swipeCount: 20), settings: settings)?.tip == .filterSort)
    }

    @Test func theFilterAndSortTipFollowsTheirAccess() {
        let history = TipHistory(retired: [.fullScreen], swipeCount: 20)
        #expect(pick(.card(.photo), history, access: [.feedFilters: .off, .feedSort: .off]) == nil)
        #expect(pick(.card(.photo), history, access: [.feedFilters: .locked, .feedSort: .locked])?.access == .locked)
        #expect(pick(.card(.photo), history, access: [.feedFilters: .off, .feedSort: .unlocked])?.access == .unlocked)
    }

    @Test func theLibraryShowsTheTopCategoriesTip() {
        #expect(pick(.library)?.tip == .topCategories)
        #expect(pick(.library, access: [.topCategories: .off]) == nil, "Off, the section isn't there")
        #expect(pick(.library, access: [.topCategories: .locked])?.access == .locked)
    }

    @Test func aTipInsideATabStaysAsTheTabComesUpAndGoesWithIt() throws {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        #expect(tips.consider(.library, settings: TipSettings(), access: Self.access(), inside: .otherTab) == .topCategories)
        tips.cover(.otherTab, isUp: true)
        let pick = try #require(tips.showing, "The Library's own tip survives the tab coming up")
        tips.displayed(pick)
        tips.cover(.otherTab, isUp: false)
        #expect(tips.showing == nil, "Back on the feed, it's gone")
        #expect(tips.history.retired.contains(.topCategories))
    }

    @Test func aPickNotYetDrawnGoesWhenACoverGoes() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.consider(.library, settings: TipSettings(), access: Self.access(), inside: .otherTab)
        tips.cover(.otherTab, isUp: false)
        #expect(tips.showing == nil, "A Library tip that never found its rows doesn't hold up the feed")
        #expect(tips.history.retired.isEmpty)
    }

    @Test func theLibraryTipShowsEvenWhenTheTabReportsBeforeItsCover() async throws {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        vm.decideCurrent(.left)
        #expect(vm.tip?.tip == .bin, "A feed tip is up as the user taps Library")
        vm.tipLibraryShown(true)
        vm.tipCover(.otherTab, isUp: true)
        #expect(vm.tip?.tip == .topCategories)
    }

    @Test func leavingTheLibraryForAnotherTabTakesItsTipAway() async throws {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        vm.tipLibraryShown(true)
        vm.tipDisplayed(try #require(vm.tip))
        vm.tipLibraryShown(false)
        vm.tipCover(.otherTab, isUp: true)
        #expect(vm.tip == nil, "Gone, not left drawing on a hidden tab")
    }

    @Test func theLibraryTipWaitsForTheFeedPhase() async {
        let library = FakeLibrary()
        library.needsPrompt = true
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        vm.tipLibraryShown(true)
        #expect(vm.tip == nil)
    }

    @Test func tipsComeBackAfterTheTabsGoWithSettingsUp() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.cover(.settings, isUp: true)
        tips.leftFeed()
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == .bin)
    }

    // MARK: Replay tutorial

    @Test func replayingTheTutorialResetsTipsAndNothingElse() async throws {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        vm.decideCurrent(.left)
        vm.tipDisplayed(try #require(vm.tip))
        vm.tipFeatureUsed(.similarShots)
        let swipesLeft = vm.swipesLeft
        let pile = vm.pendingItems.map(\.id)

        vm.replayTutorial()

        #expect(vm.tips.history == TipHistory())
        #expect(vm.tip == nil)
        #expect(vm.swipesLeft == swipesLeft)
        #expect(vm.pendingItems.map(\.id) == pile, "The pile is untouched")
        #expect(vm.canUndo, "So is the deck's history")
    }

    @Test func aLateReportFromAClosedViewerIsIgnored() async throws {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        let item = try #require(vm.currentCard?.items.first)
        vm.tipFullScreen(item)
        vm.tipFullScreen(nil)
        vm.tipViewerReady(.video(canTrim: true, canCompress: true), itemID: item.id)
        #expect(vm.tip == nil, "Not into the feed")

        vm.tipFullScreen(item)
        vm.tipViewerReady(.video(canTrim: true, canCompress: true), itemID: "another")
        #expect(vm.tip == nil, "Not into another viewer")
    }

    // MARK: Seen only once drawn

    @Test func aTipDroppedBeforeItsDrawnIsntUsedUp() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        let settings = TipSettings()
        // A touch, a swipe and a cover, each before the bubble lands.
        tips.consider(.deleted, settings: settings, access: Self.access())
        #expect(tips.dismiss() == nil, "Nothing was on screen to dismiss")
        tips.consider(.deleted, settings: settings, access: Self.access())
        tips.swiped()
        tips.consider(.deleted, settings: settings, access: Self.access())
        tips.cover(.wall, isUp: true)
        tips.cover(.wall, isUp: false)
        #expect(tips.history.retired.isEmpty)
        #expect(tips.consider(.deleted, settings: settings, access: Self.access()) == .bin, "Still to come")
    }

    @Test func shownIsLoggedOnlyWhenDrawn() async throws {
        let events = RecordingTipEvents()
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults(), events: events)
        await vm.start()
        vm.decideCurrent(.left)
        #expect(events.events.isEmpty, "Picked, not yet drawn")
        vm.tipDisplayed(try #require(vm.tip))
        #expect(events.events == [.tip(.shown, .bin)])
        vm.tipDismissed()
        #expect(events.events == [.tip(.shown, .bin), .tip(.dismissed, .bin)])
    }

    @Test func leavingTheFeedClearsItsOwnCovers() async {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.cover(.review, isUp: true)
        tips.cover(.preview, isUp: true)
        tips.leftFeed()
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == .bin,
                "A review torn down with the feed doesn't keep tips off")
    }

    @Test func leavingTheFeedKeepsRootCovers() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.cover(.otherTab, isUp: true)
        tips.leftFeed()
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == nil)
    }

    @Test func togglingAMarkRetiresTheSimilarShotsTip() throws {
        let vm = FeedViewModel.mock(startingAt: .similar, defaults: freshDefaults())
        guard case .similar(let group) = try #require(vm.currentCard) else {
            Issue.record("Expected a similar-shots card")
            return
        }
        vm.toggleMark(try #require(group.items.last).id, in: group)
        vm.tipCardArrived()
        #expect(vm.tip == nil)
        #expect(vm.tips.history.retired.contains(.similarShots))
    }

    // MARK: Raised from Admin Tools (JUN-191)

    @Test func aRaisedTipSkipsSpacingTheSwipeWaitsAndRetirement() {
        let tooSoon = TipHistory(retired: [.fullScreen, .filterSort], swipeCount: 1, lastTipAt: 1)
        #expect(pick(.card(.photo), tooSoon) == nil, "Unraised, nothing shows")
        let raised = { (tip: FeatureTip) in
            TipScheduler.tip(for: .card(.photo), history: tooSoon, settings: TipSettings(), raised: tip, access: Self.access())?.tip
        }
        #expect(raised(.fullScreen) == .fullScreen, "Before its card, retired, and inside the spacing")
        #expect(raised(.filterSort) == .filterSort, "Before swipe 20")
    }

    @Test func aRaisedTipWinsOverAHigherPriorityOne() {
        let history = TipHistory(swipeCount: 30)
        #expect(pick(.card(.photo), history)?.tip == .fullScreen)
        let raised = TipScheduler.tip(for: .card(.photo), history: history, settings: TipSettings(), raised: .filterSort,
                                      access: Self.access())
        #expect(raised?.tip == .filterSort)
    }

    @Test func aRaisedTipWaitsForItsOwnMoment() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.raise(.topCategories)
        #expect(tips.consider(.card(.photo), settings: TipSettings(), access: Self.access()) == nil)
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == .bin, "Other moments carry on")
        tips.dismiss()
        #expect(tips.raised == .topCategories, "Still waiting")
        #expect(tips.consider(.library, settings: TipSettings(), access: Self.access()) == .topCategories)
    }

    @Test func aRaisedTipNeverShowsForAnOffFeature() {
        let off = Self.access([.topCategories: .off])
        #expect(!TipScheduler.isAvailable(.topCategories, access: off))
        #expect(TipScheduler.isAvailable(.fullScreen, access: off), "A tip about no feature always can")
        #expect(TipScheduler.isAvailable(.groupedSet, access: Self.access([.duplicates: .off])), "Batches still on")
        #expect(TipScheduler.tip(for: .library, history: TipHistory(), settings: TipSettings(), raised: .topCategories,
                                 access: off) == nil)
    }

    @Test func showingARaisedTipRetiresItAndClearsTheQueue() throws {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.raise(.bin)
        #expect(tips.consider(.deleted, settings: TipSettings(), access: Self.access()) == .bin)
        #expect(tips.raised == .bin, "Only picked: a touch before it's drawn mustn't lose it")
        #expect(tips.displayed(try #require(tips.showing)))
        #expect(tips.raised == nil)
        #expect(tips.history.retired.contains(.bin))
        #expect(tips.history.lastTipAt == tips.history.swipeCount, "The spacing restarts")
    }

    @Test func aSecondRaiseReplacesTheFirst() {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.raise(.bin)
        tips.raise(.similarShots)
        #expect(tips.raised == .similarShots)
        tips.cancelRaise()
        #expect(tips.raised == nil)
    }

    @Test func adminToolsRaiseAndCancelThroughTheController() {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        #expect(vm.admin.raiseTip(.fullScreen))
        #expect(vm.tips.raised == .fullScreen)
        vm.admin.cancelRaisedTip()
        #expect(vm.tips.raised == nil)
    }

    // MARK: More tips (JUN-195)

    @Test func aFilteredDeckPointsAtTheSortPill() {
        #expect(pick(.card(.photo, isFiltered: true))?.tip == .sortOnFilter)
        #expect(pick(.card(.similar, isFiltered: true), TipHistory(retired: [.similarShots]))?.tip == .sortOnFilter,
                "Any card of a filtered deck")
        #expect(pick(.card(.photo)) == nil, "Not without a filter")
        #expect(pick(.card(.photo, isFiltered: true), access: [.feedSort: .off]) == nil, "No sort pill")
        #expect(pick(.card(.photo, isFiltered: true), access: [.feedFilters: .off]) == nil)
        #expect(pick(.card(.photo, isFiltered: true), access: [.feedSort: .locked])?.access == .locked)
        #expect(pick(.card(.photo, isFiltered: true), access: [.feedFilters: .locked])?.access == .unlocked)
        #expect(FeatureTip.sortOnFilter.target == .sortPill)
    }

    @Test func pickingASortOnAFilteredDeckRetiresItsTip() async {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        vm.tipSortPicked()
        #expect(!vm.tips.history.used.contains(.sortOnFilter), "Sorting an unfiltered deck isn't this tip's feature")
        vm.focusFeed(on: .allVideos)
        vm.tipSortPicked()
        #expect(vm.tips.history.used.contains(.sortOnFilter))
    }

    @Test func closingTheFilterMenuAsksTheNewTopCardForItsTip() async {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        vm.admin.raiseTip(.sortOnFilter)
        vm.tipCover(.menu, isUp: true)
        vm.focusFeed(on: .allVideos)
        vm.tipCardArrived()
        #expect(vm.tip == nil, "Not while the menu is up")
        vm.tipCover(.menu, isUp: false)
        #expect(vm.tip?.tip == .sortOnFilter)
    }

    @Test func pickingALockedSortDoesntRetireIt() async {
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), entitlements: TestEntitlements(isUnlocked: false),
                               defaults: freshDefaults())
        await vm.start()
        vm.focusFeed(on: .allVideos)
        guard vm.featureAccess(.feedSort) == .locked else { return }
        vm.tipSortPicked()
        #expect(!vm.tips.history.used.contains(.sortOnFilter), "The paywall opens instead; nothing was sorted")
    }

    @Test func aVideoViewerOffersHoldFor2xAfterItsOtherTips() {
        let video = TipMoment.viewer(.video(canTrim: true, canCompress: true))
        #expect(pick(video, TipHistory(retired: [.fullScreenSwipe]))?.tip == .videoEdit, "One at a time, by order")
        #expect(pick(video, TipHistory(retired: [.fullScreenSwipe, .videoEdit]))?.tip == .videoBoost)
        let offEverything = [TierFeature.videoTrimmer: FeatureAccess.off, .videoCompression: .off]
        #expect(pick(video, TipHistory(retired: [.fullScreenSwipe]), access: offEverything)?.tip == .videoBoost, "Free")
        #expect(pick(.viewer(.photo(isLive: true, canFlatten: true)), TipHistory(retired: [.fullScreenSwipe, .livePhoto])) == nil,
                "Videos only")
        #expect(FeatureTip.videoBoost.target == .fullScreenMedia)
    }

    @Test func theShareTipWaitsFor30SwipesOnACardWithShare() {
        let settings = TipSettings(fullScreenCard: 99)
        // The filter and sort tip is due from swipe 20 and would go first.
        let at29 = TipHistory(retired: [.filterSort], swipeCount: 29)
        let at30 = TipHistory(retired: [.filterSort], swipeCount: 30)
        #expect(pick(.card(.photo, canShare: true), at29, settings: settings) == nil)
        #expect(pick(.card(.video, canShare: true), at30, settings: settings)?.tip == .share)
        #expect(pick(.card(.photo), at30, settings: settings) == nil, "No Share button")
        #expect(pick(.card(.photo, canShare: true), at30, settings: settings, access: [.sharing: .off]) == nil)
        #expect(pick(.card(.photo, canShare: true), at30, settings: settings, access: [.sharing: .locked])?.access == .locked)
        #expect(TipCopy.text(for: .share, access: .locked) == TipCopy.text(for: .share), "Describes, never sells")
        #expect(FeatureTip.share.target == .shareButton)
    }

    // MARK: Coming back once (JUN-195)

    private static let reminders = TipSettings(spacing: 1, fullScreenCard: 1, pauseMilliseconds: 0, reminderGap: 150,
                                               reminderSpacing: 200)

    @Test func anUnusedTipComesBackOnceAfterTheGap() {
        var history = TipHistory(retired: [.fullScreen, .filterSort], swipeCount: 149, lastTipAt: 0, shownAt: [.fullScreen: 0])
        #expect(pick(.card(.photo), history, settings: Self.reminders) == nil, "Too soon")
        history.swipeCount = 150
        #expect(pick(.card(.photo), history, settings: Self.reminders)?.tip == .fullScreen)
        history.reminded = [.fullScreen]
        history.swipeCount = 5000
        #expect(pick(.card(.photo), history, settings: Self.reminders) == nil, "Only once")
    }

    @Test func aUsedTipNeverComesBack() {
        let history = TipHistory(retired: [.fullScreen, .filterSort], used: [.fullScreen], swipeCount: 5000, lastTipAt: 0,
                                 shownAt: [.fullScreen: 0])
        #expect(pick(.card(.photo), history, settings: Self.reminders) == nil)
    }

    @Test func aTipShownBeforeShownAtWasKeptNeverComesBack() {
        let history = TipHistory(retired: [.fullScreen, .filterSort], swipeCount: 5000, lastTipAt: 0)
        #expect(pick(.card(.photo), history, settings: Self.reminders) == nil)
    }

    @Test func comebacksAreSpacedApart() {
        var history = TipHistory(retired: [.fullScreen, .bin, .filterSort], swipeCount: 300, lastTipAt: 0,
                                 shownAt: [.fullScreen: 0, .bin: 0], reminded: [.bin], lastReminderAt: 150)
        #expect(pick(.card(.photo), history, settings: Self.reminders) == nil, "150 swipes since the bin came back")
        history.swipeCount = 350
        #expect(pick(.card(.photo), history, settings: Self.reminders)?.tip == .fullScreen)
    }

    @Test func showingAComebackRecordsIt() throws {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        #expect(tips.consider(.deleted, settings: Self.reminders, access: Self.access()) == .bin)
        #expect(tips.displayed(try #require(tips.showing)))
        #expect(tips.history.shownAt[.bin] == 0)
        for _ in 0..<150 { tips.swiped() }
        #expect(tips.consider(.deleted, settings: Self.reminders, access: Self.access()) == .bin, "Back once")
        #expect(tips.displayed(try #require(tips.showing)))
        #expect(tips.history.reminded == [.bin])
        #expect(tips.history.lastReminderAt == 150)
        for _ in 0..<500 { tips.swiped() }
        #expect(tips.consider(.deleted, settings: Self.reminders, access: Self.access()) == nil, "Never again")
    }

    @Test func aRaisedTipIsntCountedAsAComeback() throws {
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true)
        tips.consider(.deleted, settings: Self.reminders, access: Self.access())
        tips.displayed(try #require(tips.showing))
        tips.raise(.bin)
        tips.dismiss()
        tips.consider(.deleted, settings: Self.reminders, access: Self.access())
        tips.displayed(try #require(tips.showing))
        #expect(tips.history.reminded.isEmpty)
    }

    // MARK: Waiting for a pause (JUN-195)

    private func settle() async {
        for _ in 0..<10 { await Task.yield() }
    }

    @Test func aFeedTipWaitsForAPauseInSwiping() async {
        let pause = ManualPause()
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true) { _ in await pause.sleep() }
        let settings = TipSettings(fullScreenCard: 1)
        #expect(tips.consider(.card(.photo), settings: settings, access: Self.access()) == .fullScreen)
        #expect(tips.showing == nil, "Held for the pause")
        #expect(tips.consider(.deleted, settings: settings, access: Self.access()) == nil, "One at a time, held or not")
        await settle()
        pause.end()
        await settle()
        #expect(tips.showing?.tip == .fullScreen)
    }

    @Test func aSwipeDuringThePauseDropsTheTipUnretired() async {
        let pause = ManualPause()
        let tips = TipCoordinator(defaults: freshDefaults(), isEnabled: true) { _ in await pause.sleep() }
        let settings = TipSettings(fullScreenCard: 1)
        tips.consider(.card(.photo), settings: settings, access: Self.access())
        await settle()
        tips.swiped()
        pause.end()
        await settle()
        #expect(tips.showing == nil)
        #expect(tips.history.retired.isEmpty)
        #expect(tips.consider(.card(.photo), settings: settings, access: Self.access()) == .fullScreen, "The next moment asks again")
    }

    @Test func exemptTipsShowAtOnce() {
        let settings = TipSettings(fullScreenCard: 1)
        let pausing = { TipCoordinator(defaults: freshDefaults(), isEnabled: true) { _ in try? await Task.sleep(for: .seconds(3600)) } }
        let similar = pausing()
        similar.consider(.card(.similar), settings: settings, access: Self.access())
        #expect(similar.showing?.tip == .similarShots, "Skips spacing")
        let library = pausing()
        library.consider(.library, settings: settings, access: Self.access(), inside: .otherTab)
        #expect(library.showing?.tip == .topCategories, "Inside a cover")
        let viewer = pausing()
        viewer.consider(.viewer(.video(canTrim: true, canCompress: true)), settings: settings, access: Self.access(), inside: .preview)
        #expect(viewer.showing != nil, "Inside the viewer")
        let raised = pausing()
        raised.raise(.fullScreen)
        raised.consider(.card(.photo), settings: settings, access: Self.access())
        #expect(raised.showing?.tip == .fullScreen, "Raised from Admin Tools")
    }

    // MARK: Saved history

    @Test func historyFromAnotherBuildStillReads() throws {
        let json = #"{"retired":["bin","someTipFromTheFuture"],"swipeCount":7}"#
        let history = try JSONDecoder().decode(TipHistory.self, from: Data(json.utf8))
        #expect(history.retired == [.bin], "An unknown tip is skipped, not a reason to forget the rest")
        #expect(history.used.isEmpty)
        #expect(history.swipeCount == 7)
        #expect(history.lastTipAt == nil)
        #expect(history.shownAt.isEmpty && history.reminded.isEmpty && history.lastReminderAt == nil,
                "History saved before comebacks reads with none")
    }

    @Test func comebackHistoryRoundTrips() throws {
        let history = TipHistory(retired: [.bin, .share], used: [.share], swipeCount: 400, lastTipAt: 380,
                                 shownAt: [.bin: 10, .share: 380], reminded: [.bin], lastReminderAt: 200)
        let decoded = try JSONDecoder().decode(TipHistory.self, from: JSONEncoder().encode(history))
        #expect(decoded == history)
        let json = #"{"shownAt":{"bin":3,"someTipFromTheFuture":9},"reminded":["someTipFromTheFuture"]}"#
        let lenient = try JSONDecoder().decode(TipHistory.self, from: Data(json.utf8))
        #expect(lenient.shownAt == [.bin: 3])
        #expect(lenient.reminded.isEmpty)
    }

    // MARK: Tunables

    private func devMode(on: Bool = true) -> DevMode {
        let devMode = DevMode(environment: .debug, defaults: freshDefaults())
        devMode.setEnabled(on)
        return devMode
    }

    @Test func tunablesClampSaveAndReset() {
        let defaults = freshDefaults()
        let tunables = TipTunables(baseline: TipSettings(spacing: 5, fullScreenCard: 3), defaults: defaults, devMode: devMode())
        tunables.set(.spacing, 99)
        #expect(tunables.settings.spacing == TipTunable.spacing.range.upperBound)
        tunables.set(.fullScreenCard, 6)
        #expect(TipTunables(baseline: tunables.baseline, defaults: defaults, devMode: devMode()).settings.fullScreenCard == 6)
        tunables.set(.fullScreenCard, 3)
        #expect(defaults.object(forKey: TipTunable.fullScreenCard.defaultsKey) == nil, "The default clears the override")
        tunables.resetToDefaults()
        #expect(!tunables.isCustomized)
        #expect(tunables.settings == tunables.baseline)
    }

    @Test func tunablesAreIgnoredWithDeveloperModeOff() {
        let defaults = freshDefaults()
        let tunables = TipTunables(baseline: TipSettings(spacing: 5, fullScreenCard: 3), defaults: defaults, devMode: devMode(on: false))
        tunables.set(.spacing, 12)
        #expect(tunables.settings.spacing == 5)
        #expect(tunables.tunedSettings.spacing == 12, "Still exported")
    }
}

/// Records tip events only; the swipes around them send their own (`AnalyticsTests`). Unchecked: only touched
/// from the main-actor test that owns it.
private final class RecordingTipEvents: ProductEventLogging, @unchecked Sendable {
    private(set) var events: [ProductEvent] = []
    func log(_ event: ProductEvent) {
        if case .tip = event { events.append(event) }
    }
}

/// The pause before a tip, ended by the test instead of a clock.
@MainActor
private final class ManualPause {
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func sleep() async {
        await withCheckedContinuation { waiting.append($0) }
    }

    func end() {
        waiting.forEach { $0.resume() }
        waiting = []
    }
}
