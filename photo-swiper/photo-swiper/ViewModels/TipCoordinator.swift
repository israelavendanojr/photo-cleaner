import Foundation
import Observation

/// Something on screen that a tip mustn't show over: a paywall, a menu, a sheet, a full-screen viewer,
/// another tab. While any is up, no tip shows, and one that's showing goes.
enum TipCover: Hashable, Sendable {
    /// A locked feature's paywall, the swipe wall, and the unlock offered after a delete.
    case paywall, wall, upsell
    /// The pile's sheet, and the pile-full alert.
    case pile, pileFullAlert
    /// The filter or sort menu.
    case menu
    /// A bundle's one-by-one review, and the full-screen viewers.
    case review, preview
    /// The Library or Admin tab is up instead of the feed.
    case otherTab
    /// An alert over everything, such as saved progress that couldn't be opened.
    case alert
    /// Settings, over the Library tab.
    case settings
}

/// First-time feature tips (JUN-168): which one is showing, and what's been shown, used and swiped since.
/// `FeedViewModel` owns it, tells it what happens, and asks `TipScheduler` (pure) what to show; views only read
/// `showing` through the view model. One tip at a time, never during onboarding (the view model only reports
/// moments in the feed) and never over a cover. Doesn't call any other collaborator.
@Observable
@MainActor
final class TipCoordinator {
    /// The tip on screen, and how its feature stands, for its words.
    private(set) var showing: TipScheduler.Pick?
    /// `showing` has been drawn. Until then it's only picked: a touch, a cover or a swipe drops it without
    /// retiring it, so a tip is never used up unseen.
    private(set) var isDisplayed = false
    /// The cover `showing` was picked to show inside (a full-screen viewer, the Library tab). It goes with that
    /// cover, and that cover coming up doesn't drop it.
    private var showingInside: TipCover?
    private(set) var history: TipHistory
    /// A tip Admin Tools raised (JUN-191), waiting for its next moment. It shows then whatever the spacing, its
    /// swipe wait, or whether it was seen. Kept in memory only, one at a time: a new raise replaces it.
    private(set) var raised: FeatureTip?
    /// False turns tips off altogether: debug's `-tips NO`, which UI tests pass so tips never land on them.
    let isEnabled: Bool
    private var covers: Set<TipCover> = []
    /// A tip picked but waiting for a pause in swiping (JUN-195). A swipe drops it unretired.
    private var pending: TipScheduler.Pick?
    @ObservationIgnored private var pauseTask: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults
    /// How the pause waits. Tests pass one they end by hand, so nothing sleeps.
    @ObservationIgnored private let sleep: @Sendable (Duration) async -> Void

    static let historyKey = "tips.history"
    /// Covers that live inside the tabs' own views (the feed's, and Settings over the Library), which go when the
    /// tabs do.
    private static let feedCovers: Set<TipCover> = [.review, .preview, .menu, .pileFullAlert, .settings]

    init(defaults: UserDefaults, isEnabled: Bool,
         sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
        self.defaults = defaults
        self.isEnabled = isEnabled
        self.sleep = sleep
        history = defaults.data(forKey: Self.historyKey)
            .flatMap { try? JSONDecoder().decode(TipHistory.self, from: $0) } ?? TipHistory()
    }

    /// Something's covering the feed, or has gone. A tip showing when a cover comes up goes with it.
    func cover(_ cover: TipCover, isUp: Bool) {
        if isUp {
            covers.insert(cover)
            if showingInside != cover { clear() }
        } else {
            covers.remove(cover)
            // A tip shown inside it, or one picked but not yet drawn, goes with it.
            if showingInside == cover || !isDisplayed { clear() }
        }
    }

    /// The feed went (caught up, or back to onboarding), taking its own sheets and menus with it without
    /// saying so. Their covers go too, or tips would stay off for the rest of the launch.
    func leftFeed() {
        clear()
        covers.subtract(Self.feedCovers)
    }

    /// The place a tip was shown inside has gone (the Library tab, left for another), so its tip goes too.
    func leftInside(_ cover: TipCover) {
        if showingInside == cover { clear() }
    }

    /// Picks the tip `moment` calls for, if any. It isn't seen until the view draws it (`displayed`). `inside` is
    /// the cover the tip is drawn in (a full-screen viewer's tips show in the viewer), which doesn't hold it back.
    ///
    /// A feed tip then waits for `pauseMilliseconds` without a swipe before it shows (JUN-195), so it never lands
    /// mid-swipe. Tips that skip spacing, tips inside a cover, and a raised tip show at once.
    @discardableResult
    func consider(_ moment: TipMoment, settings: TipSettings, access: (TierFeature) -> FeatureAccess,
                  inside: TipCover? = nil) -> FeatureTip? {
        guard isEnabled, covers.subtracting([inside].compactMap { $0 }).isEmpty, showing == nil, pending == nil,
              let pick = TipScheduler.tip(for: moment, history: history, settings: settings, raised: raised,
                                          access: access) else {
            return nil
        }
        let waits = settings.pauseMilliseconds > 0 && inside == nil && !pick.tip.skipsSpacing && pick.tip != raised
        if waits {
            hold(pick, for: .milliseconds(settings.pauseMilliseconds))
        } else {
            show(pick, inside: inside)
        }
        return pick.tip
    }

    private func show(_ pick: TipScheduler.Pick, inside: TipCover?) {
        showing = pick
        showingInside = inside
        isDisplayed = false
    }

    /// Shows `pick` once `pause` passes, unless a swipe, a cover or anything else clears it first.
    private func hold(_ pick: TipScheduler.Pick, for pause: Duration) {
        pending = pick
        pauseTask = Task { [weak self, sleep] in
            await sleep(pause)
            guard !Task.isCancelled, let self, pending == pick, covers.isEmpty else { return }
            pending = nil
            pauseTask = nil
            show(pick, inside: nil)
        }
    }

    /// The view drew `pick`. Now it's seen: retired, so it never comes back, and the spacing starts from here.
    /// True the first time, for counting what was shown.
    @discardableResult
    func displayed(_ pick: TipScheduler.Pick) -> Bool {
        guard showing == pick, !isDisplayed else { return false }
        isDisplayed = true
        if pick.tip == raised {
            raised = nil
        } else if history.retired.contains(pick.tip) {
            // Shown before and never used: this is the one time it comes back.
            history.reminded.insert(pick.tip)
            history.lastReminderAt = history.swipeCount
        }
        history.shownAt[pick.tip] = history.swipeCount
        history.retired.insert(pick.tip)
        history.lastTipAt = history.swipeCount
        save()
        return true
    }

    /// A swipe went through in the real deck. Any tip showing goes.
    func swiped() {
        clear()
        history.swipeCount += 1
        save()
    }

    /// The feature was used, so its tip retires whether or not it was ever shown, and goes if it's showing.
    /// True the first time, for counting first uses.
    @discardableResult
    func featureUsed(_ tip: FeatureTip) -> Bool {
        if showing?.tip == tip { clear() }
        history.retired.insert(tip)
        let isFirst = history.used.insert(tip).inserted
        if isFirst { save() }
        return isFirst
    }

    /// A tap or drag anywhere. Returns the tip that went, if one was on screen.
    @discardableResult
    func dismiss() -> FeatureTip? {
        defer { clear() }
        return isDisplayed ? showing?.tip : nil
    }

    /// Admin Tools' Raise (JUN-191): `tip` shows at its next moment, replacing any tip raised before.
    func raise(_ tip: FeatureTip) {
        raised = tip
    }

    /// Admin Tools' cancel: the raised tip stops waiting.
    func cancelRaise() {
        raised = nil
    }

    /// Settings' "Replay tutorial" (JUN-168 PR C): every tip can show again.
    func resetAll() {
        clear()
        history = TipHistory()
        defaults.removeObject(forKey: Self.historyKey)
    }

    private func clear() {
        pending = nil
        pauseTask?.cancel()
        pauseTask = nil
        showing = nil
        showingInside = nil
        isDisplayed = false
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        defaults.set(data, forKey: Self.historyKey)
    }
}
