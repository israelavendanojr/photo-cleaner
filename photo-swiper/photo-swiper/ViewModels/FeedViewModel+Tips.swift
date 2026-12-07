import Foundation
import OSLog

/// First-time feature tips (JUN-168): the narrow intents views use to report what's happening, and what they
/// read to draw the tip. The state lives in `TipCoordinator`; which tip a moment shows is `TipScheduler`'s.
/// Tips are only ever considered in the feed, so onboarding never shows one.
extension FeedViewModel {
    /// The tip on screen, if any.
    var tip: TipScheduler.Pick? { tips.showing }

    /// The words for `pick`, worded for how its feature stands.
    func tipText(_ pick: TipScheduler.Pick) -> String {
        TipCopy.text(for: pick.tip, access: pick.access)
    }

    /// A new card is on top of the feed. Its kind may have a tip.
    func tipCardArrived() {
        guard let card = currentCard else { return }
        considerTip(.card(TipCardKind(card)))
    }

    /// Shows the tip `moment` calls for, if any is due. Only in the feed.
    func considerTip(_ moment: TipMoment) {
        guard phase == .feed else { return }
        if let shown = tips.consider(moment, settings: tipTunables.settings, access: featureAccess) {
            // Analytics spot: tip shown.
            events.log(.tip(.shown, shown))
            // A tip's name is the app's own wording, not anything of the user's.
            Logger.app(category: "tips").debug("Showing the \(shown.rawValue, privacy: .public) tip")
        }
    }

    /// A tap or drag anywhere on the feed while a tip is up.
    func tipDismissed() {
        // Analytics spot: tip dismissed.
        if let tip = tips.dismiss() { events.log(.tip(.dismissed, tip)) }
    }

    /// The feature behind `tip` was used, so its tip retires, shown or not.
    func tipFeatureUsed(_ tip: FeatureTip) {
        // Analytics spot: feature used, the first time.
        if tips.featureUsed(tip) { events.log(.tip(.featureUsed, tip)) }
    }

    /// A paywall, menu, sheet, viewer or other tab came up over the feed, or went. Nothing shows meanwhile.
    func tipCover(_ cover: TipCover, isUp: Bool) {
        if isUp, let tip = tips.showing?.tip { events.log(.tip(.dismissed, tip)) }
        tips.cover(cover, isUp: isUp)
    }
}
