import Foundation
import UserNotifications

/// The bits of `UNUserNotificationCenter` the reminders use, so tests can fake it.
@MainActor
protocol NotificationScheduling: AnyObject {
    func requestAuthorization() async -> Bool
    /// The user turned notifications off for the app in the Settings app.
    func isDenied() async -> Bool
    /// The system hasn't asked about notifications yet, so asking would show its prompt.
    func needsPermissionPrompt() async -> Bool
    func add(_ reminder: RefillReminder) async
    func removePending(_ ids: [String])
}

/// One local notification, before it becomes a `UNNotificationRequest`.
struct RefillReminder: Equatable, Sendable {
    /// The refill after hitting zero, then the balance back at the cap.
    static let nextID = "refill.next"
    static let fullID = "refill.full"
    static let allIDs = [nextID, fullID]
    /// Admin Tools' test copies of the reminders carry this before the real id. They show a banner even
    /// in the foreground (see `AppDelegate`) and are never cancelled or logged with the real ones.
    static let testIDPrefix = "admin.test."

    /// A test reminder raised from Admin Tools.
    static func isTest(_ id: String) -> Bool {
        id.hasPrefix(testIDPrefix)
    }

    /// A tap on this one opens the feed: a real reminder, or a test copy of one.
    static func routesToFeed(_ id: String) -> Bool {
        allIDs.contains(id) || isTest(id)
    }

    let id: String
    let fireAt: Date
    let body: String
    /// Which of its kind's lines (`ReminderCopy`) the body is, carried in the notification so a tap can say which
    /// line brought the user back (analytics, JUN-151). Nil for Admin Tools' test copies.
    var line: Int?

    /// The key the line goes under in the notification's `userInfo`.
    static let lineKey = "line"
}

/// When and what to remind. Pure, so tests pin it with fixed dates and calendars.
enum RefillReminderPlanner {
    /// Nothing lands between 9 PM and 9 AM local time.
    static let quietStartHour = 21
    static let quietEndHour = 9
    static let maxPerDay = 2

    /// `date`, or the next 9 AM if it falls in quiet hours.
    static func outsideQuietHours(_ date: Date, calendar: Calendar) -> Date {
        let hour = calendar.component(.hour, from: date)
        guard hour >= quietStartHour || hour < quietEndHour else { return date }
        let day = hour >= quietStartHour ? calendar.date(byAdding: .day, value: 1, to: date) ?? date : date
        return calendar.date(bySettingHour: quietEndHour, minute: 0, second: 0, of: day) ?? date
    }

    /// The reminders to schedule on hitting zero: the next refill, and the balance back at the cap
    /// in case the user hasn't returned by then. Each moves out of quiet hours. When both would land at
    /// the same time, only the full one is kept, and no day gets more than `maxPerDay` counting `log`,
    /// the fire dates already scheduled. Each body is a line picked at random from its kind's list,
    /// never the one in `lastLines` (by reminder id), so two in a row never read the same.
    /// - Returns: The reminders, and the line each one used by its id, to save for next time.
    static func plan(
        nextRefillAt: Date,
        fullAt: Date?,
        lastLines: [String: Int],
        log: [Date],
        calendar: Calendar,
        using generator: inout some RandomNumberGenerator
    ) -> (reminders: [RefillReminder], lines: [String: Int]) {
        var lines: [String: Int] = [:]
        func reminder(_ kind: ReminderCopy.Kind, at date: Date) -> RefillReminder {
            let line = ReminderCopy.pick(kind, after: lastLines[kind.id], using: &generator)
            lines[kind.id] = line
            return RefillReminder(id: kind.id, fireAt: outsideQuietHours(date, calendar: calendar), body: kind.lines[line], line: line)
        }

        var candidates = [reminder(.next, at: nextRefillAt)]
        if let fullAt, fullAt > nextRefillAt {
            let full = reminder(.full, at: fullAt)
            if full.fireAt == candidates[0].fireAt { candidates = [] }
            candidates.append(full)
        }

        var scheduled = log
        let reminders = candidates.filter { reminder in
            let sameDay = scheduled.filter { calendar.isDate($0, inSameDayAs: reminder.fireAt) }.count
            guard sameDay < maxPerDay else { return false }
            scheduled.append(reminder.fireAt)
            return true
        }
        // Only the lines that will actually show count as used.
        let kept = Set(reminders.map(\.id))
        return (reminders, lines.filter { kept.contains($0.key) })
    }
}

/// What the refill reminders say. Every line is kept here, with no numbers in any of them: a count
/// read when the reminder is scheduled could be wrong by the time it lands.
enum ReminderCopy {
    /// Which reminder a line is for.
    enum Kind: CaseIterable {
        /// Some swipes are back after hitting zero (`RefillReminder.nextID`).
        case next
        /// The balance is back at the cap (`RefillReminder.fullID`).
        case full

        /// The reminder's fixed id, which also keys its last line in `DefaultsKey.refillReminderLastLines`.
        var id: String {
            switch self {
            case .next: RefillReminder.nextID
            case .full: RefillReminder.fullID
            }
        }

        var lines: [String] {
            switch self {
            case .next: ReminderCopy.refill
            case .full: ReminderCopy.full
            }
        }
    }

    static let refill = [
        "You just got some swipes back. Wanna take a look?",
        "Fresh swipes just landed. Ready for a few more?",
        "Your swipes are back. Your camera roll's waiting.",
        "Swipes refilled. Got a minute to tidy up?",
    ]

    static let full = [
        "Your swipes are all topped up. Pick up where you left off?",
        "You've got a full set of swipes. Time for a quick clean?",
        "All your swipes are ready when you are.",
    ]

    /// The index of a random line of `kind`'s, never `previous` when there's another to choose.
    /// A `previous` that's out of range (the list changed since it was saved) is ignored.
    static func pick(_ kind: Kind, after previous: Int?, using generator: inout some RandomNumberGenerator) -> Int {
        let count = kind.lines.count
        guard let previous, kind.lines.indices.contains(previous), count > 1 else {
            return Int.random(in: 0..<count, using: &generator)
        }
        // Draw from the other lines, then step over the previous one.
        let draw = Int.random(in: 0..<(count - 1), using: &generator)
        return draw >= previous ? draw + 1 : draw
    }
}

/// Local "your swipes are back" reminders. Only asks for permission when the user taps "Remind me",
/// and only schedules once they've opted in.
@MainActor
final class RefillNotifier {
    private let center: any NotificationScheduling
    private let defaults: UserDefaults
    private let calendar: Calendar
    /// Picks each reminder's line. Injected so tests can seed it.
    private var generator: any RandomNumberGenerator

    init(
        center: any NotificationScheduling,
        defaults: UserDefaults,
        calendar: Calendar = .current,
        generator: any RandomNumberGenerator = SystemRandomNumberGenerator()
    ) {
        self.center = center
        self.defaults = defaults
        self.calendar = calendar
        self.generator = generator
    }

    /// Read by Settings too.
    var isOptedIn: Bool {
        get { defaults.bool(forKey: DefaultsKey.refillRemindersOptIn) }
        set { defaults.set(newValue, forKey: DefaultsKey.refillRemindersOptIn) }
    }

    /// Asks for permission. Opted in only if it was granted.
    func optIn() async -> Bool {
        let granted = await center.requestAuthorization()
        isOptedIn = granted
        return granted
    }

    /// Settings turned reminders off. Anything already scheduled is cancelled.
    func optOut(now: Date) {
        isOptedIn = false
        cancelAll(now: now)
    }

    /// Notifications are off for the app at the system level, so asking again won't prompt.
    func isDenied() async -> Bool {
        await center.isDenied()
    }

    /// Asking would show the system prompt. False once the user has answered it either way.
    func canAsk() async -> Bool {
        await center.needsPermissionPrompt()
    }

    /// Schedules the reminders for an empty allowance. Fixed identifiers, so calling it again replaces
    /// them instead of adding more.
    func scheduleOnEmpty(
        nextRefillAt: Date,
        fullAt: Date?,
        now: Date
    ) async {
        guard isOptedIn else { return }
        cancelAll(now: now)
        let (reminders, lines) = RefillReminderPlanner.plan(
            nextRefillAt: nextRefillAt, fullAt: fullAt, lastLines: lastLines,
            log: log(now: now), calendar: calendar, using: &generator
        )
        // Logged before the awaits, so a second call right after counts these.
        setLog(log(now: now) + reminders.map(\.fireAt))
        setLastLines(lastLines.merging(lines) { $1 })
        for reminder in reminders { await center.add(reminder) }
    }

    // MARK: Admin Tools

    /// A line for an Admin Tools test reminder of `kind`, picked the way the real ones are. It shares
    /// their rotation, so two raises in a row never show the same line.
    func testBody(for kind: ReminderCopy.Kind) -> String {
        let line = ReminderCopy.pick(kind, after: lastLines[kind.id], using: &generator)
        setLastLines(lastLines.merging([kind.id: line]) { $1 })
        return kind.lines[line]
    }

    /// Schedules an Admin Tools test reminder as is. Only test ids (`RefillReminder.isTest`): the opt-in,
    /// the log that caps reminders per day, quiet hours and the real reminders are all left alone.
    func raiseTest(_ reminder: RefillReminder) async {
        guard RefillReminder.isTest(reminder.id) else { return }
        await center.add(reminder)
    }

    /// Asks for notification permission without opting in to reminders, for Admin Tools.
    @discardableResult
    func requestPermissionOnly() async -> Bool {
        await center.requestAuthorization()
    }

    /// The user came back and swiped, or unlocked. Anything not yet fired no longer counts toward the cap.
    func cancelAll(now: Date) {
        center.removePending(RefillReminder.allIDs)
        setLog(log(now: now).filter { $0 <= now })
    }

    /// Fire dates from the last two days.
    private func log(now: Date) -> [Date] {
        let dates = (defaults.array(forKey: DefaultsKey.refillReminderLog) as? [Date]) ?? []
        return dates.filter { $0 > now.addingTimeInterval(-2 * 86_400) }
    }

    private func setLog(_ dates: [Date]) {
        defaults.set(dates, forKey: DefaultsKey.refillReminderLog)
    }

    /// The line each kind of reminder last used, by reminder id. Saved, so it holds across launches.
    private var lastLines: [String: Int] {
        (defaults.dictionary(forKey: DefaultsKey.refillReminderLastLines) as? [String: Int]) ?? [:]
    }

    private func setLastLines(_ lines: [String: Int]) {
        defaults.set(lines, forKey: DefaultsKey.refillReminderLastLines)
    }
}

/// The real notification center.
@MainActor
final class SystemNotificationCenter: NotificationScheduling {
    // The async calls run off the main actor, where the center and its settings stay.
    private nonisolated var center: UNUserNotificationCenter { .current() }

    nonisolated func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    nonisolated func isDenied() async -> Bool {
        await center.notificationSettings().authorizationStatus == .denied
    }

    nonisolated func needsPermissionPrompt() async -> Bool {
        await center.notificationSettings().authorizationStatus == .notDetermined
    }

    nonisolated func add(_ reminder: RefillReminder) async {
        let content = UNMutableNotificationContent()
        content.body = reminder.body
        content.sound = .default
        if let line = reminder.line { content.userInfo = [RefillReminder.lineKey: line] }
        let interval = max(1, reminder.fireAt.timeIntervalSinceNow)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
    }

    func removePending(_ ids: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }
}

#if DEBUG
/// Previews' notification center: hasn't asked yet, grants when asked, and schedules nothing.
@MainActor
final class PreviewNotificationCenter: NotificationScheduling {
    private var hasAsked = false

    func requestAuthorization() async -> Bool {
        hasAsked = true
        return true
    }

    func isDenied() async -> Bool { false }
    func needsPermissionPrompt() async -> Bool { !hasAsked }
    func add(_ reminder: RefillReminder) async {}
    func removePending(_ ids: [String]) {}
}
#endif
