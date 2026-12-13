import Foundation

/// A one-time tip that teaches a feature the first time it shows up in the user's real deck (JUN-168).
/// Onboarding's practice deck (JUN-164) teaches swiping and Undo; these teach everything else.
///
/// Adding a tip later is a case here, its arms below, a moment that can show it (`TipMoment`), where it points
/// (`TipTarget`), and a `featureUsed` call wherever the feature is used.
enum FeatureTip: String, CaseIterable, Codable, Sendable {
    /// Tapping the middle of a photo or video opens it full screen. The tap is invisible on purpose.
    case fullScreen
    /// Best pick on top; a corner mark saves any of the others.
    case similarShots
    /// Duplicates and screenshot batches: the swipe decides the whole set, a tap goes one by one.
    case groupedSet
    /// The "to clear" counter is the bin.
    case bin
    /// Full-screen video: trim and compress (JUN-168 PR B).
    case videoEdit
    /// Full-screen Live Photo: hold to play, flatten (JUN-168 PR B).
    case livePhoto
    /// Full screen takes swipes too, and closes with a swipe down (JUN-168 PR B).
    case fullScreenSwipe
    /// The filter and sort pills (JUN-168 PR C).
    case filterSort
    /// Library's Top Categories rows focus the deck (JUN-168 PR C).
    case topCategories
    /// A filtered deck can be sorted too (JUN-195).
    case sortOnFilter
    /// Full-screen video: hold to play at 2x (JUN-195).
    case videoBoost
    /// A single card's Share button (JUN-195).
    case share

    /// P0 first, then P1, then P2. Breaks ties when more than one tip could show at once.
    var priority: Int {
        switch self {
        case .fullScreen, .similarShots, .groupedSet, .bin: 0
        case .videoEdit, .livePhoto, .fullScreenSwipe, .videoBoost: 1
        case .filterSort, .topCategories, .sortOnFilter, .share: 2
        }
    }

    /// Shows the moment its moment arrives, even inside the spacing between tips: a P0 card type the first
    /// time it appears, and the bin right after the first delete. Anything else waits its turn.
    var skipsSpacing: Bool {
        switch self {
        case .similarShots, .groupedSet, .bin: true
        default: false
        }
    }

    /// The features the tip is about. It can show while any of them is on; empty means it's about something
    /// every plan has. Matches what `TipScheduler` offers each moment.
    var features: [TierFeature] {
        switch self {
        case .fullScreen, .bin, .livePhoto, .fullScreenSwipe, .videoBoost: []
        case .similarShots: [.similarShots]
        case .groupedSet: [.duplicates, .screenshotBatches]
        case .videoEdit: [.videoTrimmer, .videoCompression]
        case .filterSort: [.feedFilters, .feedSort]
        case .topCategories: [.topCategories]
        case .sortOnFilter: [.feedFilters, .feedSort]
        case .share: [.sharing]
        }
    }

    /// The tip needs every one of its `features` on, not just one: sorting a filtered deck needs both pills.
    var needsEveryFeature: Bool { self == .sortOnFilter }

    /// Where the tip points.
    var target: TipTarget {
        switch self {
        case .fullScreen: .cardCenter
        case .similarShots, .groupedSet: .cardBottom
        case .bin: .binCounter
        case .filterSort: .feedPills
        case .topCategories: .topCategories
        case .videoEdit, .livePhoto: .fullScreenControls
        case .fullScreenSwipe, .videoBoost: .fullScreenMedia
        case .sortOnFilter: .sortPill
        case .share: .shareButton
        }
    }
}

/// What a tip points at. Each target marks itself with `.tipAnchor(_:)`.
enum TipTarget: Hashable, Sendable {
    /// The middle of the top card, where the full-screen tap is.
    case cardCenter
    /// The lower part of the top card, where a bundle's marks and "Tap to go one by one" are.
    case cardBottom
    /// The "to clear" counter.
    case binCounter
    case feedPills
    case topCategories
    /// A full-screen viewer's controls: the video's trim strip, the Live Photo's flatten bar.
    case fullScreenControls
    /// A full-screen viewer's picture.
    case fullScreenMedia
    /// The full-screen video's Compress button, at the top.
    case fullScreenCompress
    /// The sort pill, whether or not the filter pill is beside it.
    case sortPill
    /// The top card's Share button.
    case shareButton
}

/// How a feature stands for the user's plan, as a tip words it. `.off` features get no tip at all, so there's no
/// case for it.
enum TipAccess: Equatable, Sendable {
    case unlocked
    /// JUN-167's free tries. Nothing produces this yet; it's here so that wording drops in without reshaping tips.
    case freeUsesLeft(Int)
    /// Locked with no free tries left. The tip describes the feature and nothing more: tips never sell.
    case locked

    /// Nil for a feature that's off.
    init?(_ access: FeatureAccess) {
        switch access {
        case .off: return nil
        case .locked: self = .locked
        case .unlocked: self = .unlocked
        }
    }
}

/// The tips' words, together so they're easy to change. One or two short lines each.
enum TipCopy {
    /// A short name for each tip, for Admin Tools' tip picker (JUN-191). Users never see it.
    static func name(for tip: FeatureTip) -> String {
        switch tip {
        case .fullScreen: "Full screen"
        case .similarShots: "Similar shots"
        case .groupedSet: "Grouped set"
        case .bin: "Bin"
        case .videoEdit: "Video trim and compress"
        case .livePhoto: "Live Photo"
        case .fullScreenSwipe: "Swipe in full screen"
        case .filterSort: "Filter and sort"
        case .topCategories: "Top Categories"
        case .sortOnFilter: "Sort a filtered deck"
        case .videoBoost: "Hold for 2x"
        case .share: "Share button"
        }
    }

    /// `features` are the tip's features that are on for the plan, where a tip covers more than one (a video's
    /// trim and compression, a Live Photo's flatten): a feature that's off isn't mentioned.
    static func text(for tip: FeatureTip, access: TipAccess = .unlocked, features: Set<TierFeature>? = nil) -> String {
        let description = describe(tip, features: features)
        switch access {
        case .unlocked, .locked:
            return description
        case .freeUsesLeft(let count):
            return "\(description) Try it free, \(count) left today."
        }
    }

    private static func describe(_ tip: FeatureTip, features: Set<TierFeature>?) -> String {
        func has(_ feature: TierFeature) -> Bool { features?.contains(feature) ?? true }
        switch tip {
        case .videoEdit where !has(.videoCompression): return "Drag the handles to trim."
        case .videoEdit where !has(.videoTrimmer): return "Compress to shrink it."
        case .livePhoto where !has(.livePhotoFlatten): return "Hold to play."
        default: break
        }
        return switch tip {
        case .fullScreen: "Tap the middle to open it full screen."
        case .similarShots: "Best pick on top. Tap a corner mark to save any of the others."
        case .groupedSet: "Swipe to decide the whole set, or tap to go through one by one."
        case .bin: "This is your bin. Tap to review what's waiting."
        case .videoEdit: "Drag the handles to trim. Compress to shrink it."
        case .livePhoto: "Hold to play. Flatten to keep just the photo."
        case .fullScreenSwipe: "You can swipe here too. Swipe down to close."
        case .filterSort: "Filter and sort the deck from here."
        case .topCategories: "Tap a category to focus the deck on it."
        case .sortOnFilter: "You can sort a filtered deck too."
        case .videoBoost: "Hold to play at 2x."
        case .share: "Tap Share to send it on."
        }
    }
}
