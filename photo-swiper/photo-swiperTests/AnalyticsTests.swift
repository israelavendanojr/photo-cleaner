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

    private func started(unlocked: Bool = true, defaults: UserDefaults? = nil, events: RecordingAnalytics? = nil,
                         entitlements: TestEntitlements? = nil) async -> FeedViewModel {
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), store: InMemoryProgressStore(),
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
    }
}
