import SwiftUI

/// Settings' "Replay tutorial" (JUN-168): onboarding's practice deck again, on its own. Like onboarding's, it
/// decides nothing and records nothing; the tips were reset as it opened, so each shows once more in the feed.
struct TutorialReplayView: View {
    @Environment(FeedViewModel.self) private var vm
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                CircleIconButton(systemImage: "xmark", accessibilityLabel: "Close", action: onClose)
                    .accessibilityIdentifier("tutorial.close")
                Spacer()
            }
            .padding(.horizontal, DS.Spacing.l)
            .padding(.top, DS.Spacing.xs)
            // The bundled photos, never the user's own, as in onboarding.
            PracticeDeckView(photos: OnboardingPhotos.photos(style: vm.onboardingPhotoSettings.style)) {
                Button("Done") {
                    Haptics.advance()
                    onClose()
                }
                .buttonStyle(.pill(.ink))
                .accessibilityIdentifier("tutorial.done")
            }
            .padding(.horizontal, DS.Spacing.xl)
            .padding(.top, DS.Spacing.m)
            .padding(.bottom, DS.Spacing.m)
        }
        .paperBackground()
        .accessibilityAction(.escape, onClose)
    }
}

#if DEBUG
#Preview {
    TutorialReplayView(onClose: {})
        .environment(FeedViewModel.mock())
}

#Preview("Large text") {
    TutorialReplayView(onClose: {})
        .environment(FeedViewModel.mock())
        .dynamicTypeSize(.xxLarge)
}

#Preview("Accessibility size") {
    TutorialReplayView(onClose: {})
        .environment(FeedViewModel.mock())
        .dynamicTypeSize(.accessibility3)
}
#endif
