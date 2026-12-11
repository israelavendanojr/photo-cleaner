import Foundation

/// Counts a stretch of swiping in memory (JUN-151), so analytics sends one `feed_session_ended` instead of an
/// event per swipe: far fewer events, easier to chart, and less revealing. Pure, so `SwipeTallyTests` drives it
/// with made-up decisions. Nothing in it says which photos were swiped, only which way and on what kind of card.
struct SwipeTally: Equatable {
    private(set) var left = 0
    private(set) var right = 0
    private(set) var up = 0
    private(set) var undos = 0
    /// Swipes the deck itself refused before the card moved (`refuse`): a locked card, no swipes left, or a full
    /// pile. Admin Tools' mock cards aren't counted, as their decisions aren't.
    private(set) var refused = 0
    private(set) var cards: [CardKind: Int] = [:]
    /// When the first thing in this stretch happened.
    private(set) var startedAt: Date?

    /// Nothing happened, so there's nothing to send.
    var isEmpty: Bool { startedAt == nil }

    mutating func decided(_ direction: SwipeDirection, on kind: CardKind, at now: Date) {
        begin(at: now)
        switch direction {
        case .left: left += 1
        case .right: right += 1
        case .up: up += 1
        }
        cards[kind, default: 0] += 1
    }

    mutating func undid(at now: Date) {
        begin(at: now)
        undos += 1
    }

    mutating func refusedSwipe(at now: Date) {
        begin(at: now)
        refused += 1
    }

    /// What to send as the stretch ends, or nil if nothing happened. Starts the next stretch empty.
    mutating func end(_ reason: FeedSessionEnd, focus: FocusTarget?, sort: FeedSort, at now: Date) -> FeedSessionSummary? {
        guard let startedAt else { return nil }
        let summary = FeedSessionSummary(left: left, right: right, up: up, undos: undos, refused: refused, cards: cards,
                                         seconds: max(0, Int(now.timeIntervalSince(startedAt))), ended: reason,
                                         focus: focus, sort: sort)
        self = SwipeTally()
        return summary
    }

    private mutating func begin(at now: Date) {
        if startedAt == nil { startedAt = now }
    }
}

/// Why a stretch of swiping ended.
enum FeedSessionEnd: String, CaseIterable, Sendable, EventToken {
    case backgrounded
    case outOfSwipes = "out_of_swipes"
    case caughtUp = "caught_up"
    case leftFeed = "left_feed"
}

/// `feed_session_ended`'s payload.
struct FeedSessionSummary: Equatable, Sendable {
    var left: Int
    var right: Int
    var up: Int
    var undos: Int
    var refused: Int
    var cards: [CardKind: Int]
    var seconds: Int
    var ended: FeedSessionEnd
    var focus: FocusTarget?
    var sort: FeedSort

    var properties: [String: EventValue] {
        var properties: [String: EventValue] = [
            "left": .int(left), "right": .int(right), "up": .int(up), "undos": .int(undos), "refused": .int(refused),
            "seconds": .int(seconds), "ended": .token(ended), "sort": .token(sort),
        ]
        for kind in CardKind.allCases { properties["cards_\(kind.rawValue)"] = .int(cards[kind] ?? 0) }
        return properties.merging(FocusValue.properties(for: focus)) { a, _ in a }
    }
}
