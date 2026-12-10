import Foundation

// The feed's small value types, at the top level so collaborators (`SwipeGate`, `OnboardingFlow`)
// and views name them without depending on `FeedViewModel`.

/// Where the app is: what `RootView` shows.
enum FeedPhase: Equatable {
    case loading
    /// First launch: explains the app before the system asks for photo access.
    case onboarding
    /// The user denied photo access.
    case noAccess
    case feed
    /// The whole library is reviewed: a page build found nothing to show.
    case caughtUp
}

/// Where a purchase or restore from the wall or Settings is.
enum PaywallStatus: Equatable {
    case idle, purchasing, restoring, purchaseFailed
    /// Ask to Buy: waiting for approval. Unlocks on its own if approved.
    case purchasePending
    /// Restore outcomes. A restore that unlocks also closes the wall.
    case restored, nothingToRestore, restoreFailed
}

/// Where onboarding is. `intro` is Welcome, the two questions and the photo access primer, which the view
/// steps between; the rest follow once access is granted, in this order, each only when it applies:
/// Favorites, "Your library", practice, the offer, reminders.
enum OnboardingStep: Equatable {
    case intro
    /// "Leave your Favorites out?", with how many the user has. Only when they've shared some with the app.
    case favorites
    /// "Your library": what the scan is finding, live. Always shown after access.
    case library
    /// A short practice deck on bundled photos: each swipe and Undo once (JUN-164). Records nothing.
    case practice
    /// The unlock, with a way to carry on for free. Never shown once unlocked.
    case upsell
    /// Offers refill reminders, before the system has been asked. Last, and only for a user carrying on free.
    case notifications
}

/// The "+3.4 MB" chip shown briefly after a delete.
struct DeleteChip: Equatable {
    let id = UUID()
    let bytes: Int64
}

/// "Edit queued · saves ~335 MB · Undo", shown for a few seconds after an edit from the feed.
struct TrimToast: Equatable {
    let id = UUID()
    let savedBytes: Int64
    /// A Live Photo's flatten (JUN-79) rather than a video's edit, which the toast names.
    var isFlatten = false
}

/// What a card's Share button shows (JUN-8). No button at all is nil: the feature is off, or it's an Admin
/// Tools mock card that isn't in the library.
enum ShareButtonState: Equatable {
    case ready
    /// Tapping opens the paywall.
    case locked
    /// The file is being prepared; tapping again cancels.
    case preparing
}

/// A prepared file waiting for the share sheet. Its folder is removed when the sheet closes (`shareFinished`).
struct SharePayload: Identifiable, Equatable {
    let id = UUID()
    let itemID: LibraryItem.ID
    let url: URL
}

/// Why a share didn't happen, shown as a toast for a few seconds.
struct ShareNotice: Equatable {
    let id = UUID()
    let text: String
}

/// Where clearing the bin is in making the edited copies: copy `index` of `count` (a video's or a flattened still), `fraction` of the way through it.
struct EditProgress: Equatable {
    let index: Int
    let count: Int
    var fraction: Double
}

/// A locked feature the user tried to commit, which opens the paywall. `cardID` is the bundle card that
/// was swiped or reviewed, or nil for a feature that isn't a card.
struct LockedPrompt: Equatable {
    let feature: TierFeature
    let cardID: FeedCard.ID?
}

/// What the full-screen video offers for editing: trimming and compressing (each a feature that can be
/// off), whether either is locked (shown and previewed, but saving it opens the paywall), and the
/// compression levels' current settings.
struct VideoEditOptions: Equatable {
    var canTrim = true
    var canCompress = true
    var trimLocked = false
    var compressLocked = false
    /// Free tries left today of a trimmer or compression that's locked for the plan (JUN-167); nil when it isn't
    /// on a free try. While one is left, saving goes through and the viewer says how many are left.
    var trimUsesLeft: Int?
    var compressUsesLeft: Int?
    var levels = CompressionLevels.standard

    /// The quiet line beside Save about the free tries `edit` would spend, e.g. "1 free trim left today". Nil when
    /// it spends none.
    func trialCaption(_ edit: PendingEdit?) -> String? {
        guard let edit else { return nil }
        var left: [TierFeature: Int] = [:]
        if edit.range != nil { left[.videoTrimmer] = trimUsesLeft }
        if edit.compression != nil { left[.videoCompression] = compressUsesLeft }
        return TrialCopy.caption(left)
    }

    /// The line under the compression popup's Apply for `level`. None spends nothing.
    func trialCaption(level: CompressionLevel?) -> String? {
        guard level != nil, let left = compressUsesLeft else { return nil }
        return TrialCopy.caption([.videoCompression: left])
    }

    /// Saving `edit` needs the unlock first: it trims with the trimmer locked, or compresses with
    /// compression locked. The viewer opens the paywall instead of saving it.
    func needsUnlock(_ edit: PendingEdit?) -> Bool {
        guard let edit else { return false }
        return (trimLocked && edit.range != nil) || needsUnlock(level: edit.compression)
    }

    /// Applying `level` needs the unlock first. Choosing none never does.
    func needsUnlock(level: CompressionLevel?) -> Bool { compressLocked && level != nil }
}

/// What the full-screen photo offers a Live Photo (JUN-79): Flatten, unless it's off for this plan. Locked,
/// it's still shown, and committing opens the paywall over the viewer instead.
struct PhotoEditOptions: Equatable {
    var canFlatten = false
    var flattenLocked = false
    /// Free flattens left today while flattening is locked for the plan (JUN-167); nil when it isn't on a free try.
    var flattenUsesLeft: Int?

    /// The quiet line by Flatten, e.g. "1 free flatten left today". Nil when flattening spends no free try.
    var trialCaption: String? { flattenUsesLeft.flatMap { TrialCopy.caption([.livePhotoFlatten: $0]) } }
}

/// The card an undo just restored, and the side it left from.
struct ReturningCard: Equatable {
    let cardID: FeedCard.ID
    let direction: SwipeDirection
}
