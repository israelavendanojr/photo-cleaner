import Foundation

/// The bookkeeping product analytics needs between events (JUN-151): which onboarding pages were seen, when
/// onboarding began, which paywall is up, the once-per-install events, the super properties last registered,
/// and the user's "Share usage data" choice. Owned by `FeedViewModel`, which calls it from its intents; it
/// only ever talks to the logger, never to another collaborator, and holds nothing about any photo.
@MainActor
final class ProductAnalytics {
    let events: any ProductEventLogging
    private let defaults: UserDefaults
    private let now: () -> Date
    private var seenSteps: Set<OnboardingStepValue> = []
    private var onboardingStartedAt: Date?
    private var registered: SuperProperties?
    /// The photo access last seen, so only a changed answer is reported.
    private var lastAccess: PhotoAccessValue?
    /// Onboarding's offer has been counted; going back and forward to it doesn't count it again.
    private var hasShownOnboardingPaywall = false
    /// The paywall up now, so a purchase made on it says where it came from.
    private(set) var paywallSource: PaywallSource?

    init(events: any ProductEventLogging, defaults: UserDefaults, now: @escaping () -> Date) {
        self.events = events
        self.defaults = defaults
        self.now = now
        events.setSharing(sharesUsage)
    }

    func log(_ event: ProductEvent) {
        events.log(event)
    }

    // MARK: Onboarding

    /// An onboarding page came up. The answers to the page before go with the first time the next one shows,
    /// which is when the user pressed Continue: the reason as "What's taking up space?" comes up, the space
    /// answers as photo access does. Coming back to a page sends only the view, marked `replay`.
    func viewedOnboardingStep(_ step: OnboardingStepValue, reason: ReasonAnswer?, space: Set<SpaceAnswer>) {
        if onboardingStartedAt == nil { onboardingStartedAt = now() }
        let replay = seenSteps.contains(step)
        events.log(.onboardingStepViewed(step, replay: replay))
        guard !replay else { return }
        seenSteps.insert(step)
        switch step {
        case .space:
            if let reason { events.log(.onboardingReasonAnswered(reason)) }
        case .access:
            if !space.isEmpty { events.log(.onboardingSpaceAnswered(space.sorted { $0.rawValue < $1.rawValue })) }
        default:
            break
        }
    }

    func completedOnboarding() {
        let seconds = onboardingStartedAt.map { max(0, Int(now().timeIntervalSince($0))) } ?? 0
        events.log(.onboardingCompleted(upsellShown: seenSteps.contains(.upsell), seconds: seconds))
    }

    // MARK: Access

    /// Photo access as `requestAccess` read it. Reported only when it's an answer (onboarding's Allow, or the
    /// no-access screen coming back) that differs from the last access seen, so a return to the no-access screen
    /// that changed nothing, such as closing Control Center, isn't counted again.
    func accessRead(_ access: PhotoAccessValue, isAnswer: Bool) {
        defer { lastAccess = access }
        guard isAnswer, access != lastAccess else { return }
        events.log(.photoAccessResult(access))
    }

    // MARK: Once per install

    /// Sends `event` the first time this install reaches `key`, if `isFirst` says it really is the first time:
    /// a user who swiped or cleared before analytics existed has the key set without sending anything. The key is
    /// set whether or not anything is sent, even while sharing is off, so it's never sent late.
    func once(_ key: String, isFirst: () -> Bool, _ event: ProductEvent) {
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        if isFirst() { events.log(event) }
    }

    // MARK: Paywall

    /// A paywall came up. Onboarding's offer is a page that can be gone back to, so it's counted once per
    /// onboarding, and never as dismissed: `onboarding_completed` says it was shown, and a purchase says it worked.
    func paywallShown(_ source: PaywallSource, feature: TierFeature?) {
        paywallSource = source
        if source == .onboarding {
            guard !hasShownOnboardingPaywall else { return }
            hasShownOnboardingPaywall = true
        }
        events.log(.paywallShown(source, feature: feature))
    }

    func paywallClosed(_ source: PaywallSource, unlocked: Bool) {
        if paywallSource == source { paywallSource = nil }
        if !unlocked, source != .onboarding { events.log(.paywallDismissed(source)) }
    }

    // MARK: Swiping

    /// This stretch of swiping, sent as one `feed_session_ended` when it ends.
    private var tally = SwipeTally()

    func swiped(_ direction: SwipeDirection, on kind: CardKind) { tally.decided(direction, on: kind, at: now()) }
    func undid() { tally.undid(at: now()) }
    func refusedSwipe() { tally.refusedSwipe(at: now()) }

    /// Ends the stretch of swiping, sending its summary if anything happened in it.
    func endFeedSession(_ reason: FeedSessionEnd, focus: FocusTarget?, sort: FeedSort) {
        guard let summary = tally.end(reason, focus: focus, sort: sort, at: now()) else { return }
        events.log(.feedSessionEnded(summary))
    }

    // MARK: Reminders

    /// A refill reminder with notification id `id` was tapped. Its line is the last one its kind scheduled
    /// (`DefaultsKey.refillReminderLastLines`): each kind has only one reminder pending at a time, so that's the
    /// one that showed. Admin Tools' test copies aren't counted.
    func reminderOpened(id: String) {
        guard let kind = ReminderKindValue(id: id) else { return }
        let lines = defaults.dictionary(forKey: DefaultsKey.refillReminderLastLines) as? [String: Int]
        events.log(.reminderOpened(kind, line: lines?[id]))
    }

    // MARK: Super properties and sharing

    /// Registers `properties` with the logger, unless they're what it already has.
    func register(_ properties: SuperProperties) {
        guard properties != registered else { return }
        registered = properties
        events.register(properties)
    }

    /// Photo access was answered in onboarding, once ever.
    var isOnboarded: Bool { defaults.bool(forKey: DefaultsKey.hasOnboarded) }

    /// Settings' "Share usage data". On unless the user turned it off.
    var sharesUsage: Bool {
        defaults.object(forKey: DefaultsKey.shareUsage) as? Bool ?? true
    }

    func setSharesUsage(_ isOn: Bool) {
        defaults.set(isOn, forKey: DefaultsKey.shareUsage)
        events.setSharing(isOn)
    }
}
