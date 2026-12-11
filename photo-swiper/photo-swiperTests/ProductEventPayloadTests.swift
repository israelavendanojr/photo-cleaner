import Foundation
import Testing
@testable import photo_swiper

/// Product analytics' payloads (JUN-151): every event's name and properties, which PostHog keeps history
/// under, so a rename here is a broken chart there. Pure: no SDK, no view model.
struct ProductEventPayloadTests {
    private static let clear = PileClear(itemsDeleted: 3, editsApplied: 1, bytesFreed: 900, bytesFreedByEdits: 200,
                                         lifetimeBytesFreed: 5000)

    /// One of every event, with the name and properties it must send.
    private static let expected: [(ProductEvent, String, [String: EventValue])] = [
        (.practice(.started), "practice_started", [:]),
        (.practice(.stepDone(.later)), "practice_step_done", ["step": .token(PracticeStepValue.later)]),
        (.practice(.finished), "practice_finished", [:]),
        (.practice(.left(.undo)), "practice_left", ["step": .token(PracticeStepValue.undo)]),
        (.tip(.shown, .bin), "tip_shown", ["tip": .token(FeatureTip.bin)]),
        (.tip(.dismissed, .bin), "tip_dismissed", ["tip": .token(FeatureTip.bin)]),
        (.tip(.featureUsed, .bin), "tip_feature_used", ["tip": .token(FeatureTip.bin)]),
        (.onboardingStepViewed(.access, replay: true), "onboarding_step_viewed",
         ["step": .token(OnboardingStepValue.access), "replay": .bool(true)]),
        (.onboardingSpaceAnswered([.videos, .blurry]), "onboarding_space_answered",
         ["answers": .tokens([SpaceAnswer.blurry, .videos])]),
        (.onboardingReasonAnswered(.iCloud), "onboarding_reason_answered", ["reason": .token(ReasonAnswer.iCloud)]),
        (.onboardingFavoritesAnswered(skip: false), "onboarding_favorites_answered", ["skip": .bool(false)]),
        (.photoAccessResult(.limited), "photo_access_result", ["result": .token(PhotoAccessValue.limited)]),
        (.onboardingCompleted(upsellShown: true, seconds: 42), "onboarding_completed",
         ["upsell_shown": .bool(true), "seconds": .int(42)]),
        (.firstSwipe(.similar), "first_swipe", ["card_kind": .token(CardKind.similar)]),
        (.firstPileCleared(bytesFreed: 900, itemsDeleted: 4), "first_pile_cleared",
         ["bytes_freed": .bytes(900), "items_deleted": .int(4)]),
        (.pileOpened(items: 2, edits: 1, bytesPending: 300), "pile_opened",
         ["items": .int(2), "edits": .int(1), "bytes_pending": .bytes(300)]),
        (.pileItemsKept(count: 2), "pile_items_kept", ["count": .int(2)]),
        (.pileClearConfirmed(clear), "pile_clear_confirmed", [
            "items_deleted": .int(3), "edits_applied": .int(1), "bytes_freed": .bytes(900),
            "bytes_freed_by_edits": .bytes(200), "lifetime_bytes_freed": .bytes(5000),
        ]),
        (.pileClearCancelled(items: 2, bytesPending: 300), "pile_clear_cancelled",
         ["items": .int(2), "bytes_pending": .bytes(300)]),
        (.pileFullHit, "pile_full_hit", [:]),
        (.paywallShown(.lockedFeature, feature: .feedSort), "paywall_shown",
         ["source": .token(PaywallSource.lockedFeature), "feature": .token(TierFeature.feedSort)]),
        (.paywallShown(.swipeWall, feature: nil), "paywall_shown", ["source": .token(PaywallSource.swipeWall)]),
        (.paywallPlanSelected(.monthly), "paywall_plan_selected", ["plan": .token(UnlockPlan.Kind.monthly)]),
        (.purchaseStarted(.once, source: .settings), "purchase_started",
         ["plan": .token(UnlockPlan.Kind.once), "source": .token(PaywallSource.settings)]),
        (.purchaseFinished(.once, source: nil, result: .pending), "purchase_finished",
         ["plan": .token(UnlockPlan.Kind.once), "source": .token(PaywallSource.unknown), "result": .token(PurchaseResult.pending)]),
        (.restoreFinished(.nothing), "restore_finished", ["result": .token(RestoreResult.nothing)]),
        (.paywallDismissed(.postDelete), "paywall_dismissed", ["source": .token(PaywallSource.postDelete)]),
        (.swipeWallShown(minutesToRefill: .from1To3h), "swipe_wall_shown", ["minutes_to_refill": .token(RefillWait.from1To3h)]),
        (.caughtUpReached, "caught_up_reached", [:]),
        (.libraryCompleted, "library_completed", [:]),
        (.featureUsed(.feedFilters, access: .unlocked, focus: .allVideos), "feature_used",
         ["feature": .token(TierFeature.feedFilters), "access": .token(FeatureUseAccess.unlocked), "focus": .token(FocusValue.allVideos)]),
        (.featureUsed(.feedSort, access: .unlocked, sort: .oldest), "feature_used",
         ["feature": .token(TierFeature.feedSort), "access": .token(FeatureUseAccess.unlocked), "sort": .token(FeedSort.oldest)]),
        (.featureUsed(.videoTrimmer, access: .trial), "feature_used",
         ["feature": .token(TierFeature.videoTrimmer), "access": .token(FeatureUseAccess.trial)]),
        (.editCommitted(.trimCompress, savedBytes: 1234, viaTrial: true), "edit_committed",
         ["type": .token(EditKind.trimCompress), "saved_bytes": .bytes(1234), "via_trial": .bool(true)]),
        (.lockedFeatureTapped(.sharing), "locked_feature_tapped", ["feature": .token(TierFeature.sharing)]),
        (.trialUseSpent(.livePhotoFlatten, usesLeft: 2), "trial_use_spent",
         ["feature": .token(TierFeature.livePhotoFlatten), "uses_left": .int(2)]),
        (.tutorialReplayed, "tutorial_replayed", [:]),
        (.remindersToggled(on: true, from: .settings), "reminders_toggled", ["on": .bool(true), "from": .token(ReminderSource.settings)]),
        (.reminderPermissionResult(granted: false), "reminder_permission_result", ["granted": .bool(false)]),
        (.reminderOpened(.full, line: 2), "reminder_opened", ["kind": .token(ReminderKindValue.full), "line": .int(2)]),
        (.reminderOpened(.refill, line: nil), "reminder_opened", ["kind": .token(ReminderKindValue.refill)]),
        (.reviewPromptAsked, "review_prompt_asked", [:]),
    ]

    @Test func everyEventHasItsNameAndProperties() {
        for (event, name, properties) in Self.expected {
            #expect(event.name == name, "\(event)")
            #expect(event.properties == properties, "\(event)")
        }
    }

    /// Names are `snake_case` and every one is distinct across cases that mean different things.
    @Test func namesAreSnakeCase() {
        for (event, _, _) in Self.expected {
            #expect(event.name.allSatisfy { $0.isLowercase || $0 == "_" }, "\(event.name)")
        }
    }

    /// Raw values PostHog filters on. Renaming one splits the history.
    @Test func propertyValuesAreStable() {
        #expect(PaywallSource.allCases.map(\.rawValue) ==
            ["swipe_wall", "locked_feature", "onboarding", "post_delete", "settings", "preview", "unknown"])
        #expect(OnboardingStepValue.allCases.map(\.rawValue) ==
            ["welcome", "space", "reason", "favorites", "access", "library", "reminders", "practice", "upsell"])
        #expect(LibrarySizeBucket.allCases.map(\.rawValue) == ["<1k", "1k-5k", "5k-20k", "20k-50k", "50k+"])
        #expect(CardKind.allCases.map(\.rawValue) == ["photo", "video", "similar", "batch", "duplicates"])
        #expect(FeedSessionEnd.allCases.map(\.rawValue) == ["backgrounded", "out_of_swipes", "caught_up", "left_feed"])
        #expect(EditKind.allCases.map(\.rawValue) == ["trim", "compress", "flatten", "trim_compress"])
        #expect(ReminderKindValue(id: RefillReminder.nextID) == .refill)
        #expect(ReminderKindValue(id: RefillReminder.fullID) == .full)
        #expect(ReminderKindValue(id: RefillReminder.testIDPrefix + RefillReminder.nextID) == nil, "Admin Tools' test copies aren't counted")
    }

    /// Only numbers, booleans and enum raw values reach the SDK: nothing a user typed, and no identifier.
    @Test func propertiesAreOnlyAllowedTypes() {
        for (event, _, _) in Self.expected {
            for (key, value) in event.properties.sdkProperties {
                let allowed = value is Int64 || value is Bool || value is String || value is [String]
                #expect(allowed, "\(event.name).\(key)")
            }
        }
    }

    /// The reason event carries the answer only, however much was typed for "Other".
    @Test func reasonNeverCarriesTheTypedDetail() {
        let event = ProductEvent.onboardingReasonAnswered(.other)
        #expect(event.properties == ["reason": .token(ReasonAnswer.other)])
    }

    private static let buckets = [
        (0, "<1k"), (999, "<1k"), (1000, "1k-5k"), (4999, "1k-5k"), (5000, "5k-20k"),
        (19999, "5k-20k"), (20000, "20k-50k"), (49999, "20k-50k"), (50000, "50k+"), (400_000, "50k+"),
    ]

    @Test(arguments: buckets)
    func librarySizeIsBucketed(count: Int, bucket: String) {
        #expect(LibrarySizeBucket(count: count).rawValue == bucket)
    }

    @Test func buildChannelFollowsWhereTheAppCameFrom() {
        #expect(BuildChannel(.debug) == .debug)
        #expect(BuildChannel(.xcode) == .debug)
        #expect(BuildChannel(.testFlight) == .testflight)
        #expect(BuildChannel(.production) == .appstore)
    }

    @Test func superPropertiesNameEveryProperty() {
        let properties = SuperProperties(plan: .monthly, photoAccess: .limited, librarySize: .from5kTo20k,
                                         onboarded: true, remindersOn: false)
        #expect(properties.properties == [
            "plan": .token(SuperProperties.Plan.monthly), "photo_access": .token(PhotoAccessValue.limited),
            "library_size": .token(LibrarySizeBucket.from5kTo20k), "onboarded": .bool(true), "reminders_on": .bool(false),
        ])
    }

    @Test func purchaseResultsComeFromTheGateStatus() {
        #expect(PurchaseResult(bought: true, status: .idle) == .purchased)
        #expect(PurchaseResult(bought: false, status: .purchasePending) == .pending)
        #expect(PurchaseResult(bought: false, status: .purchaseFailed) == .failed)
        #expect(PurchaseResult(bought: false, status: .idle) == .cancelled)
        #expect(RestoreResult(restored: true, status: .restored) == .restored)
        #expect(RestoreResult(restored: false, status: .nothingToRestore) == .nothing)
        #expect(RestoreResult(restored: false, status: .restoreFailed) == .failed)
    }

    // MARK: Policy

    @Test func onlyAllowedLaunchesSend() {
        func send(debug: Bool = false, tests: Bool = false, mock: Bool = false, admin: Bool = false, token: Bool = true) -> Bool {
            AnalyticsPolicy.shouldSend(isDebug: debug, isRunningTests: tests, usesMock: mock, adminSendOn: admin, hasToken: token)
        }
        #expect(send())
        #expect(!send(token: false))
        #expect(!send(tests: true))
        #expect(!send(mock: true))
        #expect(!send(debug: true))
        #expect(send(debug: true, admin: true))
        #expect(!send(debug: true, tests: true, admin: true))
        #expect(!send(debug: true, mock: true, admin: true))
        #expect(!send(debug: true, admin: true, token: false))
    }

    /// Unit tests run inside the app, so this is what keeps them from ever sending.
    @Test func testsAreDetected() {
        #expect(AnalyticsPolicy.isRunningTests)
    }
}
