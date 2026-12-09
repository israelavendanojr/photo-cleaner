import Foundation
import Testing
@testable import photo_swiper

/// Refill reminders: quiet hours, the daily cap, the copy and its rotation, and cancelling.
@MainActor
struct RefillNotifierTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()
    private let center = FakeNotificationCenter()
    private let defaults = freshDefaults()

    private func at(day: Int = 10, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute))!
    }

    private func notifier(optedIn: Bool = true, seed: UInt64 = 1) -> RefillNotifier {
        let notifier = RefillNotifier(center: center, defaults: defaults, calendar: calendar, generator: SplitMix64(seed: seed))
        notifier.isOptedIn = optedIn
        return notifier
    }

    // MARK: Planner

    @Test func daytimeTimesAreLeftAlone() {
        #expect(RefillReminderPlanner.outsideQuietHours(at(14, 30), calendar: calendar) == at(14, 30))
        #expect(RefillReminderPlanner.outsideQuietHours(at(9), calendar: calendar) == at(9))
    }

    @Test func lateEveningMovesToNineTheNextMorning() {
        #expect(RefillReminderPlanner.outsideQuietHours(at(22, 30), calendar: calendar) == at(day: 11, 9))
        #expect(RefillReminderPlanner.outsideQuietHours(at(21), calendar: calendar) == at(day: 11, 9))
    }

    @Test func earlyMorningMovesToNineTheSameDay() {
        #expect(RefillReminderPlanner.outsideQuietHours(at(3, 15), calendar: calendar) == at(9))
    }

    private func plan(
        nextRefillAt: Date, fullAt: Date?, lastLines: [String: Int] = [:], log: [Date] = [], seed: UInt64 = 1
    ) -> (reminders: [RefillReminder], lines: [String: Int]) {
        var generator = SplitMix64(seed: seed)
        return RefillReminderPlanner.plan(
            nextRefillAt: nextRefillAt, fullAt: fullAt, lastLines: lastLines, log: log, calendar: calendar, using: &generator
        )
    }

    @Test func plansTheRefillAndTheFullReminder() {
        let plan = plan(nextRefillAt: at(12), fullAt: at(18)).reminders
        #expect(plan.map(\.id) == [RefillReminder.nextID, RefillReminder.fullID])
        #expect(plan.map(\.fireAt) == [at(12), at(18)])
    }

    @Test func bothLandingAtNineKeepsOnlyTheFullOne() {
        let (plan, lines) = plan(nextRefillAt: at(23), fullAt: at(day: 11, 5))
        #expect(plan.map(\.id) == [RefillReminder.fullID])
        #expect(plan.first?.fireAt == at(day: 11, 9))
        #expect(Array(lines.keys) == [RefillReminder.fullID], "Only the line that will show counts as used")
    }

    @Test func noDayGetsMoreThanTwo() {
        let plan = plan(nextRefillAt: at(15), fullAt: at(day: 11, 10), log: [at(10), at(13)]).reminders
        #expect(plan.map(\.id) == [RefillReminder.fullID])
    }

    @Test func aFullDayUsesNoLines() {
        let (plan, lines) = plan(nextRefillAt: at(15), fullAt: at(18), log: [at(10), at(13)])
        #expect(plan.isEmpty)
        #expect(lines.isEmpty, "Nothing will show, so the saved lines stay as they were")
    }

    // MARK: Copy

    @Test(arguments: ReminderCopy.Kind.allCases)
    func noLineHasANumber(_ kind: ReminderCopy.Kind) {
        #expect(!kind.lines.isEmpty)
        for line in kind.lines { #expect(line.allSatisfy { !$0.isNumber }, "\(line)") }
    }

    @Test(arguments: ReminderCopy.Kind.allCases)
    func aPickNeverRepeatsThePreviousLine(_ kind: ReminderCopy.Kind) {
        var generator = SplitMix64(seed: 74)
        var previous: Int?
        for _ in 0..<1000 {
            let pick = ReminderCopy.pick(kind, after: previous, using: &generator)
            #expect(kind.lines.indices.contains(pick))
            #expect(pick != previous)
            previous = pick
        }
    }

    @Test(arguments: ReminderCopy.Kind.allCases)
    func everyLineComesUp(_ kind: ReminderCopy.Kind) {
        var generator = SplitMix64(seed: 7)
        var seen = Set<Int>()
        var previous: Int?
        for _ in 0..<200 {
            let pick = ReminderCopy.pick(kind, after: previous, using: &generator)
            seen.insert(pick)
            previous = pick
        }
        #expect(seen == Set(kind.lines.indices))
    }

    @Test func aSavedLineFromALongerListIsIgnored() {
        var generator = SplitMix64(seed: 3)
        #expect(ReminderCopy.full.indices.contains(ReminderCopy.pick(.full, after: 99, using: &generator)))
    }

    @Test func eachReminderPicksFromItsOwnList() {
        for seed in UInt64(0)..<50 {
            let (plan, lines) = plan(nextRefillAt: at(12), fullAt: at(18), seed: seed)
            #expect(ReminderCopy.refill.contains(plan[0].body))
            #expect(ReminderCopy.full.contains(plan[1].body))
            #expect(lines[RefillReminder.nextID].map { ReminderCopy.refill[$0] } == plan[0].body)
            #expect(lines[RefillReminder.fullID].map { ReminderCopy.full[$0] } == plan[1].body)
        }
    }

    @Test func thePlanAvoidsEachKindsLastLine() {
        let last = [RefillReminder.nextID: 2, RefillReminder.fullID: 0]
        for seed in UInt64(0)..<50 {
            let lines = plan(nextRefillAt: at(12), fullAt: at(18), lastLines: last, seed: seed).lines
            #expect(lines[RefillReminder.nextID] != 2)
            #expect(lines[RefillReminder.fullID] != 0)
        }
    }

    @Test func remindersNeverPitchTheUnlock() {
        for line in ReminderCopy.refill + ReminderCopy.full {
            let body = line.lowercased()
            #expect(!body.contains("unlock") && !body.contains("upgrade") && !body.contains("purchase"), "\(line)")
        }
    }

    // MARK: Notifier

    @Test func nothingIsScheduledWithoutOptingIn() async {
        await notifier(optedIn: false).scheduleOnEmpty(nextRefillAt: at(12), fullAt: at(18), now: at(6))
        #expect(center.added.isEmpty)
    }

    @Test func optingInAsksOnceAndRemembers() async {
        let notifier = notifier(optedIn: false)
        #expect(await notifier.optIn())
        #expect(center.authorizationRequests == 1)
        #expect(RefillNotifier(center: center, defaults: defaults).isOptedIn)
    }

    @Test func aRefusedPermissionIsNotAnOptIn() async {
        center.grants = false
        let notifier = notifier(optedIn: false)
        #expect(await notifier.optIn() == false)
        #expect(!notifier.isOptedIn)
    }

    @Test func schedulingAgainReplacesInsteadOfDuplicating() async {
        let notifier = notifier()
        await notifier.scheduleOnEmpty(nextRefillAt: at(12), fullAt: at(18), now: at(6))
        await notifier.scheduleOnEmpty(nextRefillAt: at(12), fullAt: at(18), now: at(6))
        #expect(center.pending.count == 2)
    }

    @Test func theDailyCapCountsEarlierReminders() async {
        let notifier = notifier()
        await notifier.scheduleOnEmpty(nextRefillAt: at(11), fullAt: at(17), now: at(5))
        #expect(center.pending.count == 2)

        // Back after the first fired, and out again: the cancelled 5 PM one no longer counts,
        // but the 11 AM one that fired does.
        notifier.cancelAll(now: at(12))
        await notifier.scheduleOnEmpty(nextRefillAt: at(18), fullAt: at(20), now: at(12, 30))
        #expect(center.pending.keys.sorted() == [RefillReminder.nextID])
        #expect(center.pending[RefillReminder.nextID]?.fireAt == at(18))
    }

    @Test func theLastLineIsSavedAndAvoidedAfterARelaunch() async throws {
        for seed in UInt64(0)..<20 {
            let defaults = freshDefaults()
            let first = RefillNotifier(center: center, defaults: defaults, calendar: calendar, generator: SplitMix64(seed: seed))
            first.isOptedIn = true
            await first.scheduleOnEmpty(nextRefillAt: at(12), fullAt: at(18), now: at(6))
            let before = try #require(center.pending[RefillReminder.nextID]?.body)
            let beforeFull = try #require(center.pending[RefillReminder.fullID]?.body)
            let saved = defaults.dictionary(forKey: DefaultsKey.refillReminderLastLines) as? [String: Int]
            #expect(saved?[RefillReminder.nextID].map { ReminderCopy.refill[$0] } == before)

            // A new notifier on the same defaults, as after a relaunch, with the same seed.
            let relaunched = RefillNotifier(center: center, defaults: defaults, calendar: calendar, generator: SplitMix64(seed: seed))
            await relaunched.scheduleOnEmpty(nextRefillAt: at(day: 11, 12), fullAt: at(day: 11, 18), now: at(day: 11, 6))
            #expect(center.pending[RefillReminder.nextID]?.body != before)
            #expect(center.pending[RefillReminder.fullID]?.body != beforeFull)
        }
    }

    @Test func aTestBodySharesTheRotation() async {
        let notifier = notifier()
        await notifier.scheduleOnEmpty(nextRefillAt: at(12), fullAt: at(18), now: at(6))
        let real = center.pending[RefillReminder.nextID]?.body
        let test = notifier.testBody(for: .next)
        #expect(ReminderCopy.refill.contains(test))
        #expect(test != real)
        #expect(notifier.testBody(for: .next) != test)
    }

    @Test func cancellingRemovesEverythingPending() async {
        let notifier = notifier()
        await notifier.scheduleOnEmpty(nextRefillAt: at(12), fullAt: at(18), now: at(6))
        notifier.cancelAll(now: at(7))
        #expect(center.pending.isEmpty)
    }
}
