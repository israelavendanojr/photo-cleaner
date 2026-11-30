import Foundation

/// Free swipes, refilled over time like energy in a game.
///
/// Every card decision spends one. Below the cap a refill timer runs: each `refillInterval` adds
/// `refillAmount`, clamped to the cap, and the timer stops once the cap is reached. A balance over the
/// cap (the cap was lowered, JUN-126) is never trimmed: it's spent down, and refills start below the
/// cap. Nothing ticks in the background; `settle(at:)` works out what's owed from the stored anchor and
/// the time it's given, so time away from the app is credited in full. Pure and clock-free, so tests pin it to fixed dates.
/// The unlock bypasses all of this in `FeedViewModel`.
struct SwipeAllowance: Codable, Equatable, Sendable {
    struct Tunables: Equatable, Sendable {
        var cap = 20
        var refillAmount = 10
        var refillInterval: TimeInterval = 6 * 60 * 60

        /// The shipped defaults, from `ShippedDefaults.json` (JUN-128). The memberwise values are only a
        /// starting point for tests and for reading that file.
        static var standard: Tunables { FreeTierLimits.standard.allowance }
        /// Debug builds' `-refillSoon YES`: the shipped defaults, refilling every minute, to watch the
        /// countdown and reminders.
        static var refillSoon: Tunables {
            var tunables = standard
            tunables.refillInterval = 60
            return tunables
        }

        /// Free swipes a day when every refill is taken, e.g. 40.
        var swipesPerDay: Double { Double(refillAmount) * 86_400 / refillInterval }
    }

    private(set) var balance: Int
    /// When the running refill timer started. Nil at the cap, where no timer runs.
    private(set) var anchor: Date?
    /// The latest time seen. A clock set back before it grants nothing.
    private(set) var lastSeen: Date

    /// Starts full.
    init(tunables: Tunables = .standard, now: Date) {
        balance = tunables.cap
        anchor = nil
        lastSeen = now
    }

    /// Debug builds' `-swipesLeft N`: a balance with its timer starting now.
    init(balance: Int, tunables: Tunables = .standard, now: Date) {
        self.balance = min(max(balance, 0), tunables.cap)
        anchor = self.balance < tunables.cap ? now : nil
        lastSeen = now
    }

    var remaining: Int { balance }

    func nextRefillAt(_ t: Tunables) -> Date? {
        anchor.map { $0.addingTimeInterval(t.refillInterval) }
    }

    /// Refills still to come before the cap.
    func refillsToFull(_ t: Tunables) -> Int {
        let missing = max(0, t.cap - balance)
        return (missing + t.refillAmount - 1) / t.refillAmount
    }

    /// When the balance reaches the cap if nothing more is spent. Nil when already full.
    func fullAt(_ t: Tunables) -> Date? {
        anchor.map { $0.addingTimeInterval(t.refillInterval * Double(refillsToFull(t))) }
    }

    /// Credits every refill owed by `now`. Returns true if the balance went up.
    @discardableResult
    mutating func settle(at now: Date, _ t: Tunables) -> Bool {
        // The clock went backwards (or was set back): grant nothing until it catches up.
        guard now >= lastSeen else { return false }
        lastSeen = now
        // At or over the cap no timer runs, even one started under an older, higher cap (JUN-126).
        if balance >= t.cap {
            anchor = nil
            return false
        }
        guard let start = anchor else { return false }
        // Absolute intervals, so daylight saving changes neither shorten nor stretch a refill.
        let refills = Int(now.timeIntervalSince(start) / t.refillInterval)
        guard refills > 0 else { return false }
        let before = balance
        // Refills stop at the cap, but never take away swipes over a lowered one.
        balance = max(balance, min(t.cap, balance + refills * t.refillAmount))
        // At the cap the timer stops; below it the next one starts where the last one ended.
        anchor = balance >= t.cap ? nil : start.addingTimeInterval(Double(refills) * t.refillInterval)
        return balance > before
    }

    /// Spends one swipe. False, and nothing changes, when none are left.
    mutating func spend(at now: Date, _ t: Tunables) -> Bool {
        settle(at: now, t)
        guard balance > 0 else { return false }
        balance -= 1
        if anchor == nil, balance < t.cap { anchor = max(now, lastSeen) }
        return true
    }

    /// Follows a change of tunables (Developer mode): credits refills owed under the old ones first,
    /// then starts the refill timer below a higher cap. A lower cap keeps the balance as it is (nothing
    /// is taken away, JUN-126) and stops the timer until the balance is spent below it.
    mutating func adjust(from old: Tunables, to new: Tunables, at now: Date) {
        settle(at: now, old)
        if balance >= new.cap {
            anchor = nil
        } else if anchor == nil {
            anchor = max(now, lastSeen)
        }
    }

    /// Gives back a swipe (undo), up to the cap, or up to `before` (the balance the undone swipe was
    /// spent from) when that was over a lowered cap, so extra swipes aren't lost (JUN-126). Never more
    /// than one.
    mutating func refund(at now: Date, _ t: Tunables, before: Int? = nil) {
        settle(at: now, t)
        balance = max(min(t.cap, balance + 1), min(before ?? 0, balance + 1))
        if balance >= t.cap { anchor = nil }
    }
}

/// Saves the allowance across launches. Without `defaults` it only lives in memory (tests, previews).
@MainActor
final class SwipeAllowanceStore {
    private let defaults: UserDefaults?
    private var memory: SwipeAllowance?

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
    }

    /// In memory, starting from `initial` (full when nil).
    init(initial: SwipeAllowance?) {
        defaults = nil
        memory = initial
    }

    func load() -> SwipeAllowance? {
        guard let defaults else { return memory }
        guard let data = defaults.data(forKey: DefaultsKey.swipeAllowance) else { return nil }
        return try? JSONDecoder().decode(SwipeAllowance.self, from: data)
    }

    func save(_ allowance: SwipeAllowance) {
        guard let defaults else {
            memory = allowance
            return
        }
        if let data = try? JSONEncoder().encode(allowance) {
            defaults.set(data, forKey: DefaultsKey.swipeAllowance)
        }
    }
}
