import Foundation

/// The defaults this build ships with (JUN-128): the six sets of values Admin Tools can tune, read from
/// `ShippedDefaults.json` in the app bundle. `FreeTierLimits.standard`, `[TierFeature: PlanAccess].standard`,
/// `TopCategoriesLimits.standard`, `CompressionLevels.standard`, `TipSettings.standard` and `TrialLimits.standard`
/// all come from here, so each build ships
/// the values it was built with and git history records every change to them.
///
/// The file is written by Admin Tools' "Save as defaults" and brought in with `make import-defaults`,
/// which checks it with `ShippedDefaultsTests`. Its keys are the tunables' raw values, and every value
/// must be inside its tunable's `range`, the same range Admin Tools clamps to.
///
/// There is no fallback: a missing or broken file stops the app at launch rather than quietly shipping
/// older values. The tests fail first, so a build that passes them can't hit that.
struct ShippedDefaults: Equatable, Sendable {
    var freeTier: FreeTierLimits
    var features: [TierFeature: PlanAccess]
    var topCategories: TopCategoriesLimits
    var compression: CompressionLevels
    /// First-time tips' spacing (JUN-168).
    var tips: TipSettings
    /// Free tries a day of locked features (JUN-167).
    var trials: TrialLimits

    static let fileName = "ShippedDefaults"
    /// The file's format. A file with another version is rejected.
    static let formatVersion = 1

    /// Everything wrong with a file, so one import reports it all.
    struct Problems: Error, Equatable, CustomStringConvertible {
        var messages: [String]
        var description: String { messages.joined(separator: "\n") }
    }

    enum Key {
        static let version = "version"
        static let freeTier = "freeTier"
        static let features = "featureAvailability"
        static let topCategories = "topCategories"
        static let compression = "compression"
        static let tips = "tips"
        static let trials = "trials"
        static let all: Set<String> = [version, freeTier, features, topCategories, compression, tips, trials]
    }

    /// The bundled file. Stops the app if it's missing or broken (see the type's comment).
    static let bundled: ShippedDefaults = {
        do {
            return try load(from: .main)
        } catch {
            fatalError("\(fileName).json is missing or invalid:\n\(error)")
        }
    }()

    static func load(from bundle: Bundle) throws(Problems) -> ShippedDefaults {
        guard let url = bundle.url(forResource: fileName, withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            throw Problems(messages: ["\(fileName).json is not in the app bundle"])
        }
        return try decode(data)
    }

    /// Reads and checks a file: exactly the expected keys (nothing missing, nothing unknown), whole
    /// numbers inside their ranges, and an access for both plans of every feature.
    static func decode(_ data: Data) throws(Problems) -> ShippedDefaults {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Problems(messages: ["Not a JSON object"])
        }
        var problems: [String] = []
        checkKeys(of: root, expected: Key.all, in: "the file", into: &problems)
        if root[Key.version] != nil, integer(root[Key.version]) != formatVersion {
            problems.append("version must be \(formatVersion)")
        }

        var freeTier = FreeTierLimits()
        for (tunable, value) in values(FreeTierTunable.self, in: root, at: Key.freeTier, into: &problems) {
            tunable.apply(value, to: &freeTier)
        }
        var topCategories = TopCategoriesLimits()
        for (tunable, value) in values(TopCategoriesTunable.self, in: root, at: Key.topCategories, into: &problems) {
            tunable.apply(value, to: &topCategories)
        }
        var compression = CompressionLevels()
        for (tunable, value) in values(CompressionTunable.self, in: root, at: Key.compression, into: &problems) {
            tunable.apply(value, to: &compression)
        }
        var tips = TipSettings()
        for (tunable, value) in values(TipTunable.self, in: root, at: Key.tips, into: &problems) {
            tunable.apply(value, to: &tips)
        }
        var trials = TrialLimits()
        for (tunable, value) in values(TrialTunable.self, in: root, at: Key.trials, into: &problems) {
            tunable.apply(value, to: &trials)
        }
        let features = featureAccess(in: root, into: &problems)

        guard problems.isEmpty else { throw Problems(messages: problems) }
        return ShippedDefaults(freeTier: freeTier, features: features, topCategories: topCategories, compression: compression,
                               tips: tips, trials: trials)
    }

    // MARK: Checks

    private static func checkKeys(of object: [String: Any], expected: Set<String>, in place: String, into problems: inout [String]) {
        for key in expected.subtracting(object.keys).sorted() { problems.append("\(place): \(key) is missing") }
        for key in Set(object.keys).subtracting(expected).sorted() { problems.append("\(place): \(key) is not a known key") }
    }

    /// A whole JSON number. Booleans, fractions and strings aren't.
    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        guard double.rounded() == double, let int = Int(exactly: double) else { return nil }
        return int
    }

    private static func values<T: AdminTunable & CaseIterable & Hashable>(
        _: T.Type, in root: [String: Any], at section: String, into problems: inout [String]
    ) -> [T: Int] {
        guard let object = root[section] as? [String: Any] else {
            if root[section] != nil { problems.append("\(section) must be an object") }
            return [:]
        }
        checkKeys(of: object, expected: Set(T.allCases.map(\.rawValue)), in: section, into: &problems)
        var values: [T: Int] = [:]
        for tunable in T.allCases {
            guard let raw = object[tunable.rawValue] else { continue }
            guard let value = integer(raw) else {
                problems.append("\(section).\(tunable.rawValue) must be a whole number")
                continue
            }
            guard tunable.range.contains(value) else {
                problems.append("\(section).\(tunable.rawValue) is \(value), outside \(tunable.range.lowerBound)...\(tunable.range.upperBound)")
                continue
            }
            values[tunable] = value
        }
        return values
    }

    private static func featureAccess(in root: [String: Any], into problems: inout [String]) -> [TierFeature: PlanAccess] {
        guard let object = root[Key.features] as? [String: Any] else {
            if root[Key.features] != nil { problems.append("\(Key.features) must be an object") }
            return [:]
        }
        checkKeys(of: object, expected: Set(TierFeature.allCases.map(\.rawValue)), in: Key.features, into: &problems)
        var features: [TierFeature: PlanAccess] = [:]
        for feature in TierFeature.allCases {
            guard let raw = object[feature.rawValue] else { continue }
            let place = "\(Key.features).\(feature.rawValue)"
            guard let plans = raw as? [String: Any] else {
                problems.append("\(place) must be an object with free and paid")
                continue
            }
            checkKeys(of: plans, expected: Set(Plan.allCases.map(\.rawValue)), in: place, into: &problems)
            var access = PlanAccess.everyone
            var complete = true
            for plan in Plan.allCases {
                guard let value = plans[plan.rawValue] else {
                    complete = false
                    continue
                }
                guard let parsed = (value as? String).flatMap(FeatureAccess.init(rawValue:)) else {
                    problems.append("\(place).\(plan.rawValue) must be off, locked or unlocked")
                    complete = false
                    continue
                }
                access[plan] = parsed
            }
            if complete { features[feature] = access }
        }
        return features
    }
}
