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
    private(set) var history: TipHistory
    /// False turns tips off altogether: debug's `-tips NO`, which UI tests pass so tips never land on them.
    let isEnabled: Bool
    private var covers: Set<TipCover> = []
    @ObservationIgnored private let defaults: UserDefaults

    static let historyKey = "tips.history"

    init(defaults: UserDefaults, isEnabled: Bool) {
        self.defaults = defaults
        self.isEnabled = isEnabled
        history = defaults.data(forKey: Self.historyKey)
            .flatMap { try? JSONDecoder().decode(TipHistory.self, from: $0) } ?? TipHistory()
    }

    /// Something's covering the feed, or has gone. A tip showing when a cover comes up goes with it.
    func cover(_ cover: TipCover, isUp: Bool) {
        if isUp {
            covers.insert(cover)
            showing = nil
        } else {
            covers.remove(cover)
        }
    }

    /// Shows the tip `moment` calls for, if any. Retired as it shows: a tip seen once never comes back.
    /// Returns what it showed, for analytics.
    @discardableResult
    func consider(_ moment: TipMoment, settings: TipSettings, access: (TierFeature) -> FeatureAccess) -> FeatureTip? {
        guard isEnabled, covers.isEmpty, showing == nil,
              let pick = TipScheduler.tip(for: moment, history: history, settings: settings, access: access) else {
            return nil
        }
        showing = pick
        history.retired.insert(pick.tip)
        history.lastTipAt = history.swipeCount
        save()
        return pick.tip
    }

    /// A swipe went through in the real deck. Any tip showing goes.
    func swiped() {
        showing = nil
        history.swipeCount += 1
        save()
    }

    /// The feature was used, so its tip retires whether or not it was ever shown, and goes if it's showing.
    /// True the first time, for counting first uses.
    @discardableResult
    func featureUsed(_ tip: FeatureTip) -> Bool {
        if showing?.tip == tip { showing = nil }
        history.retired.insert(tip)
        let isFirst = history.used.insert(tip).inserted
        if isFirst { save() }
        return isFirst
    }

    /// A tap or drag anywhere. Returns the tip that went, if one was showing.
    @discardableResult
    func dismiss() -> FeatureTip? {
        defer { showing = nil }
        return showing?.tip
    }

    /// Settings' "Replay tutorial" (JUN-168 PR C): every tip can show again.
    func resetAll() {
        showing = nil
        history = TipHistory()
        defaults.removeObject(forKey: Self.historyKey)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        defaults.set(data, forKey: Self.historyKey)
    }
}
