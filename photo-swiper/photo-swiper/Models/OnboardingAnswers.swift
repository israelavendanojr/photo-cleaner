import Foundation

/// Onboarding's first question, "What's taking up space?" (JUN-159). Several can be picked; "Not sure"
/// stands alone. Saved on the phone; only onboarding's own words use it, never the deck.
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
