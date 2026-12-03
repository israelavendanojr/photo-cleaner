import SwiftUI

/// Developer mode's "Onboarding photos" (JUN-158): stock or illustrated photos, and whether the user's
/// Favorites take over once access is granted. Applied live and saved; ignored with Developer mode off.
struct OnboardingPhotosPanel: View {
    @Environment(FeedViewModel.self) private var vm

    var body: some View {
        SettingsSection("Onboarding photos") {
            HStack(spacing: DS.Spacing.s) {
                SettingsLabel(icon: "photo.on.rectangle", title: "Photos", detail: "Before access, or without Favorites.")
                Spacer(minLength: DS.Spacing.xs)
                Picker("Onboarding photos", selection: Binding(
                    get: { vm.onboardingPhotoSettings.style },
                    set: { vm.admin.setOnboardingPhotoStyle($0) }
                )) {
                    ForEach(OnboardingPhotoStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(DS.Palette.secondary)
                .accessibilityIdentifier("settings.onboardingPhotos.style")
            }
            .settingsRowPadding()
            Toggle(isOn: Binding(
                get: { vm.onboardingPhotoSettings.usesFavorites },
                set: { vm.admin.setUsesOnboardingFavorites($0) }
            )) {
                SettingsLabel(icon: "heart", title: "Use the user's photos after access",
                              detail: "Six of the user's photos, Favorites first, once there are six.")
            }
            .tint(DS.Palette.ink)
            .settingsRowPadding()
            .accessibilityIdentifier("settings.onboardingPhotos.favorites")
        }
    }
}

#if DEBUG
#Preview {
    ScrollView {
        OnboardingPhotosPanel()
            .padding()
    }
    .paperBackground()
    .environment(FeedViewModel.mock())
}
#endif
