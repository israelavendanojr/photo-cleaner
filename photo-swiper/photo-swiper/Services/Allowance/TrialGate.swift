import Foundation

/// How a free try decides a locked feature's commit (JUN-167).
enum TrialAdmission: Equatable, Sendable {
    /// The plan has the feature: nothing is counted.
    case free
    /// Locked, with a free try left today: it goes through and spends one.
    case trial
    /// Off, or locked with no try left (or a paid plan that still has it locked): it doesn't go through.
    case blocked
}

/// Decides whether a commit of a feature with free tries goes through (JUN-167). Pure, so every combination is tested.
enum TrialGate {
    /// Unlocked is free and never counted. Off is blocked (the feature isn't even shown). Locked takes a free try
    /// while one is left today, on the free plan only: paid users are never counted, so a feature still locked on
    /// the paid plan stays locked, as before trials.
    static func admit(access: FeatureAccess, isPaid: Bool, remaining: Int) -> TrialAdmission {
        switch access {
        case .unlocked: .free
        case .off: .blocked
        case .locked: !isPaid && remaining > 0 ? .trial : .blocked
        }
    }

    /// The features with free tries that `edit` uses: a trim, a compression level, a flatten. Trim and compression
    /// in one edit use both.
    static func features(of edit: PendingEdit) -> [TierFeature] {
        var features: [TierFeature] = []
        if edit.range != nil {
            features.append(.videoTrimmer)
        }
        if edit.compression != nil {
            features.append(.videoCompression)
        }
        if edit.isFlatten {
            features.append(.livePhotoFlatten)
        }
        return features
    }
}

/// The viewers' quiet line about free tries left today, e.g. "1 free trim left today".
enum TrialCopy {
    /// Nil when nothing in `left` is on a free try.
    static func caption(_ left: [TierFeature: Int]) -> String? {
        let parts = [TierFeature.videoTrimmer, .videoCompression, .livePhotoFlatten].compactMap { feature in
            left[feature].map { count(of: feature, $0) }
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " and ") + " left today"
    }

    /// "1 free trim", "2 free compressions".
    private static func count(of feature: TierFeature, _ count: Int) -> String {
        let noun = switch feature {
        case .videoTrimmer: "trim"
        case .videoCompression: "compression"
        default: "flatten"
        }
        return "\(count) free \(noun)\(count == 1 ? "" : "s")"
    }
}
