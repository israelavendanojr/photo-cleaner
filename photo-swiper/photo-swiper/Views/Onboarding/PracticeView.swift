import SwiftUI

/// Onboarding's practice step (JUN-164), after "Your library": the practice deck on the bundled photos, then
/// the closing line and Continue, on to the offer, or the feed for an unlocked user. There's no skip; Back
/// returns to "Your library".
///
/// Not a scrolling page like the others, since an upward swipe is one of the moves being taught. The deck
/// shrinks instead, so the instruction still fits at large text sizes.
struct PracticeView: View {
    @Environment(FeedViewModel.self) private var vm
    @Environment(\.onboardingTopInset) private var topInset
    let onContinue: () -> Void

    var body: some View {
        PracticeDeckView(
            // The bundled set even when the user's own photos replace it elsewhere in onboarding.
            photos: OnboardingPhotos.photos(style: vm.onboardingPhotoSettings.style),
            startsFinished: vm.hasFinishedPractice,
            onEvent: vm.notePractice
        ) {
            Button("Continue") {
                Haptics.advance()
                onContinue()
            }
            .buttonStyle(.pill(.ink))
            .accessibilityIdentifier("onboarding.practice.continue")
        }
        .padding(.horizontal, DS.Spacing.xl)
        .padding(.top, DS.Spacing.l + topInset)
        .padding(.bottom, DS.Spacing.m)
        .onboardingEntrance(order: 0)
        // The last step for an unlocked user.
        .onboardingPreparingNotice(isShown: vm.isLeavingOnboarding)
    }
}

#if DEBUG
#Preview {
    PracticeView(onContinue: {})
        .environment(FeedViewModel.mock(startingAt: .onboarding))
        .paperBackground()
}

#Preview("Large text") {
    PracticeView(onContinue: {})
        .environment(FeedViewModel.mock(startingAt: .onboarding))
        .paperBackground()
        .dynamicTypeSize(.xxLarge)
}
#endif
