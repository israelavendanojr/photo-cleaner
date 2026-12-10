import Foundation

/// Onboarding words built from the user's answers (JUN-159). Pure, so the tests can pin them. None of it
/// promises the deck will follow the answers: focusing the feed is a paid feature.
enum OnboardingCopy {
    static let spaceQuestion = "What's taking up space?"
    static let spaceHint = "Pick all that apply."
    static let reasonQuestion = "What brings you here?"
    static let reasonOtherPlaceholder = "Tell us in a few words"
    static let favoritesQuestion = "Leave your Favorites out?"
    static let favoritesToggle = "Skip Favorites"
    static let favoritesCaption = "They won't show up while you sort. You can change this anytime in Settings."
    /// "You have 214 Favorites", over the Favorites toggle.
    static func favoritesCount(_ count: Int) -> String {
        "You have \(Format.count(count)) \(count == 1 ? "Favorite" : "Favorites")"
    }
    static let libraryLooking = "Looking through your library…"
    static let libraryFound = "Here's what we found."
    static let libraryFoundSoFar = "Here's what we've found so far."
    static let libraryPaused = "We'll keep looking when your phone is ready."
    static let libraryLimited = "These counts cover only the photos you shared."
    static let rowLooking = "Still looking…"
    static let rowNone = "None found"

    /// "1 item", "1,204 items", under a category's size on "Your library".
    static func itemCount(_ n: Int) -> String {
        n == 1 ? "1 item" : "\(Format.count(n)) items"
    }

    /// The line under "Your library"'s headline. A pause with nothing found yet says so without numbers.
    static func libraryStatus(_ progress: LibraryScanProgress, foundAny: Bool) -> String {
        switch progress {
        case .finished: libraryFound
        case .paused: foundAny ? libraryFoundSoFar : libraryPaused
        case .scanning: libraryLooking
        }
    }

    /// The photo access caption, naming what was picked: "To find your screenshots and videos, Bristle
    /// needs to see your whole library." With nothing picked, or "Not sure", the general reason. With all
    /// four picked, a list of four would run long, so it echoes the question instead (JUN-166).
    static func accessCaption(for picks: Set<SpaceAnswer>) -> String {
        if SpaceAnswer.isAll(picks) {
            return "To find everything that's taking up space, \(AppInfo.name) needs to see your whole library."
        }
        let names = SpaceAnswer.allCases.filter { picks.contains($0) }.compactMap(shortName)
        guard !names.isEmpty else {
            return "To find similar shots and blurry ones, \(AppInfo.name) needs to see your whole library."
        }
        let list = names.count == 1
            ? names[0]
            : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        return "To find your \(list), \(AppInfo.name) needs to see your whole library."
    }

    /// "Your library"'s headline, from why the user came.
    static func libraryHeadline(for reason: ReasonAnswer?) -> String {
        switch reason {
        case .iPhoneStorage: "Let's get your storage back."
        case .iCloud: "Let's shrink your iCloud usage."
        case .mess: "Let's clear the clutter."
        case .newPhone: "Let's get you ready for your new phone."
        case .other, nil: "Let's see what we can clear."
        }
    }

    private static func shortName(_ answer: SpaceAnswer) -> String? {
        switch answer {
        case .screenshots: "screenshots"
        case .videos: "videos"
        case .duplicates: "duplicates"
        case .blurry: "blurry shots"
        case .notSure: nil
        }
    }
}
