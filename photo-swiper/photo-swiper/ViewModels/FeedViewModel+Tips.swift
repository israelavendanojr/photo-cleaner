import Foundation
import OSLog

/// First-time feature tips (JUN-168): the narrow intents views use to report what's happening, and what they
/// read to draw the tip. The state lives in `TipCoordinator`; which tip a moment shows is `TipScheduler`'s.
/// Tips are only ever considered in the feed, so onboarding never shows one.
extension FeedViewModel {
    /// The tip picked to show, if any. It's on screen once `isTipDisplayed`.
    var tip: TipScheduler.Pick? { tips.showing }

    /// The tip has been drawn, so a touch on the feed dismisses it.
    var isTipDisplayed: Bool { tips.isDisplayed }

    /// The words for `pick`, worded for how its feature stands.
    func tipText(_ pick: TipScheduler.Pick) -> String {
        TipCopy.text(for: pick.tip, access: pick.access, features: pick.features)
    }

    /// A new card is on top of the feed. Its kind may have a tip, as may its Share button and, while the deck is
    /// filtered, the sort pill.
    func tipCardArrived() {
        guard let card = currentCard else { return }
        let canShare = switch card {
        case .photo(let item), .video(let item): shareButton(for: item) != nil
        default: false
        }
        considerTip(.card(TipCardKind(card), canShare: canShare, isFiltered: feedFocus != nil))
    }

    /// Shows the tip `moment` calls for, if any is due. Only in the feed.
    func considerTip(_ moment: TipMoment, inside cover: TipCover? = nil) {
        guard phase == .feed else { return }
        tips.consider(moment, settings: tipTunables.settings, access: featureAccess, inside: cover)
    }

    /// The feed's full-screen viewer opened on `item`, or closed (nil). Opening it is what the full-screen tip
    /// teaches. Its own tip waits for the viewer to say what it offers (`tipViewerReady`); closing takes it away.
    func tipFullScreen(_ item: LibraryItem?) {
        tipViewerItemID = item?.id
        guard item != nil else { return tipCover(.preview, isUp: false) }
        tipFeatureUsed(.fullScreen)
        tipCover(.preview, isUp: true)
    }

    /// The viewer open on `itemID` has worked out what it offers, so its tip (trimming, Live Photo, swiping) can
    /// show inside it. Ignored once that viewer has closed or another has opened.
    func tipViewerReady(_ viewer: TipViewer, itemID: LibraryItem.ID) {
        guard tipViewerItemID == itemID else { return }
        considerTip(.viewer(viewer), inside: .preview)
    }

    /// The view drew `pick`, so it's seen and retired.
    func tipDisplayed(_ pick: TipScheduler.Pick) {
        guard tips.displayed(pick) else { return }
        // Analytics spot: tip shown.
        events.log(.tip(.shown, pick.tip))
        // A tip's name is the app's own wording, not anything of the user's.
        Logger.app(category: "tips").debug("Showing the \(pick.tip.rawValue, privacy: .public) tip")
    }

    /// The Library tab came up (true) or went. Top Categories has a tip there, drawn inside the tab. The tab's
    /// cover goes up first, whichever view hears of the change first, so a feed tip makes way rather than block it.
    func tipLibraryShown(_ isShown: Bool) {
        guard isShown else { return tips.leftInside(.otherTab) }
        tipCover(.otherTab, isUp: true)
        considerTip(.library, inside: .otherTab)
    }

    /// Settings' "Replay tutorial": every tip can show again. The practice deck itself is the view's, and
    /// records nothing.
    func replayTutorial() {
        tips.resetAll()
        analytics.log(.tutorialReplayed)
    }

    /// The feed went (caught up, or onboarding replayed). Its own covers went with it.
    func tipLeftFeed() {
        tips.leftFeed()
    }

    /// A tap or drag anywhere on the feed while a tip is up.
    func tipDismissed() {
        // Analytics spot: tip dismissed.
        if let tip = tips.dismiss() { events.log(.tip(.dismissed, tip)) }
    }

    /// A sort was picked from the sort menu. While the deck is filtered and the sort is unlocked, that's what
    /// the sort-on-filter tip teaches, so it retires (JUN-195).
    func tipSortPicked() {
        guard feedFocus != nil, featureAccess(.feedSort) == .unlocked else { return }
        tipFeatureUsed(.sortOnFilter)
    }

    /// The feature behind `tip` was used, so its tip retires, shown or not.
    func tipFeatureUsed(_ tip: FeatureTip) {
        // Analytics spot: feature used, the first time.
        if tips.featureUsed(tip) { events.log(.tip(.featureUsed, tip)) }
    }

    /// A paywall, menu, sheet, viewer or other tab came up over the feed, or went. Nothing shows meanwhile.
    /// Picking a filter or sort deals the new top card while its menu is still up, so its tip is asked for again
    /// once the menu goes (JUN-195): that's when the sort-on-filter tip can point at the sort pill.
    func tipCover(_ cover: TipCover, isUp: Bool) {
        if isUp, let tip = tips.showing?.tip { events.log(.tip(.dismissed, tip)) }
        tips.cover(cover, isUp: isUp)
        if cover == .menu, !isUp { tipCardArrived() }
    }
}
