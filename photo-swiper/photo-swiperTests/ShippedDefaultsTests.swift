import Foundation
import Testing
@testable import photo_swiper

/// JUN-128: the defaults the build ships with come from `ShippedDefaults.json` in the app bundle. A
/// missing or broken file fails here, never quietly falls back to older values. `make import-defaults`
/// runs this suite to check an export from Admin Tools.
@MainActor
struct ShippedDefaultsTests {
    private func bundledData() throws -> Data {
        let url = try #require(Bundle.main.url(forResource: ShippedDefaults.fileName, withExtension: "json"),
                               "ShippedDefaults.json is missing from the app bundle")
        return try Data(contentsOf: url)
    }

    /// The bundled file as a mutable JSON object, to break one thing at a time.
    private func bundledJSON() throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: bundledData()) as? [String: Any])
    }

    private func data(_ json: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: json)
    }

    private func problems(_ json: [String: Any]) throws -> [String] {
        let data = try data(json)
        do {
            _ = try ShippedDefaults.decode(data)
            return []
        } catch {
            return error.messages
        }
    }

    // MARK: The bundled file

    @Test func theBundledFileDecodes() throws {
        let decoded = try ShippedDefaults.decode(bundledData())
        #expect(decoded == ShippedDefaults.bundled)
    }

    @Test func everyValueIsInItsRange() throws {
        let json = try bundledJSON()
        func check<T: AdminTunable & CaseIterable>(_ section: String, _: T.Type) throws {
            let values = try #require(json[section] as? [String: Int], "\(section) is missing")
            #expect(Set(values.keys) == Set(T.allCases.map(\.rawValue)), "\(section) has every value and nothing else")
            for tunable in T.allCases {
                let value = try #require(values[tunable.rawValue])
                #expect(tunable.range.contains(value), "\(section).\(tunable.rawValue) = \(value) is outside \(tunable.range)")
            }
        }
        try check("freeTier", FreeTierTunable.self)
        try check("topCategories", TopCategoriesTunable.self)
        try check("compression", CompressionTunable.self)
        try check("tips", TipTunable.self)
        try check("trials", TrialTunable.self)
    }

    @Test func everyFeatureIsPresentForBothPlans() throws {
        let features = try #require(try bundledJSON()["featureAvailability"] as? [String: [String: String]])
        #expect(Set(features.keys) == Set(TierFeature.allCases.map(\.rawValue)))
        for (feature, plans) in features {
            #expect(Set(plans.keys) == Set(Plan.allCases.map(\.rawValue)), "\(feature) has free and paid")
            #expect(plans.values.allSatisfy { FeatureAccess(rawValue: $0) != nil }, "\(feature) uses off, locked or unlocked")
        }
    }

    /// JUN-153: Appearance works for everyone as shipped; only Developer mode locks it.
    @Test func appearanceShipsUnlockedOnBothPlans() {
        #expect(ShippedDefaults.bundled.features[.appearance] == PlanAccess(free: .unlocked, paid: .unlocked))
    }

    @Test func theStandardSetsReadTheFile() {
        let shipped = ShippedDefaults.bundled
        #expect(FreeTierLimits.standard == shipped.freeTier)
        #expect(SwipeAllowance.Tunables.standard == shipped.freeTier.allowance)
        #expect([TierFeature: PlanAccess].standard == shipped.features)
        #expect(TopCategoriesLimits.standard == shipped.topCategories)
        #expect(CompressionLevels.standard == shipped.compression)
        #expect(TipSettings.standard == shipped.tips)
        #expect(TrialLimits.standard == shipped.trials)
    }

    @Test func refillSoonOnlyChangesTheInterval() {
        #expect(SwipeAllowance.Tunables.refillSoon.refillInterval == 60)
        #expect(SwipeAllowance.Tunables.refillSoon.cap == SwipeAllowance.Tunables.standard.cap)
        #expect(SwipeAllowance.Tunables.refillSoon.refillAmount == SwipeAllowance.Tunables.standard.refillAmount)
    }

    // MARK: Checks

    @Test func brokenJSONIsRejected() {
        #expect(throws: ShippedDefaults.Problems.self) { try ShippedDefaults.decode(Data("{ not json".utf8)) }
        #expect(throws: ShippedDefaults.Problems.self) { try ShippedDefaults.decode(Data("[1, 2]".utf8)) }
    }

    @Test func anUnknownKeyIsRejected() throws {
        var json = try bundledJSON()
        json["extra"] = 1
        #expect(try problems(json).contains { $0.contains("extra") })

        json = try bundledJSON()
        var tier = try #require(json["freeTier"] as? [String: Int])
        tier["swipeCapp"] = 20
        json["freeTier"] = tier
        #expect(try problems(json).contains { $0.contains("swipeCapp") })
    }

    @Test func aMissingValueIsRejected() throws {
        var json = try bundledJSON()
        var compression = try #require(json["compression"] as? [String: Int])
        compression["audioKbps"] = nil
        json["compression"] = compression
        #expect(try problems(json).contains { $0.contains("audioKbps") })

        json = try bundledJSON()
        var features = try #require(json["featureAvailability"] as? [String: [String: String]])
        features["sharing"] = nil
        json["featureAvailability"] = features
        #expect(try problems(json).contains { $0.contains("sharing") })

        json = try bundledJSON()
        json["topCategories"] = nil
        #expect(try problems(json).contains { $0.contains("topCategories") })
    }

    @Test func aValueOutsideItsRangeIsRejected() throws {
        var json = try bundledJSON()
        var tier = try #require(json["freeTier"] as? [String: Int])
        tier["swipeCap"] = 0
        json["freeTier"] = tier
        #expect(try problems(json).contains { $0.contains("swipeCap") })

        json = try bundledJSON()
        var trials = try #require(json["trials"] as? [String: Int])
        trials["videoTrimmer"] = 21
        json["trials"] = trials
        #expect(try problems(json).contains { $0.contains("trials.videoTrimmer") })

        json = try bundledJSON()
        json["trials"] = nil
        #expect(try problems(json).contains { $0.contains("trials") }, "An older file without trials is refused, not defaulted")
    }

    @Test func aValueOfTheWrongTypeIsRejected() throws {
        var json = try bundledJSON()
        var tier = try #require(json["freeTier"] as? [String: Any])
        tier["swipeCap"] = 20.5
        tier["refillAmount"] = true
        tier["freeBinMB"] = "1000"
        json["freeTier"] = tier
        let found = try problems(json)
        #expect(found.contains { $0.contains("swipeCap") })
        #expect(found.contains { $0.contains("refillAmount") })
        #expect(found.contains { $0.contains("freeBinMB") })
    }

    @Test func aBadAccessIsRejected() throws {
        var json = try bundledJSON()
        var features = try #require(json["featureAvailability"] as? [String: [String: String]])
        features["duplicates"] = ["free": "maybe", "paid": "unlocked"]
        json["featureAvailability"] = features
        #expect(try problems(json).contains { $0.contains("duplicates") })

        features["duplicates"] = ["free": "unlocked"]
        json["featureAvailability"] = features
        #expect(try problems(json).contains { $0.contains("duplicates") && $0.contains("paid") })
    }

    @Test func anUnknownVersionIsRejected() throws {
        var json = try bundledJSON()
        json["version"] = 2
        #expect(try problems(json).contains { $0.contains("version") })
    }

    @Test func everyProblemIsReportedAtOnce() throws {
        var json = try bundledJSON()
        json["extra"] = 1
        json["version"] = 9
        #expect(try problems(json).count == 2)
    }
}
