import SwiftUI

/// Fades content up into place when an onboarding screen appears. Shows it at once with Reduce Motion.
struct OnboardingEntrance: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    /// Gap between one element's entrance and the next.
    static let step = 0.09
    /// Lets the previous page clear before the first element arrives.
    static let lead = 0.12
    /// How long after its start an entrance has all but landed (`DS.Motion.gentle` runs 0.7 s, easing out).
    static let settle = 0.5

    /// Seconds after appearing that the element at `order` starts to enter.
    static func delay(order: Int) -> Double { lead + Double(order) * step }

    /// Seconds after appearing that the element at `order` is in place, for motion that should follow it.
    static func landed(order: Int) -> Double { delay(order: order) + settle }

    func body(content: Content) -> some View {
        let shown = isVisible || reduceMotion
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 12)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(DS.Motion.gentle.delay(delay)) { isVisible = true }
            }
    }
}

extension EnvironmentValues {
    /// Room this screen leaves at the top for onboarding's back button. None on Welcome, which has none.
    @Entry var onboardingTopInset: CGFloat = 0
}

/// Pads scrolling onboarding content below the top bar, where there is one.
private struct OnboardingTopPadding: ViewModifier {
    @Environment(\.onboardingTopInset) private var inset

    func body(content: Content) -> some View {
        content.padding(.top, DS.Spacing.l + inset)
    }
}

extension View {
    /// Enters `order` steps after the screen's first element.
    func onboardingEntrance(order: Int) -> some View {
        modifier(OnboardingEntrance(delay: OnboardingEntrance.delay(order: order)))
    }

    /// Scrolling content with the primary action pinned below it, so small screens and large
    /// text scroll instead of clipping. The footer enters at `footerOrder`, after the content.
    ///
    /// Only the footer is opaque, so a screen leaving underneath stays visible while this one enters.
    func onboardingLayout<Footer: View>(footerOrder: Int, @ViewBuilder footer: () -> Footer) -> some View {
        ScrollView {
            self
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, DS.Spacing.xl)
                .modifier(OnboardingTopPadding())
                .padding(.bottom, DS.Spacing.l)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footer()
                .padding(.horizontal, DS.Spacing.xl)
                .padding(.top, DS.Spacing.s)
                .padding(.bottom, DS.Spacing.m)
                // The same paper, lined up with the screen's, so the pinned footer has no edge of its own.
                .background { PaperBackground(alignment: .bottom) }
                .overlay(alignment: .top) {
                    // Softens the edge where scrolled content meets the pinned button.
                    LinearGradient(colors: [DS.Palette.paper.opacity(0), DS.Palette.paper], startPoint: .top, endPoint: .bottom)
                        .frame(height: DS.Spacing.l)
                        .offset(y: -DS.Spacing.l)
                        .allowsHitTesting(false)
                }
                .onboardingEntrance(order: footerOrder)
        }
    }

    /// Onboarding's last step, once left, while the first deck is still being dealt: "Finding your first
    /// photos…" below the page, which stops taking touches until the feed replaces it. Whichever step is
    /// last uses it, since `isLeavingOnboarding` is only ever true on the step just left.
    func onboardingPreparingNotice(isShown: Bool) -> some View {
        allowsHitTesting(!isShown)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isShown { OnboardingPreparingNotice() }
            }
            .animation(DS.Motion.calm, value: isShown)
    }
}

/// "Finding your first photos…", with a spinner, for `onboardingPreparingNotice(isShown:)`.
private struct OnboardingPreparingNotice: View {
    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            ProgressView()
                .tint(DS.Palette.secondary)
            Text("Finding your first photos…")
                .font(.footnote)
                .foregroundStyle(DS.Palette.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Spacing.m)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("onboarding.preparing")
        .transition(.opacity)
    }
}
