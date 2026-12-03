import Foundation
import Observation

/// Which set of bundled photos onboarding shows before (or instead of) the user's own.
enum OnboardingPhotoStyle: String, CaseIterable, Identifiable, Sendable {
    /// Licensed stock photos (`docs/onboarding-stock-photos.md`). The default.
    case stock
    /// The drawn stand-ins onboarding launched with. An Admin Tools option.
    case illustrated

    var id: Self { self }

    var title: String {
        switch self {
        case .stock: "Stock"
        case .illustrated: "Illustrated"
        }
    }
}

/// The one place that answers "which photos does onboarding show": Welcome's stack, the photo access grid
/// and the onboarding paywall all read this, so they never choose separately. Pure.
enum OnboardingPhotos {
    /// Neighbours contrast, so each photo reads as a new one in Welcome's stack. Both sets are in the main
    /// asset catalog (`Illustration/`), so Release has them.
    static let stock = ["stock-coast", "stock-sunset", "stock-hills", "stock-pink", "stock-desert", "stock-beach"]
    static let illustrated = ["photo-coast", "photo-sunset", "photo-hills", "photo-pink", "photo-desert", "photo-beach"]

    /// How many of the user's photos it takes to replace the bundled ones: one for each place, so none
    /// repeats. Fewer keeps the bundled set: never a mix.
    static let photosNeeded = 6

    /// The six photos for `style`, in order.
    static func photos(style: OnboardingPhotoStyle) -> [ImageReference] {
        switch style {
        case .stock: stock.map { .bundled($0) }
        case .illustrated: illustrated.map { .bundled($0) }
        }
    }

    /// The six photos onboarding shows: the user's own (Favorites first) when there are six different ones
    /// and they're wanted, otherwise `style`'s set.
    static func photos(style: OnboardingPhotoStyle, favorites: [ImageReference], usesFavorites: Bool) -> [ImageReference] {
        let distinct = unique(favorites)
        guard usesFavorites, distinct.count >= photosNeeded else { return photos(style: style) }
        return Array(distinct.prefix(photosNeeded))
    }

    /// `count` different photos from `favorites`, at random (all of them, if there are fewer).
    static func sample(_ favorites: [ImageReference], count: Int, using generator: inout some RandomNumberGenerator) -> [ImageReference] {
        Array(unique(favorites).shuffled(using: &generator).prefix(count))
    }

    /// `count` different photos: Favorites first, at random, then `others` at random to make up the rest.
    /// A photo in both lists, or twice in one, is used once.
    static func pick(favorites: [ImageReference], others: [ImageReference], count: Int,
                     using generator: inout some RandomNumberGenerator) -> [ImageReference] {
        let picked = sample(favorites, count: count, using: &generator)
        guard picked.count < count else { return picked }
        let taken = Set(picked)
        return picked + sample(others.filter { !taken.contains($0) }, count: count - picked.count, using: &generator)
    }

    /// `photos` in order, each once.
    private static func unique(_ photos: [ImageReference]) -> [ImageReference] {
        var seen = Set<ImageReference>()
        return photos.filter { seen.insert($0).inserted }
    }
}

/// Developer mode's onboarding photo settings (JUN-158): stock or illustrated, and whether the user's
/// Favorites replace them once access is granted. Saved in `UserDefaults`; with Developer mode off they're
/// kept but ignored, so Release always runs on the defaults (stock, Favorites on).
@Observable
@MainActor
final class OnboardingPhotoSettings {
    static let shared = OnboardingPhotoSettings(defaults: .standard, devMode: .shared)

    static let styleKey = "onboardingPhotos.style"
    static let favoritesKey = "onboardingPhotos.useFavorites"

    private var savedStyle: OnboardingPhotoStyle?
    private var savedUsesFavorites: Bool?
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let devMode: DevMode?

    /// Without `devMode` nothing is ever overridden; without `defaults` choices only live in memory.
    init(defaults: UserDefaults?, devMode: DevMode?) {
        self.defaults = defaults
        self.devMode = devMode
        savedStyle = defaults?.string(forKey: Self.styleKey).flatMap(OnboardingPhotoStyle.init(rawValue:))
        savedUsesFavorites = defaults?.object(forKey: Self.favoritesKey) as? Bool
    }

    /// The defaults, fixed: tests, previews, and mocks.
    static func fixed() -> OnboardingPhotoSettings {
        OnboardingPhotoSettings(defaults: nil, devMode: nil)
    }

    /// Overrides are being applied.
    var appliesOverrides: Bool { devMode?.isEnabled ?? false }

    var style: OnboardingPhotoStyle {
        appliesOverrides ? savedStyle ?? .stock : .stock
    }

    var usesFavorites: Bool {
        appliesOverrides ? savedUsesFavorites ?? true : true
    }

    /// Something differs from the defaults.
    var isCustomized: Bool { savedStyle != nil || savedUsesFavorites != nil }

    /// Choosing the default clears the saved choice.
    func setStyle(_ style: OnboardingPhotoStyle) {
        savedStyle = style == .stock ? nil : style
        if let savedStyle { defaults?.set(savedStyle.rawValue, forKey: Self.styleKey) } else { defaults?.removeObject(forKey: Self.styleKey) }
    }

    func setUsesFavorites(_ uses: Bool) {
        savedUsesFavorites = uses ? nil : false
        if uses { defaults?.removeObject(forKey: Self.favoritesKey) } else { defaults?.set(false, forKey: Self.favoritesKey) }
    }

    func resetToDefaults() {
        setStyle(.stock)
        setUsesFavorites(true)
    }
}
