import Foundation

/// Onboarding's first question, "What's taking up space?" (JUN-159). Several can be picked; "Not sure"
/// stands alone. Saved on the phone; only onboarding's own words use it, never the deck.
///
/// "All of the above" (JUN-166) is a shortcut for the four specific answers, not a case: everything that
/// lists the cases (the question's rows, "Your library"'s rows, the saved raw values) stays as it was.
enum SpaceAnswer: String, CaseIterable, Identifiable, Sendable {
    case screenshots, videos, duplicates, blurry, notSure

    var id: Self { self }

    var title: String {
        switch self {
        case .screenshots: "Screenshots"
        case .videos: "Videos"
        case .duplicates: "Duplicates & similar shots"
        case .blurry: "Blurry & accidental shots"
        case .notSure: "Not sure"
        }
    }

    /// `picks` after tapping `answer`: tapping a pick unpicks it, "Not sure" clears the others, and any
    /// other answer clears "Not sure".
    static func toggling(_ answer: SpaceAnswer, in picks: Set<SpaceAnswer>) -> Set<SpaceAnswer> {
        if picks.contains(answer) { return picks.subtracting([answer]) }
        if answer == .notSure { return [.notSure] }
        return picks.subtracting([.notSure]).union([answer])
    }

    /// The row after the four specific answers that picks them all.
    static let allTitle = "All of the above"

    /// The answers "All of the above" stands for: every one but "Not sure", in the question's order.
    static let specificAnswers: [SpaceAnswer] = allCases.filter { $0 != .notSure }

    /// "All of the above" shows as checked: all four specific answers are picked, however they got there.
    static func isAll(_ picks: Set<SpaceAnswer>) -> Bool {
        picks.isSuperset(of: specificAnswers)
    }

    /// `picks` after tapping "All of the above": with all four picked it clears them; otherwise it picks
    /// all four and clears "Not sure".
    static func togglingAll(in picks: Set<SpaceAnswer>) -> Set<SpaceAnswer> {
        isAll(picks) ? [] : Set(specificAnswers)
    }
}

/// Onboarding's second question, "What brings you here?" (JUN-159). One answer; "Other" can carry a few
/// typed words, kept on the phone and used for nothing yet.
enum ReasonAnswer: String, CaseIterable, Identifiable, Sendable {
    case iPhoneStorage, iCloud, mess, newPhone, other

    var id: Self { self }

    var title: String {
        switch self {
        case .iPhoneStorage: "My iPhone storage is full"
        case .iCloud: "My iCloud is almost full"
        case .mess: "My library is a mess"
        case .newPhone: "I'm getting a new phone"
        case .other: "Other"
        }
    }
}
