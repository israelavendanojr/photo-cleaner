import SwiftUI

/// Onboarding's offer, after practice: the paywall, the same screen as everywhere else, entering like an
/// onboarding page and drawn on onboarding's paper (callers elsewhere put paper under it). Carrying on for free
/// is one tap on the close button in onboarding's top bar, and goes on to reminders where they apply; shown on
/// its own (Admin Tools), it draws its own. A purchase or restore moves on by itself, and finishes onboarding.
struct UpsellView: View {
    @Environment(FeedViewModel.self) private var vm
    @Environment(\.onboardingTopInset) private var topInset
    /// True when nothing around it offers a way out.
    var showsClose = false
    /// Moves on, free or unlocked.
    let onContinue: () -> Void

    var body: some View {
        PaywallView(source: .onboarding, showsClose: showsClose, topInset: topInset, presentation: .onboarding,
                    heroPhotos: vm.onboardingPhotos, onClose: continueFree)
            .onboardingPreparingNotice(isShown: vm.isLeavingOnboarding)
            .onAppear { vm.resetPurchaseStatus() }
            .onChange(of: vm.isUnlocked) { _, unlocked in
                if unlocked { onContinue() }
            }
    }

    private func continueFree() {
        guard !vm.isPurchaseBusy else { return }
        Haptics.advance()
        onContinue()
    }
}

#if DEBUG
#Preview {
    UpsellView(showsClose: true, onContinue: {})
        .paperBackground()
        .environment(FeedViewModel.mock())
}

#Preview("Dark") {
    UpsellView(showsClose: true, onContinue: {})
        .paperBackground()
        .environment(FeedViewModel.mock())
        .preferredColorScheme(.dark)
}
#endif
