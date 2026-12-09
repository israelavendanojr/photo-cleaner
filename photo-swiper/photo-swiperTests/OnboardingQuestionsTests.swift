import Foundation
import Testing
@testable import photo_swiper

/// Onboarding's questions: what's taking up space and what brings the user here (JUN-159), whose answers stay
/// on the phone and only change onboarding's own words, never the deck; and whether to leave Favorites out
/// (JUN-188), which is Settings' own setting.
@MainActor
struct OnboardingQuestionsTests {
    private let defaults = freshDefaults()

    private func model(library: FakeLibrary = FakeLibrary()) -> FeedViewModel {
        FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: TestEntitlements(isUnlocked: false),
                      defaults: defaults)
    }

    // MARK: What's taking up space

    @Test func anythingButNotSureCanBePickedTogether() {
        var picks = Set<SpaceAnswer>()
        picks = SpaceAnswer.toggling(.screenshots, in: picks)
        picks = SpaceAnswer.toggling(.videos, in: picks)
        #expect(picks == [.screenshots, .videos])
        picks = SpaceAnswer.toggling(.screenshots, in: picks)
        #expect(picks == [.videos], "Tapping again unpicks")
    }

    @Test func notSureClearsTheOthersAndTheyClearNotSure() {
        var picks: Set<SpaceAnswer> = [.screenshots, .blurry]
        picks = SpaceAnswer.toggling(.notSure, in: picks)
        #expect(picks == [.notSure])
        picks = SpaceAnswer.toggling(.duplicates, in: picks)
        #expect(picks == [.duplicates])
    }

    // MARK: All of the above (JUN-166): a shortcut for the four, not an answer of its own

    private static let four: Set<SpaceAnswer> = [.screenshots, .videos, .duplicates, .blurry]

    @Test func allOfTheAbovePicksAllFour() {
        #expect(SpaceAnswer.togglingAll(in: []) == Self.four)
        #expect(SpaceAnswer.togglingAll(in: [.videos, .blurry]) == Self.four, "Some picked: picks the rest")
    }

    @Test func allOfTheAboveClearsNotSure() {
        #expect(SpaceAnswer.togglingAll(in: [.notSure]) == Self.four)
    }

    @Test func allOfTheAboveWithAllFourPickedClearsThem() {
        #expect(SpaceAnswer.togglingAll(in: Self.four).isEmpty)
    }

    @Test func allOfTheAboveIsCheckedExactlyWhenAllFourArePicked() {
        #expect(SpaceAnswer.isAll(Self.four))
        #expect(!SpaceAnswer.isAll([]))
        #expect(!SpaceAnswer.isAll([.notSure]))
        #expect(!SpaceAnswer.isAll([.screenshots, .videos, .duplicates]))
        // Picking the last of the four one by one checks it too.
        var picks: Set<SpaceAnswer> = [.screenshots, .videos, .duplicates]
        picks = SpaceAnswer.toggling(.blurry, in: picks)
        #expect(SpaceAnswer.isAll(picks))
    }

    @Test(arguments: [SpaceAnswer.screenshots, .videos, .duplicates, .blurry])
    func unpickingAnyOfTheFourUnchecksAllOfTheAbove(answer: SpaceAnswer) {
        let picks = SpaceAnswer.toggling(answer, in: SpaceAnswer.togglingAll(in: []))
        #expect(picks == Self.four.subtracting([answer]))
        #expect(!SpaceAnswer.isAll(picks))
    }

    @Test func notSureStillClearsAllFour() {
        let picks = SpaceAnswer.toggling(.notSure, in: SpaceAnswer.togglingAll(in: []))
        #expect(picks == [.notSure])
        #expect(!SpaceAnswer.isAll(picks))
    }

    /// Saved as the four answers' own raw values, so nothing new is written and old installs read the same.
    @Test func allOfTheAboveSavesTheFourAnswers() {
        let vm = model()
        vm.toggleSpaceAnswer(.notSure)
        vm.toggleAllSpaceAnswers()
        #expect(vm.onboardingSpaceAnswers == Self.four)
        #expect(defaults.stringArray(forKey: DefaultsKey.onboardingSpaceAnswers)
            == ["screenshots", "videos", "duplicates", "blurry"])
        #expect(model().onboardingSpaceAnswers == Self.four)

        vm.toggleAllSpaceAnswers()
        #expect(vm.onboardingSpaceAnswers.isEmpty)
        #expect(model().onboardingSpaceAnswers.isEmpty)
    }

    @Test func theAnswersAreSavedOnThePhone() {
        let vm = model()
        vm.toggleSpaceAnswer(.videos)
        vm.toggleSpaceAnswer(.duplicates)
        vm.answerReason(.iCloud)
        #expect(vm.onboardingSpaceAnswers == [.videos, .duplicates])
        #expect(vm.onboardingReason == .iCloud)

        let relaunched = model()
        #expect(relaunched.onboardingSpaceAnswers == [.videos, .duplicates])
        #expect(relaunched.onboardingReason == .iCloud)
    }

    /// Q2's Other keeps what was typed, trimmed, and nothing reads it yet.
    @Test func otherKeepsWhatWasTyped() {
        let vm = model()
        vm.answerReason(.other, detail: "  Clearing my mum's phone ")
        #expect(vm.onboardingReason == .other)
        #expect(model().onboardingReasonDetail == "Clearing my mum's phone")
        vm.answerReason(.mess)
        #expect(model().onboardingReasonDetail == nil, "Another answer drops the typed text")
    }

    /// Answering doesn't touch the deck: focusing the feed is a paid feature.
    @Test func answersDontChangeTheFeedFocus() {
        let vm = model()
        let focus = vm.feedFocus
        vm.toggleSpaceAnswer(.screenshots)
        vm.answerReason(.iPhoneStorage)
        #expect(vm.feedFocus == focus)
    }

    // MARK: Leave your Favorites out? (JUN-188)

    @Test func favoritesAreSkippedUntilTheUserSaysOtherwise() {
        let store = InMemoryProgressStore()
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), store: store,
                               entitlements: TestEntitlements(isUnlocked: false), defaults: defaults)
        #expect(vm.skipFavorites, "The toggle starts on")
        #expect(store.skipFavorites)
    }

    @Test func theFavoritesAnswerIsSettingsOwnSettingAndIsSaved() {
        let store = InMemoryProgressStore()
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), store: store,
                               entitlements: TestEntitlements(isUnlocked: false), defaults: defaults)
        vm.setSkipFavorites(false)
        #expect(!vm.skipFavorites)
        #expect(!store.skipFavorites, "Saved to the store as it's set, as Settings' toggle is")
        vm.setSkipFavorites(true)
        #expect(vm.skipFavorites)
        #expect(store.skipFavorites)
    }

    // MARK: Words built from the answers

    static let captions: [(Set<SpaceAnswer>, String)] = [
        ([], "To find similar shots and blurry ones, Bristle needs to see your whole library."),
        ([.notSure], "To find similar shots and blurry ones, Bristle needs to see your whole library."),
        ([.screenshots], "To find your screenshots, Bristle needs to see your whole library."),
        ([.videos, .screenshots], "To find your screenshots and videos, Bristle needs to see your whole library."),
        ([.duplicates, .videos, .screenshots],
         "To find your screenshots, videos and duplicates, Bristle needs to see your whole library."),
        // All four would be a long list; it reads as the question did (JUN-166).
        ([.blurry, .duplicates, .videos, .screenshots],
         "To find everything that's taking up space, Bristle needs to see your whole library."),
    ]

    @Test(arguments: captions)
    func theAccessCaptionNamesWhatWasPicked(picks: Set<SpaceAnswer>, caption: String) {
        #expect(OnboardingCopy.accessCaption(for: picks) == caption)
    }

    static let headlines: [(ReasonAnswer?, String)] = [
        (.iPhoneStorage, "Let's get your storage back."),
        (.iCloud, "Let's shrink your iCloud usage."),
        (.mess, "Let's clear the clutter."),
        (.newPhone, "Let's get you ready for your new phone."),
        (.other, "Let's see what we can clear."),
        (nil, "Let's see what we can clear."),
    ]

    @Test(arguments: headlines)
    func yourLibraryHeadlineFollowsTheReason(reason: ReasonAnswer?, headline: String) {
        #expect(OnboardingCopy.libraryHeadline(for: reason) == headline)
    }

    /// No copy promises the deck will start with what was picked.
    @Test func noCopyPromisesAFocusedDeck() {
        let all = SpaceAnswer.allCases.map(\.title) + [SpaceAnswer.allTitle] + ReasonAnswer.allCases.map(\.title)
            + ReasonAnswer.allCases.map { OnboardingCopy.libraryHeadline(for: $0) }
            + [OnboardingCopy.accessCaption(for: Set(SpaceAnswer.allCases.filter { $0 != .notSure }))]
        for line in all {
            #expect(!line.localizedCaseInsensitiveContains("start with"))
            #expect(!line.localizedCaseInsensitiveContains("we'll show"))
        }
    }

    // MARK: The step after photo access

    @Test func yourLibraryComesStraightAfterPhotoAccess() async {
        let library = FakeLibrary()
        library.needsPrompt = true
        let vm = model(library: library)
        await vm.start()
        await vm.start()
        #expect(vm.onboardingStep == .intro)
        await vm.advanceOnboarding()
        #expect(vm.onboardingStep == .library)
        #expect(vm.canGoBackInOnboarding)
        vm.goBackInOnboarding()
        #expect(vm.onboardingStep == .intro, "Back from Your library is the primer, shown granted")
    }
}
