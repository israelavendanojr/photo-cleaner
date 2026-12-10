import Foundation

/// Moments worth counting, for anonymous product analytics (JUN-151). Each event becomes a stable name and a
/// handful of properties here, in pure code; the only logger that sends anything is `PostHogProductEvents`,
/// and only in builds `AnalyticsPolicy` allows, while the user leaves Settings' "Share usage data" on.
///
/// Nothing that describes a photo is ever an event or a property: no identifiers, file or album names, places,
/// dates, Vision results or typed text. Property values can only be counts, byte totals, booleans or the raw
/// values of the app's own `String` enums (`EventValue`), so free text can't reach one by construction.
/// Changing an event's name breaks its history in PostHog; `ProductEventPayloadTests` pins every name.
enum ProductEvent: Equatable, Sendable {
    /// Onboarding's practice deck (JUN-164).
    case practice(PracticeEvent)
    /// First-time feature tips (JUN-168).
    case tip(TipEvent, FeatureTip)

    // MARK: Onboarding and activation

    /// An onboarding page came up. `replay` when it had already been seen this time through (Back, or a swipe).
    case onboardingStepViewed(OnboardingStepValue, replay: Bool)
    /// "What's taking up space?", as answered when the user moved on.
    case onboardingSpaceAnswered([SpaceAnswer])
    /// "What brings you here?". Never the words typed for "Other".
    case onboardingReasonAnswered(ReasonAnswer)
    /// The Favorites question, as answered when the user moved on.
    case onboardingFavoritesAnswered(skip: Bool)
    /// What the system's photo access prompt (or a return from Settings) gave.
    case photoAccessResult(PhotoAccessValue)
    /// Onboarding finished. `seconds` from its first page.
    case onboardingCompleted(upsellShown: Bool, seconds: Int)
    /// The first real card ever decided on this install.
    case firstSwipe(CardKind)
    /// The first pile ever cleared on this install: the person got something back.
    case firstPileCleared(bytesFreed: Int64, itemsDeleted: Int)

    // MARK: Pile

    /// The pile was opened, with what was waiting in it.
    case pileOpened(items: Int, edits: Int, bytesPending: Int64)
    /// Items taken back out of the pile.
    case pileItemsKept(count: Int)
    /// The library confirmed a clear. `lifetimeBytesFreed` is everything freed on this install, so far.
    case pileClearConfirmed(PileClear)
    /// A clear deleted nothing: the system prompt was cancelled, or the library refused.
    case pileClearCancelled(items: Int, bytesPending: Int64)
    /// A free user's swipe was refused because the pile is full.
    case pileFullHit

    // MARK: Paywall and purchases

    /// The paywall came up. `feature` is the locked one that raised it, if any.
    case paywallShown(PaywallSource, feature: TierFeature?)
    case paywallPlanSelected(UnlockPlan.Kind)
    case purchaseStarted(UnlockPlan.Kind, source: PaywallSource?)
    case purchaseFinished(UnlockPlan.Kind, source: PaywallSource?, result: PurchaseResult)
    case restoreFinished(RestoreResult)
    /// The paywall went away without an unlock.
    case paywallDismissed(PaywallSource)

    // MARK: Swiping

    /// A stretch of swiping ended, with what happened in it (`SwipeTally`). One event instead of one per swipe.
    case feedSessionEnded(FeedSessionSummary)
    /// A free user ran out of swipes and the wall came up.
    case swipeWallShown(minutesToRefill: RefillWait)
    /// The last card was swiped and there were no more.
    case caughtUpReached
    /// Every item in the library has been reviewed: the confetti played on the Library tab. Again each time the
    /// library comes back to 100%.
    case libraryCompleted

    // MARK: Features

    /// A feature was used at the moment that counts: a filter or sort applied, a share started, a bundle card
    /// decided, an edit committed, the appearance changed.
    case featureUsed(TierFeature, access: FeatureUseAccess, focus: FocusTarget? = nil, sort: FeedSort? = nil)
    /// An edit went into the bin with a keep.
    case editCommitted(EditKind, savedBytes: Int64, viaTrial: Bool)
    /// A locked feature's paywall opened: tapped, or a swipe or edit that needed it.
    case lockedFeatureTapped(TierFeature)
    /// A free try of a locked feature was used, and how many are left today.
    case trialUseSpent(TierFeature, usesLeft: Int)
    /// Settings' "Replay tutorial".
    case tutorialReplayed

    // MARK: Coming back

    case remindersToggled(on: Bool, from: ReminderSource)
    /// What the system's notification permission came back as when reminders were turned on.
    case reminderPermissionResult(granted: Bool)
    /// A refill reminder was tapped. `line` is which of its kind's lines (`ReminderCopy`) it showed.
    case reminderOpened(ReminderKindValue, line: Int?)
    /// The system review prompt was asked for.
    case reviewPromptAsked

    /// The event's name in PostHog: `snake_case`, `object_action`. Stable: renaming one splits its history.
    var name: String {
        switch self {
        case .practice(.started): "practice_started"
        case .practice(.stepDone): "practice_step_done"
        case .practice(.finished): "practice_finished"
        case .practice(.left): "practice_left"
        case .tip(.shown, _): "tip_shown"
        case .tip(.dismissed, _): "tip_dismissed"
        case .tip(.featureUsed, _): "tip_feature_used"
        case .onboardingStepViewed: "onboarding_step_viewed"
        case .onboardingSpaceAnswered: "onboarding_space_answered"
        case .onboardingReasonAnswered: "onboarding_reason_answered"
        case .onboardingFavoritesAnswered: "onboarding_favorites_answered"
        case .photoAccessResult: "photo_access_result"
        case .onboardingCompleted: "onboarding_completed"
        case .firstSwipe: "first_swipe"
        case .firstPileCleared: "first_pile_cleared"
        case .pileOpened: "pile_opened"
        case .pileItemsKept: "pile_items_kept"
        case .pileClearConfirmed: "pile_clear_confirmed"
        case .pileClearCancelled: "pile_clear_cancelled"
        case .pileFullHit: "pile_full_hit"
        case .paywallShown: "paywall_shown"
        case .paywallPlanSelected: "paywall_plan_selected"
        case .purchaseStarted: "purchase_started"
        case .purchaseFinished: "purchase_finished"
        case .restoreFinished: "restore_finished"
        case .paywallDismissed: "paywall_dismissed"
        case .feedSessionEnded: "feed_session_ended"
        case .swipeWallShown: "swipe_wall_shown"
        case .caughtUpReached: "caught_up_reached"
        case .libraryCompleted: "library_completed"
        case .featureUsed: "feature_used"
        case .editCommitted: "edit_committed"
        case .lockedFeatureTapped: "locked_feature_tapped"
        case .trialUseSpent: "trial_use_spent"
        case .tutorialReplayed: "tutorial_replayed"
        case .remindersToggled: "reminders_toggled"
        case .reminderPermissionResult: "reminder_permission_result"
        case .reminderOpened: "reminder_opened"
        case .reviewPromptAsked: "review_prompt_asked"
        }
    }

    /// The event's properties. Only `EventValue`s, so only counts, bytes, booleans and enum raw values.
    var properties: [String: EventValue] {
        switch self {
        case .practice(.started), .practice(.finished), .pileFullHit, .caughtUpReached, .libraryCompleted,
             .tutorialReplayed, .reviewPromptAsked:
            [:]
        case .practice(.stepDone(let step)), .practice(.left(let step)):
            ["step": .token(PracticeStepValue(step))]
        case .tip(_, let tip):
            ["tip": .token(tip)]
        case .onboardingStepViewed(let step, let replay):
            ["step": .token(step), "replay": .bool(replay)]
        case .onboardingSpaceAnswered(let answers):
            ["answers": .tokens(answers)]
        case .onboardingReasonAnswered(let reason):
            ["reason": .token(reason)]
        case .onboardingFavoritesAnswered(let skip):
            ["skip": .bool(skip)]
        case .photoAccessResult(let result):
            ["result": .token(result)]
        case .onboardingCompleted(let upsellShown, let seconds):
            ["upsell_shown": .bool(upsellShown), "seconds": .int(seconds)]
        case .firstSwipe(let kind):
            ["card_kind": .token(kind)]
        case .firstPileCleared(let bytes, let items):
            ["bytes_freed": .bytes(bytes), "items_deleted": .int(items)]
        case .pileOpened(let items, let edits, let bytes):
            ["items": .int(items), "edits": .int(edits), "bytes_pending": .bytes(bytes)]
        case .pileItemsKept(let count):
            ["count": .int(count)]
        case .pileClearConfirmed(let clear):
            [
                "items_deleted": .int(clear.itemsDeleted),
                "edits_applied": .int(clear.editsApplied),
                "bytes_freed": .bytes(clear.bytesFreed),
                "bytes_freed_by_edits": .bytes(clear.bytesFreedByEdits),
                "lifetime_bytes_freed": .bytes(clear.lifetimeBytesFreed),
            ]
        case .pileClearCancelled(let items, let bytes):
            ["items": .int(items), "bytes_pending": .bytes(bytes)]
        case .paywallShown(let source, let feature):
            ["source": .token(source)].merging(feature.map { ["feature": .token($0)] } ?? [:]) { a, _ in a }
        case .paywallPlanSelected(let plan):
            ["plan": .token(plan)]
        case .purchaseStarted(let plan, let source):
            ["plan": .token(plan), "source": .token(source ?? .unknown)]
        case .purchaseFinished(let plan, let source, let result):
            ["plan": .token(plan), "source": .token(source ?? .unknown), "result": .token(result)]
        case .restoreFinished(let result):
            ["result": .token(result)]
        case .paywallDismissed(let source):
            ["source": .token(source)]
        case .feedSessionEnded(let summary):
            summary.properties
        case .swipeWallShown(let wait):
            ["minutes_to_refill": .token(wait)]
        case .featureUsed(let feature, let access, let focus, let sort):
            ["feature": .token(feature), "access": .token(access)]
                .merging(focus.map(FocusValue.properties(for:)) ?? [:]) { a, _ in a }
                .merging(sort.map { ["sort": .token($0)] } ?? [:]) { a, _ in a }
        case .editCommitted(let kind, let saved, let viaTrial):
            ["type": .token(kind), "saved_bytes": .bytes(saved), "via_trial": .bool(viaTrial)]
        case .lockedFeatureTapped(let feature):
            ["feature": .token(feature)]
        case .trialUseSpent(let feature, let left):
            ["feature": .token(feature), "uses_left": .int(left)]
        case .remindersToggled(let on, let from):
            ["on": .bool(on), "from": .token(from)]
        case .reminderPermissionResult(let granted):
            ["granted": .bool(granted)]
        case .reminderOpened(let kind, let line):
            ["kind": .token(kind)].merging(line.map { ["line": .int($0)] } ?? [:]) { a, _ in a }
        }
    }
}

/// A clear the library confirmed (`pile_clear_confirmed`), the north-star event: summing `bytesFreed` across
/// everyone gives "Bristle freed X GB".
struct PileClear: Equatable, Sendable {
    var itemsDeleted: Int
    /// Edited copies that replaced their originals.
    var editsApplied: Int
    /// Everything this clear freed, edits included.
    var bytesFreed: Int64
    /// The part of `bytesFreed` that came from edits.
    var bytesFreedByEdits: Int64
    var lifetimeBytesFreed: Int64
}

/// A property value. Built only from numbers, booleans and `EventToken`s, the app's own `String` enums: there's
/// no way to make one from a plain `String`, so typed text, names and identifiers can't become a property.
struct EventValue: Equatable, Sendable {
    enum Storage: Equatable, Sendable {
        case int(Int64)
        case bool(Bool)
        case token(String)
        case tokens([String])
    }

    let storage: Storage

    private init(_ storage: Storage) { self.storage = storage }

    static func int(_ value: Int) -> EventValue { EventValue(.int(Int64(value))) }
    static func bytes(_ value: Int64) -> EventValue { EventValue(.int(value)) }
    static func bool(_ value: Bool) -> EventValue { EventValue(.bool(value)) }
    static func token(_ value: some EventToken) -> EventValue {
        EventValue(.token(value.rawValue))
    }

    /// Sorted, so the same answers always send the same list.
    static func tokens<T: EventToken>(_ values: [T]) -> EventValue {
        EventValue(.tokens(values.map(\.rawValue).sorted()))
    }

    /// The value as the SDK takes it.
    var sdkValue: any Sendable {
        switch storage {
        case .int(let value): value
        case .bool(let value): value
        case .token(let value): value
        case .tokens(let values): values
        }
    }
}

/// An enum whose raw values may be sent as property values. Only the app's own fixed sets of names conform, never
/// a type whose values come from the user or the library (an id, a name, `Notification.Name`).
protocol EventToken: RawRepresentable where RawValue == String {}

extension SpaceAnswer: EventToken {}
extension ReasonAnswer: EventToken {}
extension FeatureTip: EventToken {}
extension TierFeature: EventToken {}
extension UnlockPlan.Kind: EventToken {}
extension FeedSort: EventToken {}
extension CleanupCategory: EventToken {}

extension [String: EventValue] {
    /// The properties as the SDK takes them.
    var sdkProperties: [String: Any] { mapValues { $0.sdkValue } }
}

// MARK: Property values

/// Onboarding's pages, as `onboarding_step_viewed` names them.
enum OnboardingStepValue: String, CaseIterable, Sendable, EventToken {
    case welcome, space, reason, favorites, access, library, reminders, practice, upsell
}

enum PhotoAccessValue: String, CaseIterable, Sendable, EventToken {
    case full, limited, denied, unknown

    init(_ access: LibraryAccess) {
        switch access {
        case .full: self = .full
        case .limited: self = .limited
        case .denied: self = .denied
        }
    }
}

/// A card's kind, without anything about its photos.
enum CardKind: String, CaseIterable, Sendable, EventToken {
    case photo, video, similar, batch, duplicates

    init(_ card: FeedCard) {
        switch card {
        case .photo: self = .photo
        case .video: self = .video
        case .similar: self = .similar
        case .batch: self = .batch
        case .duplicates: self = .duplicates
        }
    }
}

/// Where a paywall was opened from, so conversion can be split by entry point.
enum PaywallSource: String, CaseIterable, Sendable, EventToken {
    /// Out of free swipes.
    case swipeWall = "swipe_wall"
    /// A locked feature the user tried to use.
    case lockedFeature = "locked_feature"
    /// Onboarding's offer.
    case onboarding
    /// The offer after a free user's delete.
    case postDelete = "post_delete"
    /// Settings' Unlock.
    case settings
    /// A locked edit in the photo or video viewer.
    case preview
    /// Admin Tools, or a purchase with no paywall up.
    case unknown
}

enum PurchaseResult: String, CaseIterable, Sendable, EventToken {
    case purchased, pending, failed, cancelled
}

enum RestoreResult: String, CaseIterable, Sendable, EventToken {
    case restored, nothing, failed
}

/// Practice's cards, by name.
enum PracticeStepValue: String, CaseIterable, Sendable, EventToken {
    case delete, keep, later, undo

    init(_ step: PracticeDeck.Step) {
        switch step {
        case .delete: self = .delete
        case .keep: self = .keep
        case .later: self = .later
        case .undo: self = .undo
        }
    }
}

/// How a feature was used: available to this user (bought, or free on their plan), or on one of today's free tries.
enum FeatureUseAccess: String, CaseIterable, Sendable, EventToken {
    case unlocked, trial
}

/// The kind of edit, without anything about the video or photo.
enum EditKind: String, CaseIterable, Sendable, EventToken {
    case trim, compress, flatten
    /// Trimmed and compressed in one edit.
    case trimCompress = "trim_compress"

    init(_ edit: PendingEdit) {
        if edit.isFlatten {
            self = .flatten
        } else if edit.isTrimmed {
            self = edit.isCompressed ? .trimCompress : .trim
        } else {
            self = .compress
        }
    }
}

/// The feed's focus, by kind. A category focus also names the category (`focus_category`).
enum FocusValue: String, CaseIterable, Sendable, EventToken {
    case none, category, livePhotos = "live_photos", allVideos = "all_videos", accidental, blurry, documents
    case savedForLater = "saved_for_later", recentlyAdded = "recently_added"

    init(_ focus: FocusTarget?) {
        switch focus {
        case nil: self = .none
        case .category: self = .category
        case .allVideos: self = .allVideos
        case .livePhotos: self = .livePhotos
        case .accidental: self = .accidental
        case .blurry: self = .blurry
        case .documents: self = .documents
        case .savedForLater: self = .savedForLater
        case .recentlyAdded: self = .recentlyAdded
        }
    }

    static func properties(for focus: FocusTarget?) -> [String: EventValue] {
        var properties: [String: EventValue] = ["focus": .token(FocusValue(focus))]
        if case .category(let category) = focus { properties["focus_category"] = .token(category) }
        return properties
    }
}

/// How long until the next free swipe, bucketed.
enum RefillWait: String, CaseIterable, Sendable, EventToken {
    case under5m = "<5m"
    case from5To30m = "5-30m"
    case from30To60m = "30-60m"
    case from1To3h = "1-3h"
    case over3h = "3h+"
    case unknown

    init(until next: Date?, now: Date) {
        guard let next else { self = .unknown; return }
        let minutes = next.timeIntervalSince(now) / 60
        switch minutes {
        case ..<5: self = .under5m
        case ..<30: self = .from5To30m
        case ..<60: self = .from30To60m
        case ..<180: self = .from1To3h
        default: self = .over3h
        }
    }
}

/// Where reminders were turned on or off.
enum ReminderSource: String, CaseIterable, Sendable, EventToken {
    case onboarding, wall, settings
}

/// Which refill reminder was tapped.
enum ReminderKindValue: String, CaseIterable, Sendable, EventToken {
    /// Some swipes are back (`RefillReminder.nextID`).
    case refill
    /// All of them are (`RefillReminder.fullID`).
    case full

    /// The reminder with this notification id, or nil for anything else (Admin Tools' test copies included).
    init?(id: String) {
        switch id {
        case RefillReminder.nextID: self = .refill
        case RefillReminder.fullID: self = .full
        default: return nil
        }
    }
}

// MARK: Super properties

/// Properties sent with every event, so every chart can be split by them. Registered with the logger, and
/// again whenever one changes.
struct SuperProperties: Equatable, Sendable {
    enum Plan: String, Sendable, EventToken { case free, once, monthly }

    var plan: Plan
    var photoAccess: PhotoAccessValue
    var librarySize: LibrarySizeBucket
    var onboarded: Bool
    var remindersOn: Bool

    var properties: [String: EventValue] {
        [
            "plan": .token(plan),
            "photo_access": .token(photoAccess),
            "library_size": .token(librarySize),
            "onboarded": .bool(onboarded),
            "reminders_on": .bool(remindersOn),
        ]
    }
}

/// The library's size, bucketed so it can't single anyone out.
enum LibrarySizeBucket: String, CaseIterable, Sendable, EventToken {
    case under1k = "<1k"
    case from1kTo5k = "1k-5k"
    case from5kTo20k = "5k-20k"
    case from20kTo50k = "20k-50k"
    case over50k = "50k+"

    init(count: Int) {
        switch count {
        case ..<1000: self = .under1k
        case ..<5000: self = .from1kTo5k
        case ..<20000: self = .from5kTo20k
        case ..<50000: self = .from20kTo50k
        default: self = .over50k
        }
    }
}

/// Which kind of build sent an event (the `build` super property), so test data can be filtered out.
enum BuildChannel: String, CaseIterable, Sendable, EventToken {
    case debug, testflight, appstore

    init(_ environment: DistributionEnvironment) {
        switch environment {
        case .debug, .xcode: self = .debug
        case .testFlight: self = .testflight
        case .production: self = .appstore
        }
    }
}

// MARK: Event payloads used before analytics

/// What happened to a tip.
enum TipEvent: Equatable, Sendable {
    case shown
    /// Tapped or swiped away, or covered.
    case dismissed
    /// The feature was used, whether or not its tip ever showed.
    case featureUsed
}

/// How far someone got through onboarding's practice.
enum PracticeEvent: Equatable, Sendable {
    case started
    /// A card did what it asked for.
    case stepDone(PracticeDeck.Step)
    case finished
    /// The practice page was left before finishing (Back, or the app closed), and on which card.
    case left(PracticeDeck.Step)
}

// MARK: Loggers

/// Where product events go. `FeedViewModel.events` is the one place a logger plugs in.
protocol ProductEventLogging: Sendable {
    func log(_ event: ProductEvent)
    /// Sets the properties sent with every later event.
    func register(_ properties: SuperProperties)
    /// The user's "Share usage data" choice. Off, nothing more is sent.
    func setSharing(_ isOn: Bool)
}

extension ProductEventLogging {
    func register(_: SuperProperties) {}
    func setSharing(_: Bool) {}
}

/// Drops every event. Used by tests, mocks, previews, debug builds without Admin Tools' "Send analytics",
/// and any build without a project token.
struct NoProductEvents: ProductEventLogging {
    func log(_: ProductEvent) {}
}

/// The logger a launch that may send gets: it builds the real one (`make`, PostHog) only once sharing is on, so
/// a user who turned "Share usage data" off never has the SDK set up and nothing reaches PostHog at all, not
/// even its config request. Turning it on builds it then, with the super properties registered so far; turning
/// it off again opts the SDK out for the rest of the launch, and the next launch doesn't build it.
final class SwitchingProductEvents: ProductEventLogging, @unchecked Sendable {
    // Unchecked Sendable: every stored property is read and written under `lock`.
    private let lock = NSLock()
    private let make: @Sendable () -> any ProductEventLogging
    private var live: (any ProductEventLogging)?
    private var properties: SuperProperties?

    init(sharing: Bool, make: @escaping @Sendable () -> any ProductEventLogging) {
        self.make = make
        if sharing { live = make() }
    }

    func log(_ event: ProductEvent) {
        lock.withLock { live }?.log(event)
    }

    func register(_ properties: SuperProperties) {
        lock.withLock {
            self.properties = properties
            return live
        }?.register(properties)
    }

    func setSharing(_ isOn: Bool) {
        let (logger, pending): ((any ProductEventLogging)?, SuperProperties?) = lock.withLock {
            if isOn, live == nil {
                live = make()
                return (live, properties)
            }
            return (live, nil)
        }
        if let pending { logger?.register(pending) }
        logger?.setSharing(isOn)
    }
}

/// Decides whether this launch may send analytics at all (JUN-151). Pure, so `AnalyticsTests` can pin it.
enum AnalyticsPolicy {
    /// Never from tests (unit tests run inside the app) or the mock library (UI tests, previews), nor without
    /// a token. Debug builds only with Admin Tools' "Send analytics" on. Release builds, TestFlight included,
    /// always. The user's own opt-out is applied by the logger, not here, so turning it back on works at once.
    static func shouldSend(isDebug: Bool, isRunningTests: Bool, usesMock: Bool, adminSendOn: Bool, hasToken: Bool) -> Bool {
        guard hasToken, !isRunningTests, !usesMock else { return false }
        return !isDebug || adminSendOn
    }

    /// True under XCTest or Swift Testing, which host the unit tests in the app itself.
    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil || NSClassFromString("XCTestCase") != nil
    }
}

extension DefaultsKey {
    /// Settings' "Share usage data" (JUN-151). Unset means on.
    static let shareUsage = "shareUsage"
    /// Debug builds only: Admin Tools' "Send analytics". Release builds never read it.
    static let debugSendAnalytics = "debugSendAnalytics"
    /// Set once `first_swipe` has been sent, so it's sent once per install.
    static let analyticsFirstSwipeSent = "analyticsFirstSwipeSent"
    /// Set once `first_pile_cleared` has been sent.
    static let analyticsFirstClearSent = "analyticsFirstClearSent"
}
