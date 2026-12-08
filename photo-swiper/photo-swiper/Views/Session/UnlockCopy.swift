import Foundation

/// The words on the paywall, kept together because they sit next to a price: what the unlock includes and
/// how each plan is billed should only change on purpose. Pure, so the tests can pin them.
enum UnlockCopy {
    struct Benefit: Equatable {
        let systemImage: String
        let title: String
        let detail: String
    }

    static let headline = "Clear without limits."

    static let supporting = "Everything in the free version, with no waiting and no cap on your pile."

    /// What the unlock adds, besides the premium features. These are claims about the purchase, and each is true in code: free swipes
    /// are metered and refill (`SwipeGate.canSwipe`), and the free pile is capped (`SwipeGate.pileLimitBytes`).
    /// Don't add one without checking it the same way: grouped cards, for one, are free too.
    static let benefits: [Benefit] = [
        Benefit(systemImage: "infinity", title: "Unlimited swipes", detail: "No waiting for more to arrive."),
        Benefit(systemImage: "trash", title: "No pile limit", detail: "Clear as much as you like in one go."),
    ]

    /// The benefit rows, top to bottom: "Premium features" first when something is locked on free
    /// (`FeatureAvailabilityTunables.lockedOnFree`), then the two that are always true.
    static func benefits(locked: [TierFeature]) -> [Benefit] {
        (premiumFeatures(locked).map { [$0] } ?? []) + benefits
    }

    /// The row naming what free users can see but not use, e.g. "Feed filters, feed sort and Top
    /// categories." Built from the features' access rather than written out, so it stays true when
    /// Admin Tools changes one. Nil when nothing is locked.
    static func premiumFeatures(_ locked: [TierFeature]) -> Benefit? {
        guard !locked.isEmpty else { return nil }
        var names = locked.map(listName)
        names[0] = names[0].prefix(1).uppercased() + names[0].dropFirst()
        let list = names.count == 1
            ? names[0]
            : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        return Benefit(systemImage: "sparkles", title: "Premium features", detail: list + ".")
    }

    /// A feature's name in the middle of a sentence. Named parts of the app keep their capitals.
    private static func listName(_ feature: TierFeature) -> String {
        switch feature {
        case .similarShots: "similar shots"
        case .duplicates: "duplicates"
        case .screenshotBatches: "screenshot batches"
        case .videoTrimmer: "Video Trimmer"
        case .videoCompression: "Video Compression"
        case .livePhotoFlatten: "Live Photo flatten"
        case .feedFilters: "feed filters"
        case .feedSort: "feed sort"
        case .topCategories: "Top categories"
        case .sharing: "sharing"
        case .appearance: "light mode"
        }
    }

    /// The tag on Once's card, shown only with `bestValueLine`.
    static let bestValueTag = "Best value"

    /// Once's line under the tag, e.g. "Costs less than 2 months of Monthly.", worked out from the
    /// store's prices: the fewest months of Monthly that cost more than Once. Nil, and no tag, unless
    /// both plans are listed and that's at least two months, so the claim is always true and worth making.
    static func bestValueLine(plans: [UnlockPlan]) -> String? {
        guard let once = plans.first(where: { $0.kind == .once }),
              let monthly = plans.first(where: { $0.kind == .monthly }),
              monthly.price > 0 else { return nil }
        var ratio = once.price / monthly.price
        var whole = Decimal()
        NSDecimalRound(&whole, &ratio, 0, .down)
        let months = NSDecimalNumber(decimal: whole).intValue + 1
        guard months >= 2 else { return nil }
        return "Costs less than \(months) months of Monthly."
    }

    /// A plan card's name.
    static func title(for plan: UnlockPlan.Kind) -> String {
        switch plan {
        case .once: "Once"
        case .monthly: "Monthly"
        }
    }

    /// What follows the price on a plan card, if anything.
    static func priceSuffix(for plan: UnlockPlan.Kind) -> String? {
        switch plan {
        case .once: nil
        case .monthly: "/ month"
        }
    }

    /// A plan card's one line on how it's paid.
    static func detail(for plan: UnlockPlan.Kind) -> String {
        switch plan {
        case .once: "Pay one time. Yours for good."
        case .monthly: "Renews each month. Cancel anytime."
        }
    }

    /// The buy button, which names the plan and its price.
    static func buttonTitle(for plan: UnlockPlan) -> String {
        switch plan.kind {
        case .once: "Unlock for \(plan.displayPrice)"
        case .monthly: "Subscribe for \(plan.displayPrice) / month"
        }
    }

    /// The buy button as VoiceOver reads it: the price and how it's billed, in one go.
    static func buttonAccessibilityLabel(for plan: UnlockPlan) -> String {
        switch plan.kind {
        case .once: "Unlock for \(plan.displayPrice), one-time purchase"
        case .monthly: "Subscribe for \(plan.displayPrice) a month, renews monthly until cancelled"
        }
    }

    /// How the chosen plan is billed, said once, under the buy button.
    static func billingNote(for plan: UnlockPlan) -> String {
        switch plan.kind {
        case .once: "One-time purchase. No renewals."
        case .monthly: "\(subscriptionName): \(plan.displayPrice) per month, renewing automatically until you cancel in your Apple Account settings."
        }
    }

    /// The subscription's name, as the App Store lists it. App Review wants it beside the price and period.
    static var subscriptionName: String { "\(AppInfo.name) Monthly" }

    /// Settings, once unlocked: which plan is doing it.
    static func unlockedTitle(subscribed: Bool) -> String {
        subscribed ? "Subscribed monthly · thanks for supporting \(AppInfo.name)" : "Unlocked · thanks for supporting \(AppInfo.name)"
    }

    /// Settings' row for a subscriber. It doesn't say "renews": they may already have cancelled.
    static let manageSubscriptionDetail = "Change or cancel in your Apple Account."

    /// Settings' row that opens the paywall. It names the one-time price only when the store has given one.
    static func settingsTitle(plans: [UnlockPlan]) -> String {
        guard let once = plans.first(where: { $0.kind == .once }) else { return "Unlock \(AppInfo.name)" }
        return buttonTitle(for: once)
    }

    /// In place of the plans when the store hasn't listed any.
    static let plansLoading = "Loading prices…"
    static let plansUnavailable = "Couldn't load prices from the App Store."
    static let plansRetry = "Try again"

    /// The line under the buttons after a purchase or restore that didn't unlock. Nil while idle,
    /// working, or once it worked (the screen closes itself then).
    static func message(for status: PaywallStatus) -> String? {
        switch status {
        // Not "you weren't charged": a purchase can be taken and still fail to unlock here.
        case .purchaseFailed: "The purchase didn't go through. If you were charged, use Restore."
        case .purchasePending: "Waiting for approval. You'll be unlocked as soon as it's approved."
        case .nothingToRestore: "We couldn't find an earlier purchase to restore."
        case .restoreFailed: "Couldn't reach the App Store. Try again in a moment."
        case .idle, .purchasing, .restoring, .restored: nil
        }
    }
}
