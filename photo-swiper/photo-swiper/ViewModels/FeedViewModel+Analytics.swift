import Foundation

/// Product analytics (JUN-151): the narrow intents views use to report moments only they can see (an onboarding
/// page, the pile opening, a paywall coming and going), and the helpers the view model's own intents log through.
/// Views never touch the logger. What's sent, and what never is, is in `ProductEvents.swift`.
extension FeedViewModel {
    /// An onboarding page came up. Welcome, the two questions and photo access are steps only the view knows.
    func noteOnboardingPage(_ step: OnboardingStepValue) {
        analytics.viewedOnboardingStep(step, reason: onboardingReason, space: onboardingSpaceAnswers)
    }

    /// The pile came up, with what was waiting in it.
    func pileOpened() {
        analytics.log(.pileOpened(items: pendingItems.count, edits: pendingEdits.count, bytesPending: pendingBytes + editSavedBytes))
    }

    /// A paywall came up, from `source`. A locked feature's paywall names the feature.
    func paywallAppeared(_ source: PaywallSource) {
        analytics.paywallShown(source, feature: lockedPrompt?.feature)
    }

    /// The paywall from `source` went away; only counted as dismissed if it didn't unlock.
    func paywallDisappeared(_ source: PaywallSource) {
        analytics.paywallClosed(source, unlocked: isUnlocked)
    }

    /// A plan was picked on the paywall.
    func notePlanSelected(_ plan: UnlockPlan.Kind) {
        analytics.log(.paywallPlanSelected(plan))
    }

    // MARK: Swiping

    /// The app went to the background: the stretch of swiping ends.
    func sceneBackgrounded() {
        endFeedSession(.backgrounded)
    }

    /// The user went to another tab: the stretch of swiping ends.
    func feedLeft() {
        endFeedSession(.leftFeed)
    }

    func endFeedSession(_ reason: FeedSessionEnd) {
        analytics.endFeedSession(reason, focus: feedFocus, sort: feedSort)
    }

    /// A real card was decided (`commit`): counted for the session, and for the features it used. A bundle
    /// card uses its feature; each edit is committed, uses its features (on a free try or not), and any free
    /// try it spent says how many are left today.
    func noteCommit(card: FeedCard, direction: SwipeDirection, edits: [LibraryItem.ID: PendingEdit], trialSpend: FreeTrials.Spend?) {
        analytics.swiped(direction, on: CardKind(card))
        if let feature = card.feature { analytics.log(.featureUsed(feature, access: .unlocked)) }
        let tried = Set(trialSpend?.features ?? [])
        for item in card.items {
            guard let edit = edits[item.id] else { continue }
            let features = TrialGate.features(of: edit)
            analytics.log(.editCommitted(EditKind(edit), savedBytes: edit.savedBytes(from: item.bytes),
                                         viaTrial: features.contains(where: tried.contains)))
            for feature in features {
                analytics.log(.featureUsed(feature, access: tried.contains(feature) ? .trial : .unlocked))
            }
        }
        for feature in trialSpend?.features ?? [] {
            analytics.log(.trialUseSpent(feature, usesLeft: trials.remaining(feature)))
        }
    }

    // MARK: Reminders

    /// A refill reminder was tapped and opened the feed.
    func reminderOpened(id: String) {
        analytics.reminderOpened(id: id)
    }

    /// Registers the super properties sent with every event, if any changed.
    func refreshAnalyticsContext() {
        let plan: SuperProperties.Plan = !isUnlocked ? .free : isSubscribed ? .monthly : .once
        // Unknown until onboarding's Allow has been tapped; `access` only starts out as `.full`.
        let photoAccess: PhotoAccessValue = analytics.isOnboarded ? PhotoAccessValue(access) : .unknown
        analytics.register(SuperProperties(plan: plan, photoAccess: photoAccess,
                                           librarySize: LibrarySizeBucket(count: stats.totalItems),
                                           onboarded: analytics.isOnboarded, remindersOn: isRemindersOptedIn))
    }

    /// A clear the library confirmed: `deleted` whole items, edited originals replaced by copies that freed
    /// `replaced` each, `freed` in all. The first ever is also `first_pile_cleared`.
    func noteClear(deleted: Int, replaced: [Int64], freed: Int64) {
        let byEdits = replaced.reduce(0, +)
        analytics.log(.pileClearConfirmed(PileClear(itemsDeleted: deleted, editsApplied: replaced.count, bytesFreed: freed,
                                                    bytesFreedByEdits: byEdits, lifetimeBytesFreed: freedBytes)))
        // Everything ever freed is this clear's, so no earlier one was missed.
        analytics.once(DefaultsKey.analyticsFirstClearSent, isFirst: { freedBytes == freed },
                       .firstPileCleared(bytesFreed: freed, itemsDeleted: deleted + replaced.count))
        refreshAnalyticsContext()
    }
}

extension PurchaseResult {
    /// What a purchase came to, from what `SwipeGate` left behind: it reports only a Bool and the paywall status.
    init(bought: Bool, status: PaywallStatus) {
        if bought {
            self = .purchased
        } else {
            switch status {
            case .purchasePending: self = .pending
            case .purchaseFailed: self = .failed
            default: self = .cancelled
            }
        }
    }
}

extension RestoreResult {
    init(restored: Bool, status: PaywallStatus) {
        if restored {
            self = .restored
        } else {
            self = status == .nothingToRestore ? .nothing : .failed
        }
    }
}
