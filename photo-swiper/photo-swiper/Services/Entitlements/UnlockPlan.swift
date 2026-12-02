import Foundation

/// One way to pay for the unlock, as the paywall offers it. Either one unlocks everything; they differ
/// only in how they're billed.
struct UnlockPlan: Equatable, Identifiable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        /// The lifetime unlock, bought once.
        case once
        /// The same unlock, renewed each month.
        case monthly
    }

    let kind: Kind
    /// The store's localized price, e.g. "$9.99". Never written by hand.
    let displayPrice: String
    /// The same price as a number (StoreKit's `Product.price`), for comparing plans: Once's "Best value"
    /// line counts how many months of Monthly it costs less than (`UnlockCopy.bestValueLine`).
    let price: Decimal

    var id: Kind { kind }

    /// The plan picked when the paywall opens: Once, whatever order the store lists them in, or the
    /// only plan there is.
    static func defaultPlan(in plans: [UnlockPlan]) -> UnlockPlan? {
        plans.first { $0.kind == .once } ?? plans.first
    }
}
