import Foundation
import Testing
@testable import photo_swiper

/// Records the options each session is built with, and can hold a build until `release()`.
private final class GatedBuilder: FeedBuilding, @unchecked Sendable {
    var isGated = false
    private(set) var requests: [FeedOptions] = []
    private var waiting: CheckedContinuation<Void, Never>?
    var isWaiting: Bool { waiting != nil }

    func makeSession(number: Int, options: FeedOptions) async -> Session {
        requests.append(options)
        if isGated { await withCheckedContinuation { waiting = $0 } }
        return MockFeedBuilder().makeSessionNow(number: number, options: options)
    }

    func release() {
        isGated = false
        waiting?.resume()
        waiting = nil
    }
}

/// Onboarding shows only before the user has been asked for photo access, and the system
/// prompt waits for the Allow tap.
@MainActor
struct OnboardingGatingTests {
    private let library = FakeLibrary()
    private let defaults: UserDefaults

    init() {
        let suite = "OnboardingGatingTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    private func launched(
        entitlements: TestEntitlements? = nil,
        center: FakeNotificationCenter? = nil
    ) async -> FeedViewModel {
        let entitlements = entitlements ?? TestEntitlements()
        let notifier = center.map { RefillNotifier(center: $0, defaults: defaults) }
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: entitlements,
                               defaults: defaults, notifier: notifier)
        await vm.start()
        return vm
    }

    /// Advances past every step after photo access, the way tapping on through them would.
    private func finishOnboarding(_ vm: FeedViewModel) async {
        for _ in 0..<6 where vm.phase == .onboarding { await vm.advanceOnboarding() }
    }

    /// On from photo access to "Your library", through Favorites where they're asked about (JUN-188).
    private func toLibrary(_ vm: FeedViewModel) async {
        await vm.advanceOnboarding()
        if vm.offersFavoritesStep {
            #expect(vm.onboardingStep == .favorites)
            await vm.advanceOnboarding()
        }
        #expect(vm.onboardingStep == .library)
    }

    /// On from "Your library" through practice (JUN-164), to the offer where it's made, or the feed.
    private func throughPractice(_ vm: FeedViewModel) async {
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .practice)
        await vm.advanceOnboarding()
    }

    /// On from "Your library" to the offer.
    private func toOffer(_ vm: FeedViewModel) async {
        await throughPractice(vm)
        #expect(vm.onboardingStep == .upsell)
    }

    @Test func aFreshInstallStopsAtOnboardingWithoutPrompting() async {
        library.needsPrompt = true
        let vm = await launched()
        #expect(vm.phase == .onboarding)
        #expect(library.requestCount == 0)
        #expect(defaults.bool(forKey: DefaultsKey.hasOnboarded) == false)
    }

    @Test func alreadyAuthorizedSkipsStraightToTheFeed() async {
        library.needsPrompt = false
        let vm = await launched()
        #expect(vm.phase == .feed)
        #expect(defaults.bool(forKey: DefaultsKey.hasOnboarded) == false)
    }

    @Test func aDebugResetShowsOnboardingAgainOnceAfterAccessWasGranted() async {
        library.needsPrompt = false
        defaults.set(true, forKey: DefaultsKey.hasOnboarded)
        let first = await launched()
        #expect(first.phase == .feed)

        first.admin.debugResetOnboarding()
        let relaunched = await launched()
        #expect(relaunched.phase == .onboarding)
        await relaunched.start()
        await finishOnboarding(relaunched)
        #expect(relaunched.phase == .feed)

        let again = await launched()
        #expect(again.phase == .feed)
    }

    @Test func onboardedButUnansweredAsksDirectly() async {
        library.needsPrompt = true
        defaults.set(true, forKey: DefaultsKey.hasOnboarded)
        let vm = await launched()
        #expect(vm.phase == .feed)
        #expect(library.requestCount == 1)
    }

    @Test func deniedAfterAllowShowsNoAccess() async {
        library.needsPrompt = true
        library.access = .denied
        let vm = await launched()
        await vm.start()
        #expect(vm.phase == .noAccess)
        #expect(library.requestCount == 1)
        #expect(defaults.bool(forKey: DefaultsKey.hasOnboarded))
    }

    @Test func limitedAfterAllowOpensTheFeed() async {
        library.needsPrompt = true
        library.access = .limited
        let vm = await launched()
        await vm.start()
        #expect(vm.phase == .onboarding, "The steps after access still show")
        await finishOnboarding(vm)
        #expect(vm.phase == .feed)
        #expect(vm.access == .limited)
        #expect(vm.session != nil)
        #expect(defaults.bool(forKey: DefaultsKey.hasOnboarded))
    }

    @Test func allowKeepsOnboardingUpWhileTheFirstSessionBuilds() async {
        library.needsPrompt = true
        let builder = GatedBuilder()
        builder.isGated = true
        let vm = FeedViewModel(library: library, builder: builder, entitlements: TestEntitlements(), defaults: defaults)
        await vm.start()
        let allow = Task { await vm.start() }
        while !builder.isWaiting { await Task.yield() }
        #expect(vm.phase == .onboarding)
        #expect(vm.isPreparingFirstSession)

        builder.release()
        await allow.value
        #expect(vm.phase == .onboarding, "Held until onboarding's last step")
        #expect(vm.session != nil)
        #expect(!vm.isPreparingFirstSession)

        await toLibrary(vm)

        await throughPractice(vm)
        #expect(vm.phase == .feed)
    }

    @Test func theFirstPageSkipsPlaceNamesAndLaterOnesDont() async {
        library.needsPrompt = true
        let builder = GatedBuilder()
        let vm = FeedViewModel(library: library, builder: builder, entitlements: TestEntitlements(), defaults: defaults)
        await vm.start()
        await vm.start()
        await finishOnboarding(vm)
        while vm.cards.count - vm.index > FeedViewModel.pageAhead { vm.decideCurrent(.right) }
        await vm.waitForPage()
        #expect(builder.requests.map(\.placeBudget) == [.zero, FeedOptions().placeBudget])
    }

    @Test func retryingFromNoAccessShowsLoadingNotOnboarding() async {
        library.needsPrompt = true
        library.access = .denied
        let builder = GatedBuilder()
        let vm = FeedViewModel(library: library, builder: builder, entitlements: TestEntitlements(), defaults: defaults)
        await vm.start()
        await vm.start()
        #expect(vm.phase == .noAccess)

        library.access = .full
        builder.isGated = true
        let retry = Task { await vm.start() }
        while !builder.isWaiting { await Task.yield() }
        #expect(vm.phase == .loading)
        #expect(!vm.isPreparingFirstSession)
        builder.release()
        await retry.value
        #expect(vm.phase == .feed)
        #expect(builder.requests.map(\.placeBudget) == [FeedOptions().placeBudget])
    }

    // MARK: Steps after photo access

    @Test func grantedGoesThroughTheOfferAndRemindersToTheFeed() async {
        library.needsPrompt = true
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false), center: FakeNotificationCenter())
        #expect(vm.offersReminderStep && vm.offersUpsellStep)
        await vm.start()
        #expect(vm.phase == .onboarding)
        #expect(vm.isOnboardingAccessGranted)
        #expect(vm.session != nil, "The first deck is built underneath")
        #expect(!vm.canUndo)

        await toLibrary(vm)
        await toOffer(vm)
        #expect(vm.phase == .onboarding)

        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .notifications, "Reminders come last, for a user carrying on free")
        await vm.advanceOnboarding()
        #expect(vm.phase == .feed)
        #expect(defaults.bool(forKey: DefaultsKey.hasOnboarded))
    }

    @Test func limitedAccessGetsTheSameSteps() async {
        library.needsPrompt = true
        library.access = .limited
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false), center: FakeNotificationCenter())
        await vm.start()
        await toLibrary(vm)
        await toOffer(vm)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .notifications)
        await vm.advanceOnboarding()
        #expect(vm.phase == .feed)
        #expect(vm.access == .limited)
    }

    // MARK: Favorites

    @Test func noFavoritesSkipsTheFavoritesStep() async {
        library.needsPrompt = true
        let vm = await launched()
        await vm.start()
        #expect(!vm.offersFavoritesStep)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .library)
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .intro, "Back from Your library is the primer")
    }

    @Test func favoritesComeStraightAfterAccessAndGoBackToThePrimer() async {
        library.needsPrompt = true
        library.favoritesCount = 214
        let vm = await launched()
        await vm.start()
        #expect(vm.offersFavoritesStep)
        #expect(vm.onboardingFavoriteCount == 214)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .favorites)
        #expect(vm.canGoBackInOnboarding)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .library)

        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .favorites)
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .intro, "Back from Favorites is the primer, shown granted")
        #expect(!vm.canGoBackInOnboarding)
    }

    // MARK: The offer and reminders

    @Test func remindersAlreadyDecidedEndOnTheOffer() async {
        library.needsPrompt = true
        let center = FakeNotificationCenter()
        center.undetermined = false
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false), center: center)
        #expect(!vm.offersReminderStep && vm.offersUpsellStep)
        await vm.start()
        await toLibrary(vm)
        await toOffer(vm)
        await vm.advanceOnboarding()
        #expect(vm.phase == .feed)
        #expect(center.authorizationRequests == 0)
    }

    /// Whether reminders apply is settled at launch and checked again on leaving practice, so a change in
    /// between still shows them (JUN-188).
    @Test func remindersAreCheckedAgainOnLeavingPractice() async {
        library.needsPrompt = true
        let center = FakeNotificationCenter()
        center.undetermined = false
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false), center: center)
        #expect(!vm.offersReminderStep)
        await vm.start()
        await toLibrary(vm)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .practice)

        center.undetermined = true
        await vm.advanceOnboarding()
        #expect(vm.offersReminderStep)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .notifications)
    }

    @Test func noNotifierEndsOnTheOffer() async {
        library.needsPrompt = true
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false))
        await vm.start()
        await toLibrary(vm)
        await toOffer(vm)
        #expect(!vm.offersReminderStep)
        await vm.advanceOnboarding()
        #expect(vm.phase == .feed)
    }

    /// An unlocked user has no refill to be reminded of, so there's no offer and no reminders.
    @Test func alreadyUnlockedSkipsTheOfferAndReminders() async {
        library.needsPrompt = true
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: true), center: FakeNotificationCenter())
        #expect(!vm.offersReminderStep && !vm.offersUpsellStep)
        await vm.start()
        await toLibrary(vm)
        await throughPractice(vm)
        #expect(vm.phase == .feed)
    }

    @Test func nothingLeftToOfferFinishesStraightAfterPractice() async {
        library.needsPrompt = true
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: true))
        await vm.start()
        await toLibrary(vm)
        await throughPractice(vm)
        #expect(vm.phase == .feed)
    }

    @Test func aRestoreDuringPracticeSkipsTheOfferAndReminders() async {
        library.needsPrompt = true
        let entitlements = TestEntitlements(isUnlocked: false)
        let vm = await launched(entitlements: entitlements, center: FakeNotificationCenter())
        await vm.start()
        await toLibrary(vm)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .practice)

        entitlements.isUnlocked = true
        await vm.advanceOnboarding()
        #expect(vm.phase == .feed)
    }

    @Test func buyingFromTheOfferOpensTheFeedWithoutReminders() async {
        library.needsPrompt = true
        let center = FakeNotificationCenter()
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false), center: center)
        await vm.start()
        await toLibrary(vm)
        await toOffer(vm)
        #expect(vm.offersReminderStep)

        #expect(await vm.purchaseUnlock())
        // The offer moves on by itself once unlocked.
        await vm.advanceOnboarding()
        #expect(vm.phase == .feed)
        #expect(vm.isUnlocked)
        #expect(center.authorizationRequests == 0)
    }

    @Test func turningOnRemindersDuringOnboardingShowsOnTheWall() async {
        library.needsPrompt = true
        let center = FakeNotificationCenter()
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false), center: center)
        await vm.start()
        await toLibrary(vm)
        await toOffer(vm)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .notifications)

        await vm.remindWhenSwipesAreBack()
        await vm.advanceOnboarding()

        #expect(vm.phase == .feed)
        #expect(center.authorizationRequests == 1)
        #expect(vm.isRemindersOptedIn, "The wall says reminders are on instead of offering them")
        #expect(!vm.areRemindersDenied)
    }

    @Test func refusingRemindersDuringOnboardingStillMovesOn() async {
        library.needsPrompt = true
        let center = FakeNotificationCenter()
        center.grants = false
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false), center: center)
        await vm.start()
        await toLibrary(vm)
        await toOffer(vm)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .notifications)

        await vm.remindWhenSwipesAreBack()
        await vm.advanceOnboarding()

        #expect(vm.phase == .feed)
        #expect(vm.areRemindersDenied)
    }

    @Test func finishingBeforeTheDeckIsReadyWaitsForIt() async {
        library.needsPrompt = true
        let builder = GatedBuilder()
        builder.isGated = true
        let vm = FeedViewModel(library: library, builder: builder, entitlements: TestEntitlements(), defaults: defaults)
        await vm.start()
        let allow = Task { await vm.start() }
        while !builder.isWaiting { await Task.yield() }

        await toLibrary(vm)
        await throughPractice(vm)
        #expect(vm.phase == .onboarding)
        #expect(vm.isLeavingOnboarding)

        builder.release()
        await allow.value
        #expect(vm.phase == .feed)
        #expect(!vm.isLeavingOnboarding)
    }

    @Test func anOnboardingKilledAfterAccessReopensOnTheFeed() async {
        library.needsPrompt = true
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false), center: FakeNotificationCenter())
        await vm.start()
        await toLibrary(vm)
        await toOffer(vm)

        library.needsPrompt = false
        let relaunched = await launched(entitlements: TestEntitlements(isUnlocked: false), center: FakeNotificationCenter())
        #expect(relaunched.phase == .feed)
    }

    @Test func aDebugReplayShowsEveryStepEvenWhenDecided() async {
        library.needsPrompt = false
        defaults.set(true, forKey: DefaultsKey.hasOnboarded)
        let center = FakeNotificationCenter()
        center.undetermined = false
        let first = await launched(center: center)
        #expect(first.phase == .feed)

        first.admin.debugResetOnboarding()
        let replay = await launched(entitlements: TestEntitlements(isUnlocked: true), center: center)
        #expect(replay.phase == .onboarding)
        #expect(replay.offersReminderStep && replay.offersUpsellStep)
        await replay.start()
        #expect(replay.offersFavoritesStep, "Even with no Favorites")
        await toLibrary(replay)
        await toOffer(replay)
        await replay.advanceOnboarding()
        #expect(replay.onboardingStep == .notifications, "Even unlocked")
        await replay.advanceOnboarding()
        #expect(replay.phase == .feed)

        let again = await launched(center: center)
        #expect(again.phase == .feed)
    }

    // MARK: Going back

    @Test func goingBackRetracesTheStepsAndForwardReachesThemAgain() async {
        library.needsPrompt = true
        library.favoritesCount = 3
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false), center: FakeNotificationCenter())
        await vm.start()
        #expect(!vm.canGoBackInOnboarding, "The questions, the primer and Welcome go back in the view")
        await toLibrary(vm)
        await toOffer(vm)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .notifications)

        var back: [OnboardingStep] = []
        for _ in 0..<5 {
            vm.goBackInOnboarding()
            back.append(vm.onboardingStep)
        }
        #expect(back == [.upsell, .practice, .library, .favorites, .intro])
        #expect(vm.phase == .onboarding, "The feed stays held while the user looks back")

        await toLibrary(vm)
        await toOffer(vm)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .notifications)
        await vm.advanceOnboarding()
        #expect(vm.phase == .feed)
        #expect(defaults.bool(forKey: DefaultsKey.hasOnboarded))
    }

    @Test func withoutFavoritesOrRemindersTheOfferGoesBackToThePrimer() async {
        library.needsPrompt = true
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false))
        await vm.start()
        await toLibrary(vm)
        await toOffer(vm)

        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .practice)
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .library)
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .intro)
    }

    @Test func answeredRemindersStillShowWhenComingBackThrough() async {
        library.needsPrompt = true
        let center = FakeNotificationCenter()
        let vm = await launched(entitlements: TestEntitlements(isUnlocked: false), center: center)
        await vm.start()
        await toLibrary(vm)
        await toOffer(vm)
        await vm.advanceOnboarding()
        await vm.remindWhenSwipesAreBack()
        #expect(vm.onboardingStep == .notifications)
        #expect(!center.undetermined, "iOS has answered, so the step wouldn't be offered fresh")

        for _ in 0..<4 {
            vm.goBackInOnboarding()
        }
        #expect(vm.onboardingStep == .intro)
        await toLibrary(vm)
        await toOffer(vm)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .notifications, "The page dots don't change on the way back through")
        #expect(vm.isRemindersOptedIn)
        #expect(center.authorizationRequests == 1)
    }

    @Test func noGoingBackOnceFinished() async {
        library.needsPrompt = true
        let builder = GatedBuilder()
        builder.isGated = true
        let vm = FeedViewModel(library: library, builder: builder, entitlements: TestEntitlements(isUnlocked: false),
                               defaults: defaults)
        await vm.start()
        let allow = Task { await vm.start() }
        while !builder.isWaiting { await Task.yield() }
        await toLibrary(vm)
        await toOffer(vm)
        #expect(vm.canGoBackInOnboarding)

        await vm.advanceOnboarding()
        #expect(vm.isLeavingOnboarding)
        #expect(!vm.canGoBackInOnboarding)
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .upsell)

        builder.release()
        await allow.value
        #expect(vm.phase == .feed)
    }

    // MARK: The first page follows the Favorites answer

    /// A view model on the gated builder, with Favorites to ask about, granted and on the Favorites step.
    private func atFavorites(builder: GatedBuilder) async -> FeedViewModel {
        library.needsPrompt = true
        library.favoritesCount = 12
        let vm = FeedViewModel(library: library, builder: builder, entitlements: TestEntitlements(), defaults: defaults)
        await vm.start()
        await vm.start()
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .favorites)
        #expect(builder.requests.map(\.skipFavorites) == [true], "Dealt as access was granted")
        return vm
    }

    @Test func aChangedAnswerDealsTheFirstPageAgain() async {
        let builder = GatedBuilder()
        let vm = await atFavorites(builder: builder)
        let number = vm.session?.number
        vm.setSkipFavorites(false)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .library, "Continue doesn't wait for it")
        await vm.waitForFirstPageRebuild()

        #expect(builder.requests.map(\.skipFavorites) == [true, false])
        #expect(builder.requests.last?.placeBudget == .zero, "Still the first page, without place names")
        #expect(vm.session?.number == number)
        #expect(vm.phase == .onboarding, "Still held until the last step")
        await finishOnboarding(vm)
        #expect(vm.phase == .feed)
        #expect(vm.index == 0)
    }

    @Test func anUnchangedAnswerKeepsTheFirstPage() async {
        let builder = GatedBuilder()
        let vm = await atFavorites(builder: builder)
        let cards = vm.cards.map(\.id)
        await vm.advanceOnboarding()
        await vm.waitForFirstPageRebuild()
        #expect(builder.requests.count == 1)
        await finishOnboarding(vm)
        #expect(vm.cards.map(\.id).prefix(cards.count) == cards[...])
    }

    @Test func onlyTheAnswerOnLeavingCounts() async {
        let builder = GatedBuilder()
        let vm = await atFavorites(builder: builder)
        vm.setSkipFavorites(false)
        vm.setSkipFavorites(true)
        await vm.advanceOnboarding()
        await vm.waitForFirstPageRebuild()
        #expect(builder.requests.count == 1)
    }

    @Test func anAnswerGivenWhileTheFirstPageIsDealtStillApplies() async {
        library.needsPrompt = true
        library.favoritesCount = 12
        let builder = GatedBuilder()
        builder.isGated = true
        let vm = FeedViewModel(library: library, builder: builder, entitlements: TestEntitlements(), defaults: defaults)
        await vm.start()
        let allow = Task { await vm.start() }
        while !builder.isWaiting { await Task.yield() }
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .favorites)
        vm.setSkipFavorites(false)
        await vm.advanceOnboarding()

        builder.release()
        await allow.value
        await vm.waitForFirstPageRebuild()
        #expect(builder.requests.map(\.skipFavorites) == [true, false])
    }

    @Test func finishingWhileTheFirstPageIsDealtAgainWaitsForIt() async {
        let builder = GatedBuilder()
        let vm = await atFavorites(builder: builder)
        vm.setSkipFavorites(false)
        builder.isGated = true
        await vm.advanceOnboarding()
        while !builder.isWaiting { await Task.yield() }

        await throughPractice(vm)
        #expect(vm.phase == .onboarding, "Never the feed on the old page")
        #expect(vm.isLeavingOnboarding)

        builder.release()
        await vm.waitForFirstPageRebuild()
        #expect(vm.phase == .feed)
        #expect(!vm.isLeavingOnboarding)
        #expect(builder.requests.map(\.skipFavorites) == [true, false])
    }

    /// Onboarding finishes while the first page is still being dealt, after Favorites was left the other way:
    /// the feed opens on a page dealt with the answer, never the old one.
    @Test func finishingBeforeTheFirstPageIsDealtStillFollowsTheAnswer() async {
        library.needsPrompt = true
        library.favoritesCount = 12
        let builder = GatedBuilder()
        builder.isGated = true
        let vm = FeedViewModel(library: library, builder: builder, entitlements: TestEntitlements(), defaults: defaults)
        await vm.start()
        let allow = Task { await vm.start() }
        while !builder.isWaiting { await Task.yield() }
        await vm.advanceOnboarding()
        vm.setSkipFavorites(false)
        await vm.advanceOnboarding()
        await throughPractice(vm)
        #expect(vm.isLeavingOnboarding)

        builder.release()
        await allow.value
        await vm.waitForFirstPageRebuild()
        #expect(vm.phase == .feed)
        #expect(builder.requests.map(\.skipFavorites) == [true, false])
    }

    /// Back to Favorites and out again with the first answer while a rebuild is under way: the newer rebuild
    /// lands, and the older one, finishing after it, is dropped.
    @Test func aRebuildOvertakenByAnotherAnswerIsDropped() async {
        let builder = GatedBuilder()
        let vm = await atFavorites(builder: builder)
        vm.setSkipFavorites(false)
        builder.isGated = true
        await vm.advanceOnboarding()
        while !builder.isWaiting { await Task.yield() }

        // The older rebuild stays held at the gate while the newer one runs straight through.
        builder.isGated = false
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .favorites)
        vm.setSkipFavorites(true)
        await vm.advanceOnboarding()
        await vm.waitForFirstPageRebuild()
        #expect(builder.requests.map(\.skipFavorites) == [true, false, true])
        let landed = vm.cards.map(\.id)

        builder.release()
        for _ in 0..<50 { await Task.yield() }
        #expect(vm.cards.map(\.id) == landed, "The older rebuild doesn't replace the newer one")
        #expect(vm.phase == .onboarding, "Still held")
        await finishOnboarding(vm)
        #expect(vm.phase == .feed)
    }

    /// A debug replay over a saved deck brings that deck back; the answer applies from its next page.
    @Test func aRestoredDeckIsNotDealtAgain() async {
        let store = InMemoryProgressStore()
        library.needsPrompt = false
        library.favoritesCount = 12
        let first = FeedViewModel(library: library, builder: MockFeedBuilder(), store: store,
                                  entitlements: TestEntitlements(), defaults: defaults)
        await first.start()
        #expect(first.phase == .feed)
        let saved = first.cards.map(\.id)
        first.admin.debugResetOnboarding()

        let builder = GatedBuilder()
        let replay = FeedViewModel(library: library, builder: builder, store: store,
                                   entitlements: TestEntitlements(), defaults: defaults)
        await replay.start()
        await replay.start()
        await replay.advanceOnboarding()
        #expect(replay.onboardingStep == .favorites)
        replay.setSkipFavorites(false)
        await replay.advanceOnboarding()
        await replay.waitForFirstPageRebuild()
        #expect(!builder.requests.contains { $0.placeBudget == .zero }, "No first page was dealt")
        #expect(replay.cards.map(\.id).prefix(saved.count) == saved[...])
    }
}
