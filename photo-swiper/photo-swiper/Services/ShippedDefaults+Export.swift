import Foundation

/// Admin Tools' "Save as defaults" (JUN-128): every value of the six tunable sets, written in the
/// format `ShippedDefaults.json` is read in, to share or copy off the phone. `make import-defaults`
/// checks it and writes it to the bundled file. Nothing here touches the network.
extension ShippedDefaults {
    /// What was tuned on this phone: each set's shipped defaults with its saved overrides on top, whether
    /// or not Developer mode is on, and never the launch-argument baselines (`-refillSoon`).
    @MainActor
    static func tuned(freeTier: FreeTierTunables, features: FeatureAvailabilityTunables,
                      topCategories: TopCategoriesTunables, compression: CompressionTunables,
                      tips: TipTunables, trials: TrialTunables) -> ShippedDefaults {
        ShippedDefaults(freeTier: freeTier.tunedLimits, features: features.tunedAccess,
                        topCategories: topCategories.tunedLimits, compression: compression.tunedLevels,
                        tips: tips.tunedSettings, trials: trials.tunedLimits)
    }

    /// The file's bytes: pretty-printed with sorted keys and a final newline, so a change to one value
    /// is one line in git.
    func encoded() -> Data {
        func ints<T: AdminTunable & CaseIterable>(_: T.Type, _ value: (T) -> Int) -> [String: Int] {
            Dictionary(uniqueKeysWithValues: T.allCases.map { ($0.rawValue, value($0)) })
        }
        let features = Dictionary(uniqueKeysWithValues: TierFeature.allCases.map { feature in
            let access = self.features[feature] ?? .everyone
            return (feature.rawValue, Dictionary(uniqueKeysWithValues: Plan.allCases.map { ($0.rawValue, access[$0].rawValue) }))
        })
        let root: [String: Any] = [
            Key.version: Self.formatVersion,
            Key.freeTier: ints(FreeTierTunable.self) { $0.value(in: freeTier) },
            Key.features: features,
            Key.topCategories: ints(TopCategoriesTunable.self) { $0.value(in: topCategories) },
            Key.compression: ints(CompressionTunable.self) { $0.value(in: compression) },
            Key.tips: ints(TipTunable.self) { $0.value(in: tips) },
            Key.trials: ints(TrialTunable.self) { $0.value(in: trials) },
        ]
        // Only strings and numbers go in, so serializing can't fail.
        let data = (try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return data + Data("\n".utf8)
    }
}
