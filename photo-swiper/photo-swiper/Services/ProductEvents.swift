import Foundation

/// Moments worth counting once the app has product analytics (PostHog is planned, not built). Until then
/// they're named here and go nowhere: the only logger is `NoProductEvents`, which drops them, and nothing in
/// the app sends anything off the phone. A real logger replaces it in one place, `FeedViewModel`'s `events`.
enum ProductEvent: Equatable, Sendable {
    /// Onboarding's practice deck (JUN-164).
    case practice(PracticeEvent)
    /// First-time feature tips (JUN-168).
    case tip(TipEvent, FeatureTip)
}

/// What happened to a tip.
enum TipEvent: Equatable, Sendable {
    case shown
    /// Tapped or swiped away, or covered.
    case dismissed
    /// The feature was used, whether or not its tip ever showed.
    case featureUsed
}

/// How far someone got through onboarding's practice.
enum PracticeEvent: Equatable, Sendable {
    case started
    /// A card did what it asked for.
    case stepDone(PracticeDeck.Step)
    case finished
    /// The practice page was left before finishing (Back, or the app closed), and on which card.
    case left(PracticeDeck.Step)
}

/// Where product events go.
protocol ProductEventLogging: Sendable {
    func log(_ event: ProductEvent)
}

/// Drops every event. The app's only logger until analytics exist.
struct NoProductEvents: ProductEventLogging {
    func log(_: ProductEvent) {}
}
