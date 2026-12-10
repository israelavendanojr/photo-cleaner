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

    // MARK: Once per install

    /// Sends `event` only if `key` was never set, then sets it.
    func once(_ key: String, _ event: ProductEvent) {
        guard !defaults.bool(forKey: key) else { return }
        defaults.set(true, forKey: key)
        events.log(event)
    }

    // MARK: Paywall

    func paywallShown(_ source: PaywallSource, feature: TierFeature?) {
        paywallSource = source
        events.log(.paywallShown(source, feature: feature))
    }

    func paywallClosed(_ source: PaywallSource, unlocked: Bool) {
        if paywallSource == source { paywallSource = nil }
        if !unlocked { events.log(.paywallDismissed(source)) }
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
