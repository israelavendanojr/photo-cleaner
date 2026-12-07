import Foundation

/// Onboarding's practice (JUN-164): four bundled photos, each asking for one action, so the user has swiped
/// every way and used Undo before reaching their own photos. A plain value with no services: nothing here can
/// reach the library, the pile, the free swipe count or the history, which is the point.
struct PracticeDeck: Equatable {
    /// What each card asks for, in order.
    enum Step: Int, CaseIterable, Sendable {
        case delete, keep, later, undo

        /// The swipe this step asks for. Undo asks for none: the Undo button brings back the last card.
        var direction: SwipeDirection? {
            switch self {
            case .delete: .left
            case .keep: .right
            case .later: .up
            case .undo: nil
            }
        }

        var instruction: String {
            switch self {
            case .delete: "Swipe left to delete"
            case .keep: "Swipe right to keep"
            case .later: "Swipe up to decide later"
            case .undo: "Changed your mind? Tap Undo"
            }
        }

        /// The card's VoiceOver hint. A VoiceOver swipe moves focus, so it names the action instead.
        var voiceOverHint: String {
            switch self {
            case .delete: "Use the Delete action or button."
            case .keep: "Use the Keep action or button."
            case .later: "Use the Later action or button."
            case .undo: "Use the Undo button above the photo."
            }
        }
    }

    /// Shown in place of the instruction once practice is done, before Continue.
    static let closingLine = "Deleted photos wait in your bin. Nothing's gone until you clear it."
    /// One card per swipe, and one left over to sit on top while Undo is asked for.
    static let cardCount = Step.allCases.count

    /// The photos, one per card. Always a bundled set, never the user's own.
    let photos: [ImageReference]
    /// The step being asked for, or nil once practice is done.
    private(set) var step: Step? = .delete
    /// Which photo is on top.
    private(set) var top = 0
    /// The side the card Undo brought back comes in from, so it can arrive the way it left.
    private(set) var returning: SwipeDirection?
    /// Counts wrong moves, so the instruction can nudge each time.
    private(set) var nudges = 0

    init(photos: [ImageReference]) {
        precondition(photos.count >= Self.cardCount, "Practice needs a photo per card")
        self.photos = Array(photos.prefix(Self.cardCount))
    }

    /// A deck that's already been done, for coming back to the step after finishing it.
    static func finished(photos: [ImageReference]) -> PracticeDeck {
        var deck = PracticeDeck(photos: photos)
        deck.step = nil
        deck.top = Step.undo.rawValue - 1
        return deck
    }

    var isFinished: Bool {
        step == nil
    }

    /// Only the way the current card asks for goes through. Everything else springs back.
    func allows(_ direction: SwipeDirection) -> Bool {
        step?.direction == direction
    }

    /// Undo only works when it's what's being asked for.
    var canUndo: Bool {
        step == .undo
    }

    /// A swipe went through. Returns false, changing nothing, for a way that wasn't asked for.
    @discardableResult
    mutating func swiped(_ direction: SwipeDirection) -> Bool {
        guard let step, allows(direction) else { return false }
        top += 1
        returning = nil
        self.step = Step(rawValue: step.rawValue + 1)
        return true
    }

    /// A swipe, button or Undo that wasn't asked for.
    mutating func refused() {
        nudges += 1
    }

    /// Brings back the last card, from the side it left, which finishes practice. False when Undo isn't asked for.
    @discardableResult
    mutating func undo() -> Bool {
        guard canUndo, top > 0 else { return false }
        top -= 1
        returning = Step(rawValue: top)?.direction
        step = nil
        return true
    }

    /// What the screen says now.
    var instruction: String {
        step?.instruction ?? Self.closingLine
    }
}
