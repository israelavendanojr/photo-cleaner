import Foundation
import Observation

/// Free tries of locked features (JUN-167): how many are left today, spending one when a tried edit is committed,
/// and giving it back on undo. Owns the saved `TrialUses` and reads the limits from `TrialTunables`. Whether a commit
/// needs a try at all is `TrialGate`'s, asked by `FeedViewModel`; nothing here knows about plans or cards.
@Observable
@MainActor
final class FreeTrials {
    /// A spend, as undo needs to give it back: the features and the local day they were spent on.
    struct Spend: Equatable {
        let features: [TierFeature]
        let day: String
    }

    private(set) var uses: TrialUses
    let tunables: TrialTunables
    @ObservationIgnored private let store: any TrialUsesStoring
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar

    init(store: any TrialUsesStoring, tunables: TrialTunables, calendar: Calendar, now: @escaping () -> Date) {
        self.store = store
        self.tunables = tunables
        self.calendar = calendar
        self.now = now
        uses = store.load() ?? TrialUses(now: now(), calendar: calendar)
    }

    /// Free tries of `feature` left today. Reads past midnight without saving: the next spend settles it.
    func remaining(_ feature: TierFeature) -> Int {
        var today = uses
        today.settle(at: now(), calendar: calendar)
        return today.remaining(feature, perDay: tunables.limits.usesPerDay(feature))
    }

    /// Spends one try of each of `features`, saved before returning. Nil when there's nothing to spend. A feature
    /// with no try left is skipped (the caller admitted it a moment ago, so that doesn't happen).
    func spend(_ features: [TierFeature]) -> Spend? {
        guard !features.isEmpty else { return nil }
        let at = now()
        let spent = features.filter { uses.spend($0, perDay: tunables.limits.usesPerDay($0), at: at, calendar: calendar) }
        store.save(uses)
        return spent.isEmpty ? nil : Spend(features: spent, day: uses.day)
    }

    /// Gives back an undone spend, if it's still the day it was spent on.
    func refund(_ spend: Spend) {
        let at = now()
        for feature in spend.features {
            uses.refund(feature, spentOn: spend.day, at: at, calendar: calendar)
        }
        store.save(uses)
    }

    /// Forgets every try spent (Admin Tools' "Reset free trials").
    func reset() {
        store.clear()
        uses = TrialUses(now: now(), calendar: calendar)
    }
}
