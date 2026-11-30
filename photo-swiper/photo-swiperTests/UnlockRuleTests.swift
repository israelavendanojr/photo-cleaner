import Foundation
import StoreKit
import Testing
@testable import photo_swiper

/// Which transactions unlock the app. `StoreKitEntitlementStoreTests` runs the same rule against a real
/// test session, but CI skips that suite, so the rule is pinned here on plain values.
struct UnlockRuleTests {
    @Test func onlyALiveTransactionOfOneOfOurProductsUnlocks() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func plan(_ id: String, revoked: Date? = nil, expires: Date? = nil, upgraded: Bool = false) -> UnlockPlan.Kind? {
            StoreKitEntitlementStore.unlockingPlan(productID: id, revokedAt: revoked, expiresAt: expires, isUpgraded: upgraded, now: now)
        }
        #expect(plan(StoreProducts.unlock) == .once)
        #expect(plan(StoreProducts.monthly, expires: now.addingTimeInterval(60)) == .monthly)
        #expect(plan(StoreProducts.monthly, expires: now) == nil, "Over the moment it ends")
        #expect(plan(StoreProducts.monthly, expires: now.addingTimeInterval(-1)) == nil)
        #expect(plan(StoreProducts.monthly, revoked: now, expires: now.addingTimeInterval(60)) == nil, "Refunded")
        #expect(plan(StoreProducts.unlock, revoked: now) == nil)
        #expect(plan(StoreProducts.monthly, expires: now.addingTimeInterval(60), upgraded: true) == nil)
        #expect(plan("com.example.other") == nil)
    }

    @Test func eachPlanHasItsOwnProduct() {
        #expect(StoreProducts.id(for: .once) == "com.israelavendanojr.photo_swiper.unlock", "Permanent: purchases are tied to it")
        #expect(StoreProducts.id(for: .monthly) == "com.israelavendanojr.photo_swiper.monthly")
        for plan in UnlockPlan.Kind.allCases {
            #expect(StoreProducts.plan(for: StoreProducts.id(for: plan)) == plan)
        }
    }

    /// Xcode serves `Products.storekit`, and App Store Connect must hold the same products
    /// (`docs/app-store-connect.md`). `StoreKitEntitlementStoreTests` reads the file too, but CI skips that
    /// suite, so a typo in either file would otherwise go unnoticed: the paywall would list no plans.
    @Test func theStoreKitConfigurationSellsExactlyOurProducts() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Products.storekit")
        let config = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let oneTime = config["products"] as? [[String: Any]] ?? []
        let groups = config["subscriptionGroups"] as? [[String: Any]] ?? []
        let subscriptions = groups.flatMap { $0["subscriptions"] as? [[String: Any]] ?? [] }

        #expect(oneTime.compactMap { $0["productID"] as? String } == [StoreProducts.unlock])
        #expect(oneTime.first?["type"] as? String == "NonConsumable")
        #expect(subscriptions.compactMap { $0["productID"] as? String } == [StoreProducts.monthly])
        #expect(groups.first?["name"] as? String == "Bristle Unlock")
        // What the paywall's copy promises, so `matchesMonthlyCopy` lists it.
        #expect(subscriptions.first?["recurringSubscriptionPeriod"] as? String == "P1M")
        #expect(subscriptions.first?["introductoryOffer"] is NSNull, "No introductory offer")
    }

    /// App Store Connect rejects any other character in a product ID, so a hyphen like the bundle ID's
    /// means a product that can never exist there, and a paywall with no prices (JUN-129).
    @Test func productIDsUseOnlyCharactersAppStoreConnectAllows() {
        for id in StoreProducts.all {
            #expect(id.wholeMatch(of: /[A-Za-z0-9._]+/) != nil, "\(id)")
        }
    }

    @Test func theLifetimeUnlockOutranksASubscription() {
        #expect(StoreKitEntitlementStore.activePlan(among: [.once, .monthly]) == .once)
        #expect(StoreKitEntitlementStore.activePlan(among: [.monthly]) == .monthly)
        #expect(StoreKitEntitlementStore.activePlan(among: [.once]) == .once)
        #expect(StoreKitEntitlementStore.activePlan(among: []) == nil)
    }

    @Test func aSubscriptionIsCheckedAgainJustAfterItEnds() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let end = now.addingTimeInterval(3_600)
        #expect(StoreKitEntitlementStore.nextCheck(end: end, now: now) == end.addingTimeInterval(1))
    }

    /// Past its end but still entitled is a billing grace period, or a renewal that hasn't arrived:
    /// look again later, don't lock and don't spin.
    @Test func aSubscriptionPastItsEndIsCheckedAgainLater() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let later = now.addingTimeInterval(StoreKitEntitlementStore.recheckInterval)
        #expect(StoreKitEntitlementStore.nextCheck(end: now.addingTimeInterval(-60), now: now) == later)
        #expect(StoreKitEntitlementStore.nextCheck(end: now, now: now) == later)
    }

    /// The paywall says "per month" and nothing about a trial, so only that subscription is listed.
    @Test func onlyAPlainMonthlySubscriptionMatchesTheCopy() {
        func matches(_ period: Product.SubscriptionPeriod, offer: Bool = false) -> Bool {
            StoreKitEntitlementStore.matchesMonthlyCopy(period: period, hasIntroductoryOffer: offer)
        }
        #expect(matches(.monthly))
        #expect(!matches(.monthly, offer: true))
        #expect(!matches(.yearly))
        #expect(!matches(.weekly))
        #expect(!matches(.everyThreeMonths))
    }
}

struct DebugEntitlementStoreTests {
    @MainActor private func makeDefaults() -> UserDefaults {
        let name = "DebugEntitlementStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @MainActor @Test func aStandInPurchaseRemembersItsPlanAndRelockingForgetsIt() async {
        let store = DebugEntitlementStore(defaults: makeDefaults(), delay: .zero)
        #expect(store.activePlan == nil)

        #expect(await store.purchase(.monthly) == .purchased)
        #expect(store.isUnlocked)
        #expect(store.activePlan == .monthly)

        store.setUnlocked(false)
        #expect(!store.isUnlocked)
        #expect(store.activePlan == nil)
    }

    @MainActor @Test func theStandInStoreListsBothPlans() {
        let store = DebugEntitlementStore(defaults: makeDefaults(), delay: .zero)
        #expect(store.plans.map(\.kind) == [.once, .monthly])
    }
}
