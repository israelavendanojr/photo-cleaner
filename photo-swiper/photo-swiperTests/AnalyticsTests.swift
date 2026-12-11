import Foundation
import Testing
@testable import photo_swiper

/// Records what the view model sends, registers and switches. Unchecked: only touched from the main-actor test
/// that owns it.
private final class RecordingAnalytics: ProductEventLogging, @unchecked Sendable {
    private(set) var events: [ProductEvent] = []
    private(set) var registered: [SuperProperties] = []
    private(set) var sharing: [Bool] = []
    func log(_ event: ProductEvent) { events.append(event) }
    func register(_ properties: SuperProperties) { registered.append(properties) }
    func setSharing(_ isOn: Bool) { sharing.append(isOn) }

    func named(_ name: String) -> [ProductEvent] { events.filter { $0.name == name } }
}

/// Product analytics from the view model (JUN-151): what its intents send, the once-per-install events, the
/// super properties, and Settings' "Share usage data".
@MainActor
struct AnalyticsTests {
    private let library = FakeLibrary()
    private let defaults = freshDefaults()
    private let events = RecordingAnalytics()
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let lockedForFree = PlanAccess(free: .locked, paid: .unlocked)

    private func started(unlocked: Bool = true, defaults: UserDefaults? = nil, events: RecordingAnalytics? = nil,
                         entitlements: TestEntitlements? = nil, store: InMemoryProgressStore = InMemoryProgressStore()) async -> FeedViewModel {
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), store: store,
                               entitlements: entitlements ?? TestEntitlements(isUnlocked: unlocked),
                               defaults: defaults ?? self.defaults, events: events ?? self.events, now: { Self.now })
        await vm.start()
        return vm
    }

    // MARK: Once per install

    @Test func firstSwipeIsSentOncePerInstall() async {
        let vm = await started()
        vm.decideCurrent(.right)
        vm.decideCurrent(.left)
        #expect(events.named("first_swipe") == [.firstSwipe(.photo)])

        // A relaunch on the same install doesn't send it again.
        let again = RecordingAnalytics()
        let relaunched = await started(events: again)
        relaunched.decideCurrent(.right)
        #expect(again.named("first_swipe").isEmpty)
    }

    /// Someone who swiped before analytics existed isn't counted as swiping for the first time.
    @Test func firstSwipeIsNotSentForAnUpgradingUser() async {
        let store = InMemoryProgressStore()
        let before = await started(defaults: freshDefaults(), events: RecordingAnalytics(), store: store)
        before.decideCurrent(.right)

        let upgraded = await started(store: store)
        upgraded.decideCurrent(.right)

        #expect(events.named("first_swipe").isEmpty)
        #expect(defaults.bool(forKey: DefaultsKey.analyticsFirstSwipeSent), "Used up, so it's never sent late")
    }

    @Test func firstClearIsNotSentForAnUpgradingUser() async {
        let store = InMemoryProgressStore()
        let before = await started(defaults: freshDefaults(), events: RecordingAnalytics(), store: store)
        before.decideCurrent(.left)
        _ = await before.deleteNow(before.pendingItems)

        let upgraded = await started(store: store)
        upgraded.decideCurrent(.left)
        _ = await upgraded.deleteNow(upgraded.pendingItems)

        #expect(events.named("pile_clear_confirmed").count == 1)
        #expect(events.named("first_pile_cleared").isEmpty)
    }

    @Test func aConfirmedClearIsTheNorthStarAndTheFirstIsActivation() async throws {
        let vm = await started()
        for _ in 0..<2 { vm.decideCurrent(.left) }
        let pending = vm.pendingItems
        let bytes = pending.reduce(0) { $0 + $1.bytes }

        let freed = try #require(await vm.deleteNow(pending))

        #expect(freed == bytes)
        let clear = PileClear(itemsDeleted: 2, editsApplied: 0, bytesFreed: bytes, bytesFreedByEdits: 0,
                              lifetimeBytesFreed: vm.freedBytes)
        #expect(events.named("pile_clear_confirmed") == [.pileClearConfirmed(clear)])
        #expect(events.named("first_pile_cleared") == [.firstPileCleared(bytesFreed: bytes, itemsDeleted: 2)])

        vm.decideCurrent(.left)
        _ = await vm.deleteNow(vm.pendingItems)
        #expect(events.named("pile_clear_confirmed").count == 2)
        #expect(events.named("first_pile_cleared").count == 1)
    }

    @Test func aCancelledClearIsCountedAndNothingConfirmed() async {
        library.onDelete = { _ in throw DeletionError.cancelled }
        let vm = await started()
        for _ in 0..<2 { vm.decideCurrent(.left) }
        let pending = vm.pendingItems

        #expect(await vm.deleteNow(pending) == nil)

        #expect(events.named("pile_clear_cancelled") ==
            [.pileClearCancelled(items: 2, bytesPending: pending.reduce(0) { $0 + $1.bytes })])
        #expect(events.named("pile_clear_confirmed").isEmpty)
        #expect(events.named("first_pile_cleared").isEmpty)
    }

    // MARK: Pile

    @Test func openingAndKeepingFromThePileAreCounted() async {
        let vm = await started()
        for _ in 0..<3 { vm.decideCurrent(.left) }
        vm.pileOpened()
        #expect(events.named("pile_opened") == [.pileOpened(items: 3, edits: 0, bytesPending: vm.pendingBytes)])

        vm.keep(Array(vm.pendingItems.prefix(2)))
        #expect(events.named("pile_items_kept") == [.pileItemsKept(count: 2)])

        // Nothing left to keep among these, so nothing's counted.
        vm.keep([])
        #expect(events.named("pile_items_kept").count == 1)
    }

    // MARK: Paywall

    @Test func aPurchaseNamesThePaywallItWasMadeOn() async {
        let entitlements = TestEntitlements(isUnlocked: false)
        let vm = await started(entitlements: entitlements)
        vm.paywallAppeared(.swipeWall)
        vm.notePlanSelected(.monthly)

        #expect(await vm.purchaseUnlock(.monthly))
        vm.paywallDisappeared(.swipeWall)

        #expect(events.events.suffix(4) == [
            .paywallShown(.swipeWall, feature: nil),
            .paywallPlanSelected(.monthly),
            .purchaseStarted(.monthly, source: .swipeWall),
            .purchaseFinished(.monthly, source: .swipeWall, result: .purchased),
        ])
        // Closed by the unlock, so not a dismissal.
        #expect(events.named("paywall_dismissed").isEmpty)
    }

    @Test func aPendingPurchaseAndAClosedPaywallAreCounted() async {
        let entitlements = TestEntitlements(isUnlocked: false)
        entitlements.unlockResult = .pending
        let vm = await started(entitlements: entitlements)
        vm.paywallAppeared(.settings)

        #expect(await vm.purchaseUnlock(.once) == false)
        vm.paywallDisappeared(.settings)

        #expect(events.named("purchase_finished") == [.purchaseFinished(.once, source: .settings, result: .pending)])
        #expect(events.named("paywall_dismissed") == [.paywallDismissed(.settings)])
    }

    @Test func restoreOutcomesAreCounted() async {
        let entitlements = TestEntitlements(isUnlocked: false)
        entitlements.restoreResult = .nothingToRestore
        let vm = await started(entitlements: entitlements)
        #expect(await vm.restorePurchases() == false)
        #expect(events.named("restore_finished") == [.restoreFinished(.nothing)])
    }

    // MARK: Onboarding

    @Test func onboardingSendsItsFunnelAndAnswers() async {
        library.needsPrompt = true
        library.access = .limited
        let vm = await started(unlocked: true)
        #expect(vm.phase == .onboarding)

        vm.noteOnboardingPage(.welcome)
        vm.noteOnboardingPage(.reason)
        vm.answerReason(.other, detail: "my cat photos")
        vm.noteOnboardingPage(.space)
        vm.toggleSpaceAnswer(.videos)
        vm.toggleSpaceAnswer(.screenshots)
        vm.noteOnboardingPage(.access)
        vm.noteOnboardingPage(.space)
        vm.noteOnboardingPage(.access)
        await vm.start()

        #expect(events.named("onboarding_step_viewed") == [
            .onboardingStepViewed(.welcome, replay: false),
            .onboardingStepViewed(.reason, replay: false),
            .onboardingStepViewed(.space, replay: false),
            .onboardingStepViewed(.access, replay: false),
            .onboardingStepViewed(.space, replay: true),
            .onboardingStepViewed(.access, replay: true),
        ])
        // Sent once, on the way forward, and without the words typed for "Other".
        #expect(events.named("onboarding_reason_answered") == [.onboardingReasonAnswered(.other)])
        #expect(events.named("onboarding_space_answered") == [.onboardingSpaceAnswered([.screenshots, .videos])])
        #expect(events.named("photo_access_result") == [.photoAccessResult(.limited)])

        // Unlocked, so "Your library" and practice are the last steps.
        while vm.phase == .onboarding, vm.isOnboardingAccessGranted, vm.onboardingStep != .practice {
            await vm.advanceOnboarding()
        }
        await vm.advanceOnboarding()
        #expect(events.named("onboarding_completed") == [.onboardingCompleted(upsellShown: false, seconds: 0)])
    }

    @Test func aReturningLaunchDoesNotReportPhotoAccess() async {
        _ = await started()
        #expect(events.named("photo_access_result").isEmpty)
    }

    // MARK: Super properties and sharing

    @Test func superPropertiesDescribeTheLaunch() async throws {
        library.totalItems = 6000
        let entitlements = TestEntitlements(isUnlocked: true)
        entitlements.activePlan = .monthly
        defaults.set(true, forKey: DefaultsKey.hasOnboarded)
        library.access = .limited
        _ = await started(entitlements: entitlements)

        let last = try #require(events.registered.last)
        #expect(last == SuperProperties(plan: .monthly, photoAccess: .limited, librarySize: .from5kTo20k,
                                        onboarded: true, remindersOn: false))
        // Registered again only when something changed.
        #expect(zip(events.registered, events.registered.dropFirst()).allSatisfy { $0 != $1 })
    }

    @Test func shareUsageIsOnByDefaultAndTheChoiceIsSavedAndApplied() async {
        let vm = await started()
        #expect(vm.sharesUsage)
        #expect(events.sharing == [true])

        vm.setShareUsage(false)

        #expect(!vm.sharesUsage)
        #expect(defaults.object(forKey: DefaultsKey.shareUsage) as? Bool == false)
        #expect(events.sharing == [true, false])

        // The next launch starts with it off.
        let again = RecordingAnalytics()
        let relaunched = await started(events: again)
        #expect(!relaunched.sharesUsage)
        #expect(again.sharing == [false])
    }

    @Test func aFullPileIsCounted() async {
        // A free bin of one byte: the first delete fills it, and the second is refused.
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), store: InMemoryProgressStore(),
                               entitlements: TestEntitlements(isUnlocked: false), defaults: defaults,
                               freeTier: .fixed(FreeTierLimits(freeBinBytes: 1)), events: events, now: { Self.now })
        await vm.start()
        vm.decideCurrent(.left)
        #expect(events.named("pile_full_hit").isEmpty)

        vm.decideCurrent(.left)

        #expect(vm.isPileFullNoticePresented)
        #expect(events.named("pile_full_hit") == [.pileFullHit])

        // The deck refusing the swipe itself says so too.
        vm.dismissPileFullNotice()
        vm.refuseCurrent(.left)
        #expect(events.named("pile_full_hit").count == 2)
    }

    @Test func aLockedFeaturesPaywallNamesTheFeature() async {
        let vm = await started(unlocked: false)
        vm.requestUnlock(.feedSort)
        vm.paywallAppeared(.lockedFeature)
        #expect(events.named("paywall_shown") == [.paywallShown(.lockedFeature, feature: .feedSort)])
    }

    /// Onboarding's offer can be gone back to and forth; it counts as shown once, and never as dismissed.
    @Test func onboardingsOfferCountsOnce() async {
        let vm = await started(unlocked: false)
        for _ in 0..<3 {
            vm.paywallAppeared(.onboarding)
            vm.paywallDisappeared(.onboarding)
        }
        #expect(events.named("paywall_shown") == [.paywallShown(.onboarding, feature: nil)])
        #expect(events.named("paywall_dismissed").isEmpty)
    }

    @Test func aFailedOrCancelledPurchaseIsCounted() async {
        let entitlements = TestEntitlements(isUnlocked: false)
        let vm = await started(entitlements: entitlements)
        entitlements.unlockResult = .failed
        _ = await vm.purchaseUnlock(.once)
        vm.resetPurchaseStatus()
        entitlements.unlockResult = .cancelled
        _ = await vm.purchaseUnlock(.once)
        #expect(events.named("purchase_finished") == [
            .purchaseFinished(.once, source: nil, result: .failed),
            .purchaseFinished(.once, source: nil, result: .cancelled),
        ])
    }

    @Test func anAskToBuyApprovalUpdatesThePlan() async throws {
        let entitlements = TestEntitlements(isUnlocked: false)
        let vm = await started(entitlements: entitlements)
        #expect(events.registered.last?.plan == .free)
        entitlements.isUnlocked = true
        entitlements.activePlan = .once
        vm.entitlementChanged()
        #expect(try #require(events.registered.last).plan == .once)
    }

    @Test func leavingFavoritesSendsTheAnswer() async {
        library.needsPrompt = true
        library.favoritesCount = 12
        let vm = await started()
        // Allow, then on from the primer, as the view does once access shows granted.
        await vm.start()
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .favorites)
        vm.setSkipFavorites(true)
        await vm.advanceOnboarding()
        #expect(events.named("onboarding_favorites_answered") == [.onboardingFavoritesAnswered(skip: true)])
    }

    /// The no-access screen asks again every time the app comes back; only a changed answer is counted.
    @Test func aDeniedAccessIsCountedOnlyWhenItChanges() async {
        library.access = .denied
        defaults.set(true, forKey: DefaultsKey.hasOnboarded)
        let vm = await started()
        #expect(vm.phase == .noAccess)
        await vm.start()
        await vm.start()
        #expect(events.named("photo_access_result").isEmpty)

        library.access = .full
        await vm.start()
        #expect(events.named("photo_access_result") == [.photoAccessResult(.full)])
    }

    // MARK: Swiping (part b)

    @Test func aStretchOfSwipingIsSentOnceAsItEnds() async throws {
        let vm = await started()
        vm.decideCurrent(.left)
        vm.decideCurrent(.right)
        vm.undo()
        vm.decideCurrent(.up)

        vm.sceneBackgrounded()
        vm.sceneBackgrounded()

        let summaries = events.events.compactMap { if case .feedSessionEnded(let s) = $0 { s } else { nil } }
        let summary = try #require(summaries.first)
        #expect(summaries.count == 1, "A second background with nothing new sends nothing")
        #expect((summary.left, summary.right, summary.up, summary.undos) == (1, 1, 1, 1))
        #expect(summary.ended == .backgrounded)
        #expect(summary.sort == .recommended)
    }

    @Test func leavingTheFeedEndsTheStretch() async throws {
        let vm = await started()
        vm.decideCurrent(.left)
        vm.feedLeft()
        let summary = try #require(events.events.compactMap { if case .feedSessionEnded(let s) = $0 { s } else { nil } }.first)
        #expect(summary.ended == .leftFeed)
    }

    @Test func runningOutOfSwipesEndsTheStretchAtTheWall() async throws {
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), store: InMemoryProgressStore(),
                               entitlements: TestEntitlements(isUnlocked: false), defaults: defaults,
                               allowanceStore: SwipeAllowanceStore(initial: SwipeAllowance(balance: 1, tunables: .standard, now: Self.now)),
                               events: events, now: { Self.now })
        await vm.start()
        vm.decideCurrent(.right)
        vm.decideCurrent(.right)

        #expect(vm.isWallPresented)
        let summary = try #require(events.events.compactMap { if case .feedSessionEnded(let s) = $0 { s } else { nil } }.first)
        #expect(summary.ended == .outOfSwipes)
        #expect(summary.right == 1)
        #expect(events.named("swipe_wall_shown").count == 1)
    }

    @Test func refusedSwipesAreCounted() async throws {
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), store: InMemoryProgressStore(),
                               entitlements: TestEntitlements(isUnlocked: false), defaults: defaults,
                               freeTier: .fixed(FreeTierLimits(freeBinBytes: 1)), events: events, now: { Self.now })
        await vm.start()
        vm.decideCurrent(.left)
        vm.refuseCurrent(.left)
        vm.sceneBackgrounded()
        let summary = try #require(events.events.compactMap { if case .feedSessionEnded(let s) = $0 { s } else { nil } }.first)
        #expect(summary.refused == 1)
    }

    // MARK: Features (part b)

    @Test func filteringAndSortingAreFeatureUses() async {
        let vm = await started()
        vm.focusFeed(on: .allVideos)
        vm.focusFeed(on: .allVideos)
        vm.sortFeed(by: .largest)
        vm.sortFeed(by: .recommended)
        #expect(events.named("feature_used") == [
            .featureUsed(.feedFilters, access: .unlocked, focus: .allVideos),
            .featureUsed(.feedSort, access: .unlocked, sort: .largest),
        ])
    }

    @Test func aLockedFeatureTapIsCountedOncePerPrompt() async {
        let vm = await started(unlocked: false)
        vm.requestUnlock(.feedSort)
        vm.requestUnlock(.feedSort)
        vm.lockedPromptDismissed()
        vm.requestUnlock(.feedSort)
        #expect(events.named("locked_feature_tapped") == [.lockedFeatureTapped(.feedSort), .lockedFeatureTapped(.feedSort)])
    }

    @Test func replayingTheTutorialAndTheReviewPromptAreCounted() async {
        let vm = await started()
        vm.replayTutorial()
        vm.finishReviewPrompt(asked: false)
        vm.finishReviewPrompt(asked: true)
        #expect(events.named("tutorial_replayed").count == 1)
        #expect(events.named("review_prompt_asked").count == 1)
    }

    // MARK: Coming back (part b)

    @Test func turningRemindersOnAndOffIsCounted() async {
        let center = FakeNotificationCenter()
        center.grants = false
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), store: InMemoryProgressStore(),
                               entitlements: TestEntitlements(isUnlocked: false), defaults: defaults,
                               notifier: RefillNotifier(center: center, defaults: defaults), events: events, now: { Self.now })
        await vm.start()

        await vm.remindWhenSwipesAreBack()
        center.grants = true
        await vm.setRemindersEnabled(true)
        await vm.setRemindersEnabled(false)

        #expect(events.named("reminder_permission_result") ==
            [.reminderPermissionResult(granted: false), .reminderPermissionResult(granted: true)])
        #expect(events.named("reminders_toggled") == [
            .remindersToggled(on: false, from: .onboarding),
            .remindersToggled(on: true, from: .settings),
            .remindersToggled(on: false, from: .settings),
        ])
        #expect(events.registered.last?.remindersOn == false)
    }

    @Test func aTappedReminderNamesTheLineItCarried() async {
        let vm = await started()
        vm.reminderOpened(ReminderTap(id: RefillReminder.fullID, line: 2))
        vm.reminderOpened(ReminderTap(id: RefillReminder.nextID, line: nil))
        vm.reminderOpened(ReminderTap(id: RefillReminder.testIDPrefix + RefillReminder.fullID, line: 1))
        #expect(events.named("reminder_opened") == [.reminderOpened(.full, line: 2), .reminderOpened(.refill, line: nil)])
    }

    /// A tap is reported once, however often the router is read.
    @Test func theRouterHandsOverATapOnce() {
        let router = NotificationRouter()
        router.requestFeed(from: ReminderTap(id: RefillReminder.nextID, line: 3))
        #expect(router.consumeReminderTap() == ReminderTap(id: RefillReminder.nextID, line: 3))
        #expect(router.consumeReminderTap() == nil)
    }

    @Test func remindersWithoutANotifierSendNothing() async {
        let vm = await started()
        await vm.remindWhenSwipesAreBack()
        await vm.setRemindersEnabled(true)
        #expect(events.named("reminders_toggled").isEmpty)
        #expect(events.named("reminder_permission_result").isEmpty)
    }

    // MARK: Caught up and the wall, as the deck drives them

    @Test func swipingTheLastCardIsCaughtUp() async throws {
        let builder = RunningOutBuilder()
        let vm = FeedViewModel(library: library, builder: builder, store: InMemoryProgressStore(), entitlements: TestEntitlements(),
                               defaults: defaults, events: events, now: { Self.now })
        await vm.start()
        builder.isExhausted = true
        while vm.currentCard != nil { vm.decideCurrent(.right) }
        await vm.waitForPage()

        #expect(vm.phase == .caughtUp)
        #expect(events.named("caught_up_reached").count == 1)
        let summary = try #require(events.events.compactMap { if case .feedSessionEnded(let s) = $0 { s } else { nil } }.first)
        #expect(summary.ended == .caughtUp)
    }

    /// A filter that leaves nothing isn't the user finishing their deck.
    @Test func aFocusThatLeavesNothingIsNotCaughtUp() async {
        let builder = RunningOutBuilder()
        let vm = FeedViewModel(library: library, builder: builder, store: InMemoryProgressStore(), entitlements: TestEntitlements(),
                               defaults: defaults, events: events, now: { Self.now })
        await vm.start()
        vm.decideCurrent(.right)
        builder.isExhausted = true
        vm.focusFeed(on: .documents)
        await vm.waitForPage()

        #expect(vm.phase == .caughtUp)
        #expect(events.named("caught_up_reached").isEmpty)
    }

    /// The path the deck takes out of swipes: it refuses the swipe, which opens the wall.
    @Test func aRefusedSwipeOutOfSwipesEndsTheStretchAtTheWall() async throws {
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), store: InMemoryProgressStore(),
                               entitlements: TestEntitlements(isUnlocked: false), defaults: defaults,
                               allowanceStore: SwipeAllowanceStore(initial: SwipeAllowance(balance: 1, tunables: .standard, now: Self.now)),
                               events: events, now: { Self.now })
        await vm.start()
        vm.decideCurrent(.right)
        vm.refuseCurrent(.right)

        #expect(vm.isWallPresented)
        #expect(events.named("swipe_wall_shown").count == 1)
        let summary = try #require(events.events.compactMap { if case .feedSessionEnded(let s) = $0 { s } else { nil } }.first)
        #expect((summary.right, summary.refused, summary.ended) == (1, 1, .outOfSwipes))
    }

    @Test func theLibraryCompletingIsCountedUnlessSimulated() async {
        let vm = await started()
        vm.admin.debugSetSimulatesComplete(true)
        vm.markCompleteCelebrated()
        #expect(events.named("library_completed").isEmpty)
        vm.admin.debugSetSimulatesComplete(false)
        vm.markCompleteCelebrated()
        #expect(events.named("library_completed").count == 1)
    }

    @Test func aLockedFilterFocusedFromTopCategoriesIsNotAFilterUse() async {
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), store: InMemoryProgressStore(),
                               entitlements: TestEntitlements(isUnlocked: false), defaults: defaults,
                               features: .fixed([.feedFilters: Self.lockedForFree]), events: events, now: { Self.now })
        await vm.start()
        vm.focusFeed(on: .category(.screenshot))
        #expect(events.named("feature_used").isEmpty)
    }

    @Test func aBundleCardIsAFeatureUse() async throws {
        let vm = await started()
        while let card = vm.currentCard, card.feature == nil { vm.decideCurrent(.right) }
        let feature = try #require(vm.currentCard?.feature)
        vm.decideCurrent(.right)
        #expect(events.named("feature_used").contains(.featureUsed(feature, access: .unlocked)))
    }
}

/// The mock deck until `isExhausted`, then nothing: the library has no more to deal.
private final class RunningOutBuilder: FeedBuilding, @unchecked Sendable {
    // Unchecked: only touched from the main-actor test that owns it.
    var isExhausted = false
    func makeSession(number: Int, options: FeedOptions) async -> Session {
        isExhausted ? Session(number: number, cards: []) : MockFeedBuilder().makeSessionNow(number: number, options: options)
    }
}

/// Counts how often the real logger would have been built.
private final class CountingFactory: @unchecked Sendable {
    // Unchecked: only touched from the test that owns it.
    let logger = RecordingAnalytics()
    private(set) var made = 0
    func make() -> any ProductEventLogging {
        made += 1
        return logger
    }
}

/// The logger a sending launch gets (JUN-151): PostHog is set up only while "Share usage data" is on.
struct SwitchingProductEventsTests {
    private static let properties = SuperProperties(plan: .free, photoAccess: .full, librarySize: .under1k,
                                                    onboarded: true, remindersOn: false)

    @Test func optedOutNeverBuildsTheRealLogger() {
        let factory = CountingFactory()
        let events = SwitchingProductEvents(sharing: false) { factory.make() }
        events.register(Self.properties)
        events.log(.pileFullHit)
        events.setSharing(false)
        #expect(factory.made == 0)
    }

    @Test func turningSharingOnBuildsItOnceWithWhatWasRegistered() {
        let factory = CountingFactory()
        let events = SwitchingProductEvents(sharing: false) { factory.make() }
        events.register(Self.properties)
        events.log(.pileFullHit)

        events.setSharing(true)
        events.log(.pileFullHit)
        events.setSharing(false)
        events.setSharing(true)

        #expect(factory.made == 1)
        #expect(factory.logger.registered == [Self.properties])
        #expect(factory.logger.events == [.pileFullHit], "Nothing from before sharing was on")
        #expect(factory.logger.sharing == [true, false, true])
    }

    @Test func optedInBuildsItAtLaunch() {
        let factory = CountingFactory()
        let events = SwitchingProductEvents(sharing: true) { factory.make() }
        events.log(.pileFullHit)
        #expect(factory.made == 1)
        #expect(factory.logger.events == [.pileFullHit])
    }
}
