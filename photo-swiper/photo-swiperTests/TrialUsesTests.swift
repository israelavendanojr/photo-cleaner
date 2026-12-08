import Foundation
import Testing
@testable import photo_swiper

/// JUN-167: free tries of locked features, counted per local day. Fixed dates and time zones, never the wall clock.
@MainActor
struct TrialUsesTests {
    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private let newYork = Self.calendar("America/New_York")
    private let tokyo = Self.calendar("Asia/Tokyo")

    /// `hour:minute` local time on 7 December 2026 in `calendar`'s time zone.
    private func date(day: Int = 7, _ hour: Int, _ minute: Int = 0, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    @Test(arguments: ["America/New_York", "Asia/Tokyo"])
    func theCountStartsAgainAtLocalMidnight(_ zone: String) {
        let calendar = Self.calendar(zone)
        var uses = TrialUses(now: date(9, in: calendar), calendar: calendar)
        let spent1 = uses.spend(.videoTrimmer, perDay: 1, at: date(9, in: calendar), calendar: calendar)
        #expect(spent1)
        let spent2 = uses.spend(.videoTrimmer, perDay: 1, at: date(23, 59, in: calendar), calendar: calendar)
        #expect(!spent2, "One a day")
        #expect(uses.remaining(.videoTrimmer, perDay: 1) == 0)

        uses.settle(at: date(day: 8, 0, 0, in: calendar), calendar: calendar)
        #expect(uses.day == "2026-12-08")
        #expect(uses.remaining(.videoTrimmer, perDay: 1) == 1, "Midnight gives today's use back")
    }

    @Test func theSameMomentIsADifferentDayInAnotherTimeZone() {
        // 20:00 in New York on the 7th is 10:00 on the 8th in Tokyo.
        let moment = date(20, in: newYork)
        #expect(TrialUses.day(of: moment, in: newYork) == "2026-12-07")
        #expect(TrialUses.day(of: moment, in: tokyo) == "2026-12-08")
    }

    @Test func eachFeatureCountsOnItsOwn() {
        var uses = TrialUses(now: date(9, in: newYork), calendar: newYork)
        let spent1 = uses.spend(.videoTrimmer, perDay: 1, at: date(9, in: newYork), calendar: newYork)
        #expect(spent1)
        let spent2 = uses.spend(.videoCompression, perDay: 1, at: date(9, in: newYork), calendar: newYork)
        #expect(spent2)
        let spent3 = uses.spend(.livePhotoFlatten, perDay: 2, at: date(9, in: newYork), calendar: newYork)
        #expect(spent3)
        #expect(uses.remaining(.livePhotoFlatten, perDay: 2) == 1)
        #expect(uses.remaining(.videoTrimmer, perDay: 3) == 2, "A higher limit leaves more")
    }

    @Test func settingTheClockBackGivesNoExtraUses() {
        var uses = TrialUses(now: date(9, in: newYork), calendar: newYork)
        let spent1 = uses.spend(.videoTrimmer, perDay: 1, at: date(9, in: newYork), calendar: newYork)
        #expect(spent1)
        // Back a day: still today's count.
        let spent2 = uses.spend(.videoTrimmer, perDay: 1, at: date(day: 6, 9, in: newYork), calendar: newYork)
        #expect(!spent2)
        #expect(uses.day == "2026-12-07")
        // Forward again, later the same day: still used.
        let spent3 = uses.spend(.videoTrimmer, perDay: 1, at: date(10, in: newYork), calendar: newYork)
        #expect(!spent3)
        // Back to the 7th after the 8th started: the 8th's count stands.
        let spent4 = uses.spend(.videoTrimmer, perDay: 1, at: date(day: 8, 9, in: newYork), calendar: newYork)
        #expect(spent4)
        let spent5 = uses.spend(.videoTrimmer, perDay: 1, at: date(23, in: newYork), calendar: newYork)
        #expect(!spent5)
        #expect(uses.day == "2026-12-08")
    }

    @Test func flyingToAnEarlierTimeZoneKeepsTodaysCount() {
        // Spent just after midnight in Tokyo on the 8th, then in New York, where it's still the 7th.
        let spent = date(day: 8, 0, 30, in: tokyo)
        var uses = TrialUses(now: spent, calendar: tokyo)
        let spent1 = uses.spend(.videoTrimmer, perDay: 1, at: spent, calendar: tokyo)
        #expect(spent1)
        let later = spent.addingTimeInterval(3600)
        #expect(TrialUses.day(of: later, in: newYork) == "2026-12-07")
        let spent2 = uses.spend(.videoTrimmer, perDay: 1, at: later, calendar: newYork)
        #expect(!spent2, "An earlier day never starts a new count")
    }

    @Test(arguments: [Calendar.Identifier.buddhist, .japanese, .chinese])
    func aChangeOfCalendarStillStartsTheNextDay(_ identifier: Calendar.Identifier) {
        var other = Calendar(identifier: identifier)
        other.timeZone = newYork.timeZone
        var uses = TrialUses(now: date(9, in: newYork), calendar: other)
        let spent1 = uses.spend(.videoTrimmer, perDay: 1, at: date(9, in: newYork), calendar: other)
        #expect(spent1)
        #expect(uses.day == "2026-12-07", "Days are kept in Gregorian")
        uses.settle(at: date(day: 8, 9, in: newYork), calendar: newYork)
        #expect(uses.remaining(.videoTrimmer, perDay: 1) == 1, "The next day starts again after switching back")
    }

    @Test func anUndoTheSameDayGivesTheUseBack() {
        var uses = TrialUses(now: date(9, in: newYork), calendar: newYork)
        let spent1 = uses.spend(.videoTrimmer, perDay: 1, at: date(9, in: newYork), calendar: newYork)
        #expect(spent1)
        let day = uses.day
        uses.refund(.videoTrimmer, spentOn: day, at: date(9, 5, in: newYork), calendar: newYork)
        #expect(uses.remaining(.videoTrimmer, perDay: 1) == 1)
        uses.refund(.videoTrimmer, spentOn: day, at: date(9, 6, in: newYork), calendar: newYork)
        #expect(uses.used(.videoTrimmer) == 0, "Never below none")
    }

    @Test func anUndoTheNextDayGivesNothingExtra() {
        var uses = TrialUses(now: date(23, in: newYork), calendar: newYork)
        let spent1 = uses.spend(.videoTrimmer, perDay: 1, at: date(23, in: newYork), calendar: newYork)
        #expect(spent1)
        let spentOn = uses.day
        // Today's use is spent, then yesterday's is undone.
        let spent2 = uses.spend(.videoTrimmer, perDay: 1, at: date(day: 8, 9, in: newYork), calendar: newYork)
        #expect(spent2)
        uses.refund(.videoTrimmer, spentOn: spentOn, at: date(day: 8, 9, 5, in: newYork), calendar: newYork)
        #expect(uses.remaining(.videoTrimmer, perDay: 1) == 0, "Yesterday's use doesn't come back today")
    }

    @Test func noUsesADayMeansNone() {
        var uses = TrialUses(now: date(9, in: newYork), calendar: newYork)
        #expect(uses.remaining(.videoTrimmer, perDay: 0) == 0)
        let spent1 = uses.spend(.videoTrimmer, perDay: 0, at: date(9, in: newYork), calendar: newYork)
        #expect(!spent1)
        #expect(uses.used(.videoTrimmer) == 0)
    }

    @Test func aLowerLimitLeavesNoneRatherThanFewerThanNone() {
        var uses = TrialUses(now: date(9, in: newYork), calendar: newYork)
        let spent1 = uses.spend(.videoTrimmer, perDay: 3, at: date(9, in: newYork), calendar: newYork)
        #expect(spent1)
        let spent2 = uses.spend(.videoTrimmer, perDay: 3, at: date(9, in: newYork), calendar: newYork)
        #expect(spent2)
        #expect(uses.remaining(.videoTrimmer, perDay: 1) == 0)
    }

    @Test func theDefaultsStoreRemembersAcrossLaunches() throws {
        let defaults = freshDefaults()
        var uses = TrialUses(now: date(9, in: newYork), calendar: newYork)
        let spent1 = uses.spend(.livePhotoFlatten, perDay: 1, at: date(9, in: newYork), calendar: newYork)
        #expect(spent1)
        DefaultsTrialUsesStore(defaults: defaults).save(uses)

        let loaded = try #require(DefaultsTrialUsesStore(defaults: defaults).load())
        #expect(loaded == uses)
        DefaultsTrialUsesStore(defaults: defaults).clear()
        #expect(DefaultsTrialUsesStore(defaults: defaults).load() == nil)
    }

    @Test func theInMemoryStoreStartsEmpty() {
        let store = InMemoryTrialUsesStore()
        #expect(store.load() == nil)
        let uses = TrialUses(now: date(9, in: newYork), calendar: newYork)
        store.save(uses)
        #expect(store.load() == uses)
    }
}
