import Foundation

/// Something happened that a tip could be about.
enum TipMoment: Equatable, Sendable {
    /// A card came to the top of the feed.
    case card(TipCardKind)
    /// A swipe put something in the bin.
    case deleted
    /// A full-screen viewer has worked out what it offers.
    case viewer(TipViewer)
    /// The Library tab came up (JUN-168 PR C).
    case library
}

/// What a full-screen viewer actually offers, as it reports once it knows: not every video can be trimmed or
/// compressed (slow motion, Cinematic, a clip too short), and only a Live Photo holds to play.
enum TipViewer: Equatable, Sendable {
    case photo(isLive: Bool, canFlatten: Bool)
    case video(canTrim: Bool, canCompress: Bool)
}

/// What kind of card a moment is about, without the card itself.
enum TipCardKind: Equatable, Sendable {
    case photo, video, similar, duplicates, batch

    init(_ card: FeedCard) {
        switch card {
        case .photo: self = .photo
        case .video: self = .video
        case .similar: self = .similar
        case .duplicates: self = .duplicates
        case .batch: self = .batch
        }
    }
}

/// What tips remember. Saved on the phone by `TipCoordinator` as JSON. Read leniently: a missing field takes its
/// default and a tip this build doesn't know (from a newer build a tester went back from) is skipped, so a new
/// field or tip never resets everything. Keep new fields defaulted.
struct TipHistory: Codable, Equatable, Sendable {
    /// Shown or used: either way, never shown again.
    var retired: Set<FeatureTip> = []
    /// The features whose tips were retired by using them, for counting first uses.
    var used: Set<FeatureTip> = []
    /// Swipes in the real deck since the tips began counting.
    var swipeCount = 0
    /// `swipeCount` when the last tip showed. Nil before the first.
    var lastTipAt: Int?

    init(retired: Set<FeatureTip> = [], used: Set<FeatureTip> = [], swipeCount: Int = 0, lastTipAt: Int? = nil) {
        self.retired = retired
        self.used = used
        self.swipeCount = swipeCount
        self.lastTipAt = lastTipAt
    }

    private enum CodingKeys: String, CodingKey { case retired, used, swipeCount, lastTipAt }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func tips(_ key: CodingKeys) throws -> Set<FeatureTip> {
            Set(try container.decodeIfPresent([String].self, forKey: key)?.compactMap(FeatureTip.init(rawValue:)) ?? [])
        }
        retired = try tips(.retired)
        used = try tips(.used)
        swipeCount = try container.decodeIfPresent(Int.self, forKey: .swipeCount) ?? 0
        lastTipAt = try container.decodeIfPresent(Int.self, forKey: .lastTipAt)
    }
}

/// The tunable parts (Admin Tools, `TipTunables`).
struct TipSettings: Equatable, Sendable {
    /// At most one tip every `spacing` swipes, except the tips that `skipsSpacing`.
    var spacing = 5
    /// The full-screen tip waits for this card of the deck (1 is the first).
    var fullScreenCard = 3
    /// The filter and sort tip waits for this many swipes.
    static let filterSortSwipe = 20
}

/// Decides which tip, if any, a moment shows (JUN-168). Pure: what was shown and used, the swipe count and each
/// feature's access go in, a tip comes out. `TipCoordinator` owns the state and when to ask.
enum TipScheduler {
    struct Pick: Equatable {
        let tip: FeatureTip
        let access: TipAccess
        /// For a tip about more than one feature, the ones that are on, so its words leave out the rest.
        var features: Set<TierFeature>?
        /// Where it points, when that depends on what's on (a video that can only be compressed points at
        /// Compress). Nil uses the tip's own.
        var target: TipTarget?
    }

    /// The tip `moment` shows, or nil. One that's retired, off for the plan, or (unless it skips spacing)
    /// too soon after the last tip, doesn't show. When several could, the highest priority wins.
    ///
    /// `raised` is a tip Admin Tools asked for (JUN-191). When this moment can show it, it wins, whether or not
    /// it's retired, inside the spacing, or before its swipe wait, so it can be checked on demand. It still
    /// needs its own moment and a feature that's on.
    static func tip(
        for moment: TipMoment,
        history: TipHistory,
        settings: TipSettings,
        raised: FeatureTip? = nil,
        access: (TierFeature) -> FeatureAccess
    ) -> Pick? {
        let picks = candidates(for: moment, history: history, settings: settings, raised: raised, access: access)
        if let raised, let pick = picks.first(where: { $0.tip == raised }) { return pick }
        let spaced = history.lastTipAt.map { history.swipeCount - $0 >= settings.spacing } ?? true
        return picks
            .filter { !history.retired.contains($0.tip) && ($0.tip.skipsSpacing || spaced) }
            .min { ($0.tip.priority, order($0.tip)) < ($1.tip.priority, order($1.tip)) }
    }

    /// Whether `tip` can show at all on this plan: false when every feature it's about is off. Admin Tools
    /// checks it before raising a tip, so one that could never show isn't left waiting.
    static func isAvailable(_ tip: FeatureTip, access: (TierFeature) -> FeatureAccess) -> Bool {
        tip.features.isEmpty || tip.features.contains { access($0).isVisible }
    }

    /// Every tip the moment is about, with how its feature stands. Off features are left out.
    private static func candidates(
        for moment: TipMoment,
        history: TipHistory,
        settings: TipSettings,
        raised: FeatureTip?,
        access: (TierFeature) -> FeatureAccess
    ) -> [Pick] {
        func pick(_ tip: FeatureTip, _ feature: TierFeature?) -> Pick? {
            guard let feature else { return Pick(tip: tip, access: .unlocked) }
            return TipAccess(access(feature)).map { Pick(tip: tip, access: $0) }
        }
        switch moment {
        case .card(.photo), .card(.video):
            var picks: [Pick?] = []
            // The Nth card of the deck is N - 1 swipes in. A raised tip doesn't wait.
            if history.swipeCount >= settings.fullScreenCard - 1 || raised == .fullScreen {
                picks.append(pick(.fullScreen, nil))
            }
            if history.swipeCount >= TipSettings.filterSortSwipe || raised == .filterSort { picks.append(filterSort(access)) }
            return picks.compactMap { $0 }
        case .card(.similar):
            return [pick(.similarShots, .similarShots)].compactMap { $0 }
        case .card(.duplicates):
            return [pick(.groupedSet, .duplicates)].compactMap { $0 }
        case .card(.batch):
            return [pick(.groupedSet, .screenshotBatches)].compactMap { $0 }
        case .deleted:
            return [pick(.bin, nil)].compactMap { $0 }
        case .viewer(let viewer):
            var picks: [Pick?] = [pick(.fullScreenSwipe, nil)]
            switch viewer {
            case .video(let canTrim, let canCompress):
                let offered = (canTrim ? [TierFeature.videoTrimmer] : []) + (canCompress ? [.videoCompression] : [])
                var edit = combined(.videoEdit, offered, access)
                if canCompress, !canTrim { edit?.target = .fullScreenCompress }
                picks.append(edit)
            case .photo(let isLive, let canFlatten):
                if isLive { picks.append(livePhoto(canFlatten: canFlatten, access)) }
            }
            return picks.compactMap { $0 }
        case .library:
            return [pick(.topCategories, .topCategories)].compactMap { $0 }
        }
    }

    /// A tip about several features shows if any is on, reads unlocked if any is, and names only the ones on.
    private static func combined(_ tip: FeatureTip, _ features: [TierFeature], _ access: (TierFeature) -> FeatureAccess) -> Pick? {
        let on = features.filter { access($0).isVisible }
        guard !on.isEmpty else { return nil }
        let isUnlocked = on.contains { access($0) == .unlocked }
        return Pick(tip: tip, access: isUnlocked ? .unlocked : .locked, features: Set(on))
    }

    /// Hold to play works on any Live Photo; flatten is mentioned only where the viewer offers it.
    private static func livePhoto(canFlatten: Bool, _ access: (TierFeature) -> FeatureAccess) -> Pick {
        let flatten = canFlatten ? access(.livePhotoFlatten) : .off
        return Pick(tip: .livePhoto, access: flatten == .locked ? .locked : .unlocked,
                    features: flatten.isVisible ? [.livePhotoFlatten] : [])
    }

    /// The filter and sort share one tip: it shows if either is visible, and reads unlocked if either is.
    private static func filterSort(_ access: (TierFeature) -> FeatureAccess) -> Pick? {
        let both = [access(.feedFilters), access(.feedSort)].compactMap(TipAccess.init)
        guard !both.isEmpty else { return nil }
        return Pick(tip: .filterSort, access: both.contains(.unlocked) ? .unlocked : .locked)
    }

    private static func order(_ tip: FeatureTip) -> Int {
        FeatureTip.allCases.firstIndex(of: tip) ?? 0
    }
}
