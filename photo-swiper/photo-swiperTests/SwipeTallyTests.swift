import Foundation
import Testing
@testable import photo_swiper

/// The swipe tally behind `feed_session_ended` (JUN-151), with made-up decisions.
struct SwipeTallyTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func countsDirectionsCardKindsUndosAndRefusals() throws {
        var tally = SwipeTally()
        tally.decided(.left, on: .photo, at: Self.start)
        tally.decided(.left, on: .similar, at: Self.start + 5)
        tally.decided(.right, on: .photo, at: Self.start + 9)
        tally.decided(.up, on: .video, at: Self.start + 12)
        tally.undid(at: Self.start + 14)
        tally.refusedSwipe(at: Self.start + 20)

        let ended = tally.end(.backgrounded, focus: .blurry, sort: .largest, at: Self.start + 95)
        let summary = try #require(ended)

        #expect(summary == FeedSessionSummary(left: 2, right: 1, up: 1, undos: 1, refused: 1,
                                              cards: [.photo: 2, .similar: 1, .video: 1], seconds: 95,
                                              ended: .backgrounded, focus: .blurry, sort: .largest))
        #expect(summary.properties["cards_photo"] == .int(2))
        #expect(summary.properties["cards_batch"] == .int(0), "Every card kind is sent, so charts never miss one")
        #expect(summary.properties["focus"] == .token(FocusValue.blurry))
        #expect(summary.properties["ended"] == .token(FeedSessionEnd.backgrounded))
    }

    @Test func endingStartsAFreshTally() throws {
        var tally = SwipeTally()
        tally.decided(.left, on: .photo, at: Self.start)
        _ = tally.end(.caughtUp, focus: nil, sort: .recommended, at: Self.start + 1)

        #expect(tally.isEmpty)
        tally.decided(.right, on: .batch, at: Self.start + 100)
        let ended = tally.end(.leftFeed, focus: nil, sort: .recommended, at: Self.start + 130)
        let next = try #require(ended)
        #expect(next.left == 0 && next.right == 1 && next.seconds == 30)
    }

    @Test func anEmptyStretchSendsNothing() {
        var tally = SwipeTally()
        let ended = tally.end(.backgrounded, focus: nil, sort: .recommended, at: Self.start)
        #expect(ended == nil)
    }

    @Test func aCategoryFocusNamesTheCategory() {
        let properties = FocusValue.properties(for: .category(.screenshot))
        #expect(properties == ["focus": .token(FocusValue.category), "focus_category": .token(CleanupCategory.screenshot)])
        #expect(FocusValue.properties(for: nil) == ["focus": .token(FocusValue.none)])
    }

    @Test(arguments: [(nil, "unknown"), (60.0, "<5m"), (600.0, "5-30m"), (2400.0, "30-60m"), (7200.0, "1-3h"), (20000.0, "3h+")])
    func refillWaitIsBucketed(seconds: TimeInterval?, bucket: String) {
        #expect(RefillWait(until: seconds.map { Self.start + $0 }, now: Self.start).rawValue == bucket)
    }

    @Test func editKindsNameTheEdit() {
        #expect(EditKind(PendingEdit(range: TrimRange(start: 0, end: 5), originalDuration: 10)) == .trim)
        #expect(EditKind(PendingEdit(originalDuration: 10, compression: .balanced)) == .compress)
        #expect(EditKind(PendingEdit(range: TrimRange(start: 0, end: 5), originalDuration: 10, compression: .balanced)) == .trimCompress)
        #expect(EditKind(PendingEdit(originalDuration: 0, live: LiveEdit(stillBytes: 1))) == .flatten)
    }
}
