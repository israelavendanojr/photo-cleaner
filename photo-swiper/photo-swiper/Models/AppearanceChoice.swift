import SwiftUI

/// The app's appearance, chosen in Settings (JUN-153). Saved in `UserDefaults` (`DefaultsKey.appearance`) by its
/// raw value; nothing saved means Dark, which is how the app is meant to be seen first.
enum AppearanceChoice: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// What the window is forced to. System forces nothing, so the phone's own setting shows through.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    /// The appearance the app actually shows. The saved choice applies only while the feature is unlocked
    /// for this user (`TierFeature.appearance`); locked or off, it's Dark, and a choice saved while it was
    /// unlocked comes back once it is again. Nothing saved is Dark too.
    static func resolved(_ saved: AppearanceChoice?, access: FeatureAccess) -> AppearanceChoice {
        access == .unlocked ? saved ?? .dark : .dark
    }
}
