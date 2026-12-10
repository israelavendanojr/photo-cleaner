import SwiftUI

/// Onboarding's last step, for a user carrying on free: that Bristle can send a reminder when free swipes are
/// back, before iOS asks. That's the one promise, and it's true in code (`ReminderController` schedules on the
/// refill); the banner has no words, so it promises nothing about what a reminder says. "Not now" never shows
/// the system prompt, so it can still be asked from the wall or Settings.
/// Come back to after answering, it says how things stand and just continues.
struct NotificationsPrimerView: View {
    private enum Answer { case unasked, on, off }

    @Environment(FeedViewModel.self) private var vm
    /// Called once the user has answered, or skipped.
    let onContinue: () -> Void

    @State private var isAsking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NotificationBannerPreview()
                .onboardingEntrance(order: 0)
            Text(Copy.headline)
                .dsSerif(40, relativeTo: .largeTitle, weight: .medium)
                .foregroundStyle(DS.Palette.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, DS.Spacing.xl)
                .onboardingEntrance(order: 1)
            caption
                .padding(.top, DS.Spacing.m)
                .onboardingEntrance(order: 2)
        }
        .onboardingLayout(footerOrder: 3) {
            VStack(spacing: DS.Spacing.s) {
                if answer == .unasked {
                    askButtons
                } else {
                    Button(Copy.continueTitle) {
                        Haptics.advance()
                        onContinue()
                    }
                    .buttonStyle(.pill(.ink))
                    .accessibilityIdentifier("onboarding.notifications.continue")
                }
            }
        }
        .onboardingPreparingNotice(isShown: vm.isLeavingOnboarding)
    }

    /// How the user answered iOS, if they have. Holds while the prompt is up, so the screen doesn't
    /// change under it on the way out.
    private var answer: Answer {
        if isAsking { return .unasked }
        if vm.isRemindersOptedIn { return .on }
        return vm.areRemindersDenied ? .off : .unasked
    }

    @ViewBuilder
    private var caption: some View {
        switch answer {
        case .unasked:
            Text(Copy.caption)
                .font(.body)
                .foregroundStyle(DS.Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .on, .off:
            let isOn = answer == .on
            HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
                Image(systemName: isOn ? "checkmark" : "bell.slash")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isOn ? DS.Palette.brick : DS.Palette.secondary)
                    .accessibilityHidden(true)
                Text(isOn ? Copy.remindersOn : Copy.remindersOff)
                    .font(.body)
                    .foregroundStyle(DS.Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var askButtons: some View {
        Button(action: turnOn) {
            ZStack {
                Text(Copy.turnOn)
                    .opacity(isAsking ? 0 : 1)
                if isAsking {
                    ProgressView()
                        .tint(DS.Palette.onInk)
                }
            }
        }
        .buttonStyle(.pill(.ink))
        .allowsHitTesting(!isAsking)
        .accessibilityIdentifier("onboarding.notifications.enable")
        Button(Copy.notNow) {
            Haptics.advance()
            onContinue()
        }
        .buttonStyle(.pill(.ghost))
        .disabled(isAsking)
        .accessibilityIdentifier("onboarding.notifications.skip")
    }

    /// Shows the system prompt, then moves on whatever the answer. Stays asking as it leaves.
    private func turnOn() {
        Haptics.advance()
        isAsking = true
        Task {
            await vm.remindWhenSwipesAreBack()
            onContinue()
        }
    }
}

/// This screen's words, together so they're easy to change.
private enum Copy {
    static let headline = "Want a heads-up?"
    static let caption = "We'll let you know when your free swipes are back."
    static let turnOn = "Turn On Reminders"
    static let notNow = "Not now"
    static let continueTitle = "Continue"
    static let remindersOn = "Reminders are on."
    static let remindersOff = "Notifications are off. You can turn them on any time in Settings."
}

/// A stand-in for an iOS notification banner, sliding down from the top of its frame: the real icon,
/// the app's name and "now", and grey bars where its text would be. Fades in instead with Reduce Motion.
private struct NotificationBannerPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 38
    @ScaledMetric(relativeTo: .subheadline) private var barHeight: CGFloat = 9
    @ScaledMetric(relativeTo: .subheadline) private var barSpacing: CGFloat = 7

    /// Waits for the screen's entrance, so the banner lands after its frame has appeared.
    private static let delay = 0.55

    var body: some View {
        banner
            .padding(DS.Spacing.s)
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.bottom, DS.Spacing.xxl)
            .background(DS.Palette.muted, in: RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous))
            // The banner comes in from beyond the top edge, like it does on screen.
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.inner, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Example notification from \(AppInfo.name)")
            .onAppear {
                guard !isShown else { return }
                let animation = reduceMotion
                    ? Animation.easeIn(duration: 0.3).delay(Self.delay)
                    : DS.Motion.calm.delay(Self.delay)
                withAnimation(animation) { isShown = true }
            }
    }

    private var banner: some View {
        HStack(alignment: .center, spacing: DS.Spacing.s) {
            appIcon
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(AppInfo.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DS.Palette.ink)
                    Spacer(minLength: DS.Spacing.xs)
                    Text("now")
                        .font(.footnote)
                        .foregroundStyle(DS.Palette.secondary)
                }
                textBars
            }
        }
        .padding(.horizontal, DS.Spacing.m)
        .padding(.vertical, DS.Spacing.s)
        .background(DS.Palette.card, in: RoundedRectangle(cornerRadius: DS.Radius.inner - DS.Spacing.xxs, style: .continuous))
        .softShadow()
        .opacity(isShown ? 1 : 0)
        .offset(y: isShown || reduceMotion ? 0 : -120)
    }

    /// Two lines' worth of grey where a real banner's text goes, sized to the text they stand in for.
    private var textBars: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: barSpacing) {
                bar.frame(width: proxy.size.width * 0.85)
                bar.frame(width: proxy.size.width * 0.55)
            }
        }
        .frame(height: barHeight * 2 + barSpacing)
        .padding(.top, DS.Spacing.xxs)
    }

    private var bar: some View {
        Capsule()
            .fill(DS.Palette.muted)
            .frame(height: barHeight)
    }

    /// The app icon can't be drawn from the asset catalog's AppIcon set, so `app-icon-image` is a copy
    /// of it as a regular image, clipped to the home screen's continuous corner.
    private var appIcon: some View {
        Image("app-icon-image")
            .resizable()
            .scaledToFill()
            .frame(width: iconSize, height: iconSize)
            .clipShape(RoundedRectangle(cornerRadius: iconSize * 0.225, style: .continuous))
    }
}

#if DEBUG
#Preview {
    NotificationsPrimerView(onContinue: {})
        .paperBackground()
        .environment(FeedViewModel.mock(startingAt: .onboarding))
}

#Preview("Reminders on") {
    let vm = FeedViewModel.mock(startingAt: .onboarding)
    return NotificationsPrimerView(onContinue: {})
        .paperBackground()
        .environment(vm)
        .task { await vm.remindWhenSwipesAreBack() }
}

#Preview("Large text") {
    NotificationsPrimerView(onContinue: {})
        .paperBackground()
        .environment(FeedViewModel.mock(startingAt: .onboarding))
        .dynamicTypeSize(.xxLarge)
}

#Preview("Banner") {
    NotificationBannerPreview()
        .padding()
        .paperBackground()
}
#endif
