import Foundation
import Testing
@testable import photo_swiper

/// Once's "Best value" tag and its comparison with Monthly (JUN-155). The month count comes from the
/// store's prices, never written by hand, and the tag hides whenever the claim wouldn't be true.
@MainActor
struct BestValueTests {
    /// Prices from strings: a `Decimal` float literal goes through `Double` and isn't exact.
    private func plans(once: String?, monthly: String?) -> [UnlockPlan] {
        var plans: [UnlockPlan] = []
        if let once { plans.append(UnlockPlan(kind: .once, displayPrice: "$" + once, price: Decimal(string: once)!)) }
        if let monthly { plans.append(UnlockPlan(kind: .monthly, displayPrice: "$" + monthly, price: Decimal(string: monthly)!)) }
        return plans
    }

    @Test func atTheShippedPricesOnceCostsLessThanTwoMonths() {
        #expect(UnlockCopy.bestValueLine(plans: plans(once: "9.99", monthly: "6.99")) == "Costs less than 2 months of Monthly.")
    }

    @Test func theCountFollowsThePrices() {
        #expect(UnlockCopy.bestValueLine(plans: plans(once: "9.99", monthly: "4.99")) == "Costs less than 3 months of Monthly.")
        #expect(UnlockCopy.bestValueLine(plans: plans(once: "29.99", monthly: "2.99")) == "Costs less than 11 months of Monthly.")
    }

    /// Exactly two months isn't "less than" two months.
    @Test func anExactMultipleCountsTheNextMonth() {
        #expect(UnlockCopy.bestValueLine(plans: plans(once: "13.98", monthly: "6.99")) == "Costs less than 3 months of Monthly.")
    }

    /// Under one month's price, "less than 1 month" would read oddly and sell nothing.
    @Test func onceCheaperThanAMonthHasNoLine() {
        #expect(UnlockCopy.bestValueLine(plans: plans(once: "4.99", monthly: "6.99")) == nil)
    }

    /// The same price as one month is still less than two.
    @Test func equalPricesStillCountTwoMonths() {
        #expect(UnlockCopy.bestValueLine(plans: plans(once: "6.99", monthly: "6.99")) == "Costs less than 2 months of Monthly.")
    }

    @Test func aMissingPlanHidesTheTag() {
        #expect(UnlockCopy.bestValueLine(plans: plans(once: "9.99", monthly: nil)) == nil)
        #expect(UnlockCopy.bestValueLine(plans: plans(once: nil, monthly: "6.99")) == nil)
        #expect(UnlockCopy.bestValueLine(plans: []) == nil)
    }

    @Test func aFreeMonthlyPriceHidesTheTag() {
        #expect(UnlockCopy.bestValueLine(plans: plans(once: "9.99", monthly: "0")) == nil)
    }

    @Test func theTagSaysBestValue() {
        #expect(UnlockCopy.bestValueTag == "Best value")
    }

    /// Once is picked when the paywall opens, whatever order the store lists the plans in.
    @Test func onceIsTheDefaultInAnyOrder() {
        let listed = plans(once: "9.99", monthly: "6.99")
        #expect(UnlockPlan.defaultPlan(in: listed)?.kind == .once)
        #expect(UnlockPlan.defaultPlan(in: listed.reversed())?.kind == .once)
        #expect(UnlockPlan.defaultPlan(in: plans(once: nil, monthly: "6.99"))?.kind == .monthly)
        #expect(UnlockPlan.defaultPlan(in: []) == nil)
    }
}
