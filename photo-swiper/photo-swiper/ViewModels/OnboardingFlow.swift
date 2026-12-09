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
    /// Onboarding will offer reminders after "Your library". Settled at launch, and re-checked when
    /// "Your library" is left.
    private(set) var offersReminderStep = false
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

    /// Onboarding will end on the unlock offer.
    func offersUpsellStep(isUnlocked: Bool) -> Bool { !isUnlocked || isReplayingOnboarding }

    /// Onboarding is opening at launch.
    func enter() {
        // Only Developer mode's "Reset onboarding" (or debug builds' `-resetOnboarding`) sets it.
        isReplayingOnboarding = defaults.bool(forKey: DefaultsKey.debugShowOnboarding)
    }

    /// Works out whether reminders will be offered after "Your library".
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
    func accessGranted() {
        isOnboardingAccessGranted = true
        holdsOnboarding = true
    }

    /// Moves onboarding past photo access to the next step that applies. True when none is left and it should finish.
    /// "Your library" always comes first, then reminders where they apply, then practice, then the offer where
    /// it applies. The optional steps are checked as they're reached, so e.g. a restore that lands meanwhile
    /// skips the offer.
    func advance(isUnlocked: () -> Bool) async -> Bool {
        switch onboardingStep {
        case .intro:
            onboardingStep = .library
            return false
        case .library:
            // Once offered it stays, so coming back through after answering iOS still shows it.
            if !offersReminderStep { offersReminderStep = await reminderStepApplies() }
            onboardingStep = offersReminderStep ? .notifications : .practice
            return false
        case .notifications:
            onboardingStep = .practice
            return false
        case .practice:
            guard offersUpsellStep(isUnlocked: isUnlocked()) else { return true }
            onboardingStep = .upsell
            return false
        case .upsell:
            return true
        }
    }

    /// There's a step after photo access to go back from. `FeedViewModel` adds the phase and purchase checks.
    var canGoBack: Bool { holdsOnboarding && onboardingStep != .intro }

    /// Back one step after photo access: the offer to practice; practice to reminders where they were shown,
    /// otherwise to "Your library"; reminders to "Your library", and "Your library" to the primer.
    func goBack() {
        switch onboardingStep {
        case .upsell: onboardingStep = .practice
        case .practice: onboardingStep = offersReminderStep ? .notifications : .library
        case .notifications: onboardingStep = .library
        case .library, .intro: onboardingStep = .intro
        }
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
