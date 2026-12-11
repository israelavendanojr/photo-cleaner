import CoreGraphics
import Foundation
import Testing
@testable import photo_swiper

/// Records practice's events, so a test can see what practice reported; onboarding's own funnel events are
/// `AnalyticsTests`'. Unchecked: the logger protocol is Sendable, but this fake is only touched from the
/// main-actor test that owns it.
private final class RecordingEvents: ProductEventLogging, @unchecked Sendable {
    private(set) var events: [ProductEvent] = []
    func log(_ event: ProductEvent) {
        if case .practice = event { events.append(event) }
    }
}

/// Onboarding's practice deck (JUN-164): where the step falls, going back from and to it, what each card
/// accepts, and that practising records nothing anywhere.
@MainActor
struct OnboardingPracticeTests {
    private let library = FakeLibrary()
    private let defaults = freshDefaults()
    private let store = InMemoryProgressStore()
    private let events = RecordingEvents()
    private let photos = OnboardingPhotos.photos(style: .stock)

    private func launched(unlocked: Bool = false, reminders: Bool = true) async -> FeedViewModel {
        library.needsPrompt = true
        let notifier = reminders ? RefillNotifier(center: FakeNotificationCenter(), defaults: defaults) : nil
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), store: store,
                               entitlements: TestEntitlements(isUnlocked: unlocked), defaults: defaults,
                               notifier: notifier, events: events)
        await vm.start()
        // Allow, then on to "Your library".
        await vm.start()
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .library)
        return vm
    }

    // MARK: Where it falls

    /// Forward and back through the steps after "Your library" (JUN-188): practice, then the offer where it's
    /// made, then reminders where they're offered to a user carrying on free.
    @Test(arguments: [(true, true), (true, false), (false, true), (false, false)])
    func stepsAfterYourLibraryGoBothWays(reminders: Bool, offer: Bool) async {
        let vm = await launched(unlocked: !offer, reminders: reminders)
        var expected: [OnboardingStep] = [.library, .practice]
        if offer { expected.append(.upsell) }
        if offer && reminders { expected.append(.notifications) }

        var seen: [OnboardingStep] = [vm.onboardingStep]
        for _ in 1..<expected.count {
            await vm.advanceOnboarding()
            seen.append(vm.onboardingStep)
        }
        #expect(seen == expected)
        #expect(vm.phase == .onboarding)

        var back: [OnboardingStep] = [vm.onboardingStep]
        for _ in 1..<expected.count {
            vm.goBackInOnboarding()
            back.append(vm.onboardingStep)
        }
        #expect(back == expected.reversed())
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .intro, "\"Your library\" goes back to the primer")

        // And on through to the feed.
        for _ in 0...expected.count {
            await vm.advanceOnboarding()
        }
        #expect(vm.phase == .feed)
    }

    @Test func practiceComesAfterYourLibraryThenTheOfferThenReminders() async {
        let vm = await launched()
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .practice)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .upsell)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .notifications)
        await vm.advanceOnboarding()
        #expect(vm.phase == .feed)
    }

    @Test func withoutRemindersTheOfferIsLast() async {
        let vm = await launched(reminders: false)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .practice)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .upsell)
        await vm.advanceOnboarding()
        #expect(vm.phase == .feed)
    }

    @Test func unlockedUsersPracticeTooThenOnboardingEnds() async {
        let vm = await launched(unlocked: true)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .practice)
        #expect(vm.phase == .onboarding)
        await vm.advanceOnboarding()
        #expect(vm.phase == .feed, "No offer, and so no reminders")
    }

    // MARK: Going back

    @Test func backGoesRemindersToOfferToPracticeToYourLibrary() async {
        let vm = await launched()
        for _ in 0..<3 {
            await vm.advanceOnboarding()
        }
        #expect(vm.onboardingStep == .notifications)
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .upsell)
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .practice)
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .library)
    }

    // MARK: Recording nothing

    @Test func practisingRecordsNothing() async {
        let vm = await launched(reminders: false)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .practice)
        let swipesBefore = vm.swipesLeft
        let statsBefore = vm.stats

        // Everything the practice deck reports, start to finish.
        vm.notePractice(.started)
        for step in PracticeDeck.Step.allCases {
            vm.notePractice(.stepDone(step))
        }
        vm.notePractice(.finished)
        for _ in 0..<3 {
            await vm.advanceOnboarding()
        }
        #expect(vm.phase == .feed)

        #expect(vm.swipesLeft == swipesBefore, "No free swipes spent")
        #expect(vm.pendingItems.isEmpty, "Nothing in the bin")
        #expect(vm.pendingEdits.isEmpty)
        #expect(!vm.canUndo, "No decision to undo")
        #expect(vm.stats.reviewedItems == statsBefore.reviewedItems)
        #expect(vm.stats.freedBytes == statsBefore.freedBytes)
        #expect(store.reviewedCount() == 0, "No decisions saved")
        #expect(store.cleanupHistory().isEmpty)
        #expect(store.laterIDs().isEmpty)
    }

    @Test func practiceEventsGoToTheLoggerOnly() async {
        let vm = await launched()
        vm.notePractice(.started)
        vm.notePractice(.stepDone(.delete))
        vm.notePractice(.left(.keep))
        #expect(events.events == [.practice(.started), .practice(.stepDone(.delete)), .practice(.left(.keep))])
        #expect(!vm.hasFinishedPractice)
    }

    @Test func finishingIsRememberedAndADebugResetForgetsIt() async {
        let vm = await launched()
        #expect(!vm.hasFinishedPractice)
        vm.notePractice(.finished)
        #expect(vm.hasFinishedPractice)
        #expect(defaults.bool(forKey: DefaultsKey.hasFinishedPractice))

        let relaunched = FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                                       defaults: defaults)
        #expect(relaunched.hasFinishedPractice, "Remembered across launches")

        vm.admin.debugResetOnboarding()
        #expect(!defaults.bool(forKey: DefaultsKey.hasFinishedPractice))
    }

    // MARK: The deck

    @Test func eachCardOnlyGoesTheWayItAsks() throws {
        var deck = PracticeDeck(photos: photos)
        for (step, wrong) in [(PracticeDeck.Step.delete, SwipeDirection.right), (.keep, .up), (.later, .left)] {
            #expect(deck.step == step)
            #expect(!deck.allows(wrong))
            let wentWrongWay = deck.swiped(wrong)
            #expect(!wentWrongWay, "A wrong way changes nothing")
            #expect(deck.step == step)
            let wentRightWay = try deck.swiped(#require(step.direction))
            #expect(wentRightWay)
        }
        #expect(deck.step == .undo)
        #expect(SwipeDirection.allCases.allSatisfy { !deck.allows($0) }, "Only Undo is asked for")
    }

    @Test func undoBringsBackTheLastCardFromWhereItLeftAndFinishes() {
        var deck = PracticeDeck(photos: photos)
        let undoneEarly = deck.undo()
        #expect(!undoneEarly, "Not before it's asked for")
        for direction in [SwipeDirection.left, .right, .up] {
            deck.swiped(direction)
        }
        #expect(deck.top == 3)
        let undone = deck.undo()
        #expect(undone)
        #expect(deck.top == 2)
        #expect(deck.returning == .up)
        #expect(deck.isFinished)
        #expect(deck.instruction == PracticeDeck.closingLine)
        let undoneTwice = deck.undo()
        #expect(!undoneTwice)
    }

    @Test func wrongMovesNudge() {
        var deck = PracticeDeck(photos: photos)
        deck.refused()
        deck.refused()
        #expect(deck.nudges == 2)
        #expect(deck.step == .delete)
    }

    @Test(arguments: OnboardingPhotoStyle.allCases)
    func everyBundledSetHasAPhotoPerCard(_ style: OnboardingPhotoStyle) {
        #expect(OnboardingPhotos.photos(style: style).count >= PracticeDeck.cardCount)
    }

    @Test func practiceUsesTheBundledPhotosNeverTheUsersOwn() {
        let deck = PracticeDeck(photos: photos)
        #expect(deck.photos.count == PracticeDeck.cardCount)
        #expect(deck.photos.allSatisfy {
            if case .bundled = $0 {
                true
            } else {
                false
            }
        })
    }

    @Test func aFinishedDeckOpensOnTheClosingLine() {
        let deck = PracticeDeck.finished(photos: photos)
        #expect(deck.isFinished)
        #expect(!deck.canUndo)
        #expect(deck.instruction == PracticeDeck.closingLine)
    }
}

/// How a drag follows and lets go (`SwipeThresholds.follow` / `release`). The feed allows every way and must
/// behave exactly as before; practice cards allow one (JUN-164).
struct SwipeAllowsTests {
    private static let all: (SwipeDirection) -> Bool = { _ in true }
    private static let onlyLeft: (SwipeDirection) -> Bool = { $0 == .left }

    private static let drags: [CGSize] = [
        .zero, CGSize(width: -40, height: 5), CGSize(width: -130, height: 10), CGSize(width: 150, height: -20),
        CGSize(width: 10, height: -140), CGSize(width: 0, height: 90), CGSize(width: -80, height: -80),
    ]

    @Test(arguments: drags)
    func allowingEveryWayFollowsTheFingerAndArmsAsBefore(_ t: CGSize) {
        let follow = SwipeThresholds.follow(t, allows: Self.all)
        #expect(follow.offset == t)
        #expect(follow.progress == SwipeThresholds.progress(for: t))
        #expect(follow.armed == SwipeThresholds.armed(t))
    }

    @Test(arguments: drags)
    func allowingEveryWayReleasesAsBefore(_ t: CGSize) {
        let predicted = CGSize(width: t.width * 3, height: t.height * 3)
        let release = SwipeThresholds.release(t, predicted: predicted, allows: Self.all)
        if let direction = SwipeThresholds.commit(t, predicted: predicted) {
            #expect(release == .commit(direction))
        } else {
            #expect(release == .snapBack)
        }
    }

    @Test func aWayThatIsntAllowedDragsStifflyAndNeverArms() {
        let t = CGSize(width: 200, height: 0)
        let follow = SwipeThresholds.follow(t, allows: Self.onlyLeft)
        #expect(follow.offset == CGSize(width: 200 * SwipeThresholds.stiffness, height: 0))
        #expect(follow.progress == 0, "The card behind doesn't come up")
        #expect(follow.armed == nil, "No threshold haptic")
    }

    @Test func theAllowedWayStillArms() {
        let follow = SwipeThresholds.follow(CGSize(width: -200, height: 0), allows: Self.onlyLeft)
        #expect(follow.armed == .left)
    }

    @Test func aFlickTheWrongWayIsDisallowedNotCommitted() {
        let release = SwipeThresholds.release(CGSize(width: 40, height: 0), predicted: CGSize(width: 400, height: 0),
                                              allows: Self.onlyLeft)
        #expect(release == .disallowed(.right))
    }

    @Test func aShortDragTheWrongWayJustSnapsBack() {
        let release = SwipeThresholds.release(CGSize(width: 20, height: 0), predicted: CGSize(width: 30, height: 0),
                                              allows: Self.onlyLeft)
        #expect(release == .snapBack)
    }
}
