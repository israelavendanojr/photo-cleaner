import Foundation
import Observation

/// Where first-launch onboarding is, and whether it holds the screen while the first deck is dealt
/// underneath. `FeedViewModel` owns it and keeps `phase`: it asks `route(_:)` before entering a deck
/// phase, and applies what `finish()` hands back.
@Observable
@MainActor
final class OnboardingFlow {

    /// Photo access was granted from onboarding. The primer can't be left backward from here.
    private(set) var isOnboardingAccessGranted = false
    private(set) var onboardingStep = OnboardingStep.intro
    /// Reminders can be offered at the end of onboarding, to a user carrying on free
    /// (`showsReminderStep(isUnlocked:)`). Settled at launch, and re-checked when practice is left.
    private(set) var offersReminderStep = false
    /// How many Favorites the user has shared with the app, counted as access is granted. Only decides
    /// whether the Favorites step shows, and its words; never stored.
    private(set) var favoriteCount = 0
    /// The Favorites step has been left forward, so its answer now applies to the first page.
    private(set) var hasLeftFavorites = false
    /// Onboarding stays up after access is granted until its last step, while the deck is dealt underneath.
    private(set) var holdsOnboarding = false
    /// Where the deck stands while onboarding holds the screen. Becomes `phase` when onboarding finishes.
    private(set) var heldPhase: FeedPhase?
    /// Debug builds: this onboarding is a replay, so every step shows whatever was decided before.
    private var isReplayingOnboarding = false
    /// What's taking up space, as answered (JUN-159). Saved on the phone.
    private(set) var spaceAnswers: Set<SpaceAnswer>
    /// What brings the user here, as answered, and any words typed for "Other". Saved on the phone.
    private(set) var reason: ReasonAnswer?
    private(set) var reasonDetail: String?
    /// Onboarding's practice deck has been done (JUN-164). Saved on the phone.
    private(set) var hasFinishedPractice: Bool

    /// Holds whether onboarding is done.
    private let defaults: UserDefaults
    /// Nil where reminders can't be offered (tests, previews).
    private let notifier: RefillNotifier?
    private let library: any PhotoLibraryProviding

    init(defaults: UserDefaults, notifier: RefillNotifier?, library: any PhotoLibraryProviding) {
        self.defaults = defaults
        self.notifier = notifier
        self.library = library
        let saved = defaults.stringArray(forKey: DefaultsKey.onboardingSpaceAnswers) ?? []
        spaceAnswers = Set(saved.compactMap(SpaceAnswer.init(rawValue:)))
        reason = defaults.string(forKey: DefaultsKey.onboardingReason).flatMap(ReasonAnswer.init(rawValue:))
        reasonDetail = defaults.string(forKey: DefaultsKey.onboardingReasonDetail)
        hasFinishedPractice = defaults.bool(forKey: DefaultsKey.hasFinishedPractice)
    }

    /// The practice deck's last step is done. Saved at once, so leaving before Continue still counts.
    func finishPractice() {
        hasFinishedPractice = true
        defaults.set(true, forKey: DefaultsKey.hasFinishedPractice)
    }

    /// Picks or unpicks one answer to "What's taking up space?" and saves the picks.
    func toggleSpaceAnswer(_ answer: SpaceAnswer) {
        saveSpaceAnswers(SpaceAnswer.toggling(answer, in: spaceAnswers))
    }

    /// "All of the above" was tapped: picks all four specific answers, or clears them if they're all
    /// picked. Saved as those answers, so nothing new is written.
    func toggleAllSpaceAnswers() {
        saveSpaceAnswers(SpaceAnswer.togglingAll(in: spaceAnswers))
    }

    private func saveSpaceAnswers(_ picks: Set<SpaceAnswer>) {
        spaceAnswers = picks
        defaults.set(SpaceAnswer.allCases.filter { picks.contains($0) }.map(\.rawValue),
                     forKey: DefaultsKey.onboardingSpaceAnswers)
    }

    /// Saves the answer to "What brings you here?", with the words typed for "Other" (trimmed; dropped
    /// for any other answer). Nothing reads the words yet, and they never leave the phone.
    func answerReason(_ answer: ReasonAnswer, detail: String? = nil) {
        reason = answer
        let trimmed = detail?.trimmingCharacters(in: .whitespacesAndNewlines)
        reasonDetail = answer == .other && trimmed?.isEmpty == false ? trimmed : nil
        defaults.set(answer.rawValue, forKey: DefaultsKey.onboardingReason)
        if let reasonDetail {
            defaults.set(reasonDetail, forKey: DefaultsKey.onboardingReasonDetail)
        } else {
            defaults.removeObject(forKey: DefaultsKey.onboardingReasonDetail)
        }
    }

    /// Only before the user has been asked for photo access, unless a debug reset asked for it again.
    var needsOnboarding: Bool {
        guard !defaults.bool(forKey: DefaultsKey.hasOnboarded) else { return false }
        // Set only by Developer mode's "Reset onboarding" (or debug builds' `-resetOnboarding`). Read
        // without asking Developer mode, whose environment check may not have answered this early.
        if defaults.bool(forKey: DefaultsKey.debugShowOnboarding) { return true }
        return library.needsAccessPrompt()
    }

    /// Onboarding will show the unlock offer.
    func offersUpsellStep(isUnlocked: Bool) -> Bool { !isUnlocked || isReplayingOnboarding }

    /// Onboarding asks about Favorites only when there are some to leave out. A debug replay always asks.
    var offersFavoritesStep: Bool { favoriteCount > 0 || isReplayingOnboarding }

    /// Reminders come last, after the offer, and only for a user carrying on free: an unlocked user has no
    /// refill to be reminded of. A debug replay shows them regardless.
    func showsReminderStep(isUnlocked: Bool) -> Bool {
        offersReminderStep && offersUpsellStep(isUnlocked: isUnlocked) && (!isUnlocked || isReplayingOnboarding)
    }

    /// Onboarding is opening at launch.
    func enter() {
        // Only Developer mode's "Reset onboarding" (or debug builds' `-resetOnboarding`) sets it.
        isReplayingOnboarding = defaults.bool(forKey: DefaultsKey.debugShowOnboarding)
    }

    /// Works out whether reminders can be offered at the end of onboarding.
    func settleReminderOffer() async {
        offersReminderStep = await reminderStepApplies()
    }

    /// Onboarding's Allow button was tapped.
    func markOnboarded() {
        // Written before access is asked for, so a relaunch from any later step opens the feed.
        defaults.set(true, forKey: DefaultsKey.hasOnboarded)
        defaults.removeObject(forKey: DefaultsKey.debugShowOnboarding)
    }

    /// Photo access was granted from onboarding, which now holds the screen until its last step.
    /// - Parameter favoriteCount: How many Favorites the user has shared with the app.
    func accessGranted(favoriteCount: Int = 0) {
        self.favoriteCount = favoriteCount
        isOnboardingAccessGranted = true
        holdsOnboarding = true
    }

    /// Moves onboarding past photo access to the next step that applies. True when none is left and it should finish.
    /// Favorites where there are some, then "Your library" and practice, always; then the offer where it applies,
    /// then reminders where they apply to a user carrying on free. The optional steps are checked as they're
    /// reached, so a purchase or restore at the offer finishes without reminders.
    func advance(isUnlocked: () -> Bool) async -> Bool {
        switch onboardingStep {
        case .intro:
            onboardingStep = offersFavoritesStep ? .favorites : .library
            return false
        case .favorites:
            hasLeftFavorites = true
            onboardingStep = .library
            return false
        case .library:
            onboardingStep = .practice
            return false
        case .practice:
            guard offersUpsellStep(isUnlocked: isUnlocked()) else { return true }
            // Once offered it stays, so coming back through after answering iOS still shows it.
            if !offersReminderStep { offersReminderStep = await reminderStepApplies() }
            // Back may have been tapped while iOS was asked.
            guard onboardingStep == .practice else { return false }
            onboardingStep = .upsell
            return false
        case .upsell:
            guard showsReminderStep(isUnlocked: isUnlocked()) else { return true }
            onboardingStep = .notifications
            return false
        case .notifications:
            return true
        }
    }

    /// There's a step after photo access to go back from. `FeedViewModel` adds the phase and purchase checks.
    var canGoBack: Bool { holdsOnboarding && onboardingStep != .intro }

    /// Back one step after photo access: reminders to the offer, the offer to practice, practice to
    /// "Your library", "Your library" to Favorites where they were asked about, and on to the primer.
    func goBack() {
        switch onboardingStep {
        case .notifications: onboardingStep = .upsell
        case .upsell: onboardingStep = .practice
        case .practice: onboardingStep = .library
        case .library: onboardingStep = offersFavoritesStep ? .favorites : .intro
        case .favorites, .intro: onboardingStep = .intro
        }
    }

    /// Lets go of the deck's held phase while the first page is dealt again, so the feed can't open on the
    /// old one; the new page's `route(_:)` holds it again, or passes it through if onboarding has finished.
    func discardHeldPhase() {
        heldPhase = nil
    }

    /// Lets the feed replace onboarding. Returns the deck's held phase to apply, or nil if the first
    /// deck is still being built, in which case `route(_:)` passes it straight through once it's ready.
    func finish() -> FeedPhase? {
        guard holdsOnboarding else { return nil }
        holdsOnboarding = false
        isReplayingOnboarding = false
        guard let held = heldPhase else { return nil }
        heldPhase = nil
        return held
    }

    /// Holds the deck's next phase while onboarding is still up. Otherwise returns it, for `phase`.
    func route(_ next: FeedPhase) -> FeedPhase? {
        guard holdsOnboarding else { return next }
        heldPhase = next
        return nil
    }

    /// Reminders can be offered and the system hasn't asked yet, since iOS only asks once.
    /// A debug replay offers them regardless.
    private func reminderStepApplies() async -> Bool {
        guard let notifier else { return false }
        return isReplayingOnboarding ? true : await notifier.canAsk()
    }
}
