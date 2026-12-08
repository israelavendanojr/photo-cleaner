import Foundation

/// Free tries of a locked feature (JUN-167): a few uses a day of the video trimmer, compression and Live Photo
/// flatten before they ask for the unlock. This counts the uses spent on the current local day.
///
/// Pure and clock-free, like `SwipeAllowance`: the time and the calendar (with its time zone) come in, so tests pin
/// them. A new local day starts the count again at midnight. The count only ever moves forward a day: a clock set
/// back, or a flight to an earlier time zone, never starts a fresh day or gives uses back. How many uses a day
/// each feature gets is `TrialLimits`; whether a use is needed at all is the caller's (only while locked).
/// As with `SwipeAllowance`, a clock once set far ahead keeps that day's count until real time catches up: there's
/// no telling a clock put right from one set back on purpose.
struct TrialUses: Codable, Equatable, Sendable {
    /// The local day the count is for, "yyyy-MM-dd", so days compare in order as strings.
    private(set) var day: String
    /// Uses spent on `day`, by `TierFeature` raw value. Missing is none.
    private(set) var used: [String: Int]
    /// The latest time seen. A clock set back before it changes nothing.
    private(set) var lastSeen: Date

    /// Nothing spent yet, today.
    init(now: Date, calendar: Calendar) {
        day = Self.day(of: now, in: calendar)
        used = [:]
        lastSeen = now
    }

    /// `date`'s local day in `calendar`'s time zone, "2026-12-07". Always counted in the Gregorian calendar, whatever
    /// the user's (Buddhist, Japanese, Chinese…), so days stay in order across a change of calendar: only the time
    /// zone comes from `calendar`.
    static func day(of date: Date, in calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Starts a new day's count once `now` is on a later local day. Earlier times are ignored.
    mutating func settle(at now: Date, calendar: Calendar) {
        // The clock went backwards (or was set back): nothing changes until it catches up.
        guard now >= lastSeen else { return }
        lastSeen = now
        let today = Self.day(of: now, in: calendar)
        // Only a later day resets; an earlier one (a westward time zone change) keeps today's count.
        if today > day {
            day = today
            used = [:]
        }
    }

    func used(_ feature: TierFeature) -> Int { used[feature.rawValue] ?? 0 }

    /// Uses of `feature` left today out of `perDay`.
    func remaining(_ feature: TierFeature, perDay: Int) -> Int { max(0, perDay - used(feature)) }

    /// Spends one use of `feature`. False, and nothing changes, when none are left out of `perDay`.
    mutating func spend(_ feature: TierFeature, perDay: Int, at now: Date, calendar: Calendar) -> Bool {
        settle(at: now, calendar: calendar)
        guard remaining(feature, perDay: perDay) > 0 else { return false }
        used[feature.rawValue, default: 0] += 1
        return true
    }

    /// Gives back one use of `feature` spent on `spentOn` (an undo). A use from an earlier day isn't given back:
    /// that day's count is gone, and today's is untouched.
    mutating func refund(_ feature: TierFeature, spentOn: String, at now: Date, calendar: Calendar) {
        settle(at: now, calendar: calendar)
        guard spentOn == day, let count = used[feature.rawValue], count > 0 else { return }
        used[feature.rawValue] = count > 1 ? count - 1 : nil
    }
}

/// Where the free tries are saved. A protocol so view model tests can use the in-memory one.
@MainActor
protocol TrialUsesStoring: AnyObject {
    func load() -> TrialUses?
    func save(_ uses: TrialUses)
    /// Forgets every use (Admin Tools' reset, debug's `-resetTrials`).
    func clear()
}

/// Saves the free tries in `UserDefaults`, as JSON, across launches.
@MainActor
final class DefaultsTrialUsesStore: TrialUsesStoring {
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func load() -> TrialUses? {
        guard let data = defaults.data(forKey: DefaultsKey.trialUses) else { return nil }
        return try? JSONDecoder().decode(TrialUses.self, from: data)
    }

    func save(_ uses: TrialUses) {
        if let data = try? JSONEncoder().encode(uses) {
            defaults.set(data, forKey: DefaultsKey.trialUses)
        }
    }

    func clear() {
        defaults.removeObject(forKey: DefaultsKey.trialUses)
    }
}

/// Keeps the free tries in memory only: tests, previews.
@MainActor
final class InMemoryTrialUsesStore: TrialUsesStoring {
    private var uses: TrialUses?

    init(_ uses: TrialUses? = nil) {
        self.uses = uses
    }

    func load() -> TrialUses? { uses }
    func save(_ uses: TrialUses) { self.uses = uses }
    func clear() { uses = nil }
}
