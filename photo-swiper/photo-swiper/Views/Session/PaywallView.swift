import SwiftUI

/// The paywall, one screen wherever the unlock is offered: the swipe wall, after a free user's delete,
/// Settings, and onboarding's offer. A small stack of photos, what unlocking adds, the plans, one brick
/// button that names the chosen plan and its price, how that plan is billed, and Restore.
///
/// In onboarding (`.onboarding`) it enters like the pages before it: no paper of its own, so the page
/// leaving stays visible as it fades, and its parts fade up in order. Everywhere else it appears whole.
///
/// The plans and their prices come from the store (`vm.unlockPlans`), never from here; a plan the store
/// doesn't list isn't shown. The purchase itself runs in `FeedViewModel`. The words are in `UnlockCopy`.
struct PaywallView: View {
    /// How the screen arrives: on its own (the wall, Settings, after a delete) or as onboarding's last page.
    enum Presentation { case standard, onboarding }

    @Environment(FeedViewModel.self) private var vm
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var tagHalf = DS.Paywall.tagHalf
    /// Where the paywall was opened from, so analytics can split conversion by it (JUN-151).
    var source: PaywallSource = .unknown
    /// False where the screen around it already has a way out (onboarding's top bar).
    var showsClose = true
    /// Space to leave above the content, under a bar drawn over it.
    var topInset: CGFloat = 0
    var presentation: Presentation = .standard
    /// The hero's photos, back to front. Onboarding passes its own (`OnboardingPhotos`); elsewhere nil
    /// keeps the illustrated pile.
    var heroPhotos: [ImageReference]?
    let onClose: () -> Void

    /// The plan the user picked. Nil means Once, the default (`UnlockPlan.defaultPlan`).
    @State private var picked: UnlockPlan.Kind?
    /// The store is being asked for plans it hasn't listed.
    @State private var isLoadingPlans = false

    private var plans: [UnlockPlan] { vm.unlockPlans }
    private var selected: UnlockPlan? { plans.first { $0.kind == picked } ?? UnlockPlan.defaultPlan(in: plans) }
    private var status: PaywallStatus { vm.paywallStatus }
    private var isPurchasing: Bool { status == .purchasing }
    private var isRestoring: Bool { status == .restoring }
    private var isBusy: Bool { vm.isPurchaseBusy }
    private var isOnboarding: Bool { presentation == .onboarding }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    if showsClose {
                        CircleIconButton(systemImage: "xmark", accessibilityLabel: "Close", action: onClose)
                            .disabled(isBusy)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("paywall.close")
                    }
                    PaywallHero(photos: heroPhotos ?? PaywallHero.standardPhotos,
                                fanDelay: isOnboarding ? OnboardingEntrance.landed(order: 0) : 0)
                        .padding(.top, DS.Spacing.xs)
                        .entrance(order: 0, if: isOnboarding)
                    Text(UnlockCopy.headline)
                        .dsSerif(36, relativeTo: .largeTitle, weight: .medium)
                        .tracking(-0.8)
                        .foregroundStyle(DS.Palette.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, DS.Spacing.xl)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("paywall.title")
                        .entrance(order: 1, if: isOnboarding)
                    Text(UnlockCopy.supporting)
                        .font(.subheadline)
                        .foregroundStyle(DS.Palette.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, DS.Spacing.xs)
                        .entrance(order: 1, if: isOnboarding)
                    benefits
                        .padding(.top, DS.Spacing.l)
                        .entrance(order: 2, if: isOnboarding)
                    Group {
                        if plans.isEmpty {
                            plansMissing
                        } else {
                            planCards
                        }
                    }
                    .padding(.top, DS.Spacing.l)
                    .entrance(order: 3, if: isOnboarding)
                }
                .padding(.horizontal, DS.Spacing.l)
                .padding(.top, DS.Spacing.s + topInset)
                .padding(.bottom, DS.Spacing.m)
            }
            .scrollBounceBehavior(.basedOnSize)
            footer
                .padding(.horizontal, DS.Spacing.l)
                .padding(.bottom, DS.Spacing.xs)
                .entrance(order: 4, if: isOnboarding)
        }
        // Onboarding draws the paper under every page; its own here would hide the page leaving.
        .background { if !isOnboarding { PaperBackground() } }
        .animation(DS.Motion.calm, value: status)
        .task { await loadPlans() }
        .onAppear { vm.paywallAppeared(source) }
        .onDisappear { vm.paywallDisappeared(source) }
    }

    /// The store lists a plan only once it has its price, so a launch with no network leaves some out.
    private func loadPlans() async {
        guard !isLoadingPlans else { return }
        isLoadingPlans = true
        await vm.reloadUnlockPlans()
        isLoadingPlans = false
    }

    // MARK: Benefits

    private var benefits: some View {
        VStack(spacing: 0) {
            ForEach(UnlockCopy.benefits(locked: vm.features.lockedOnFree), id: \.title) { benefit in
                Rule()
                BenefitRow(benefit: benefit)
            }
            Rule()
        }
    }

    // MARK: Plans

    private var planCards: some View {
        // Side by side; one under the other where two columns would squeeze the prices.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: DS.Spacing.s))
            : AnyLayout(HStackLayout(alignment: .top, spacing: DS.Spacing.s))
        let bestValue = UnlockCopy.bestValueLine(plans: plans)
        return layout {
            ForEach(plans) { plan in
                PlanCard(
                    plan: plan,
                    isSelected: plan.kind == selected?.kind,
                    bestValue: plan.kind == .once ? bestValue : nil,
                    reservesTag: bestValue != nil
                ) {
                    guard plan.kind != selected?.kind else { return }
                    Haptics.planChosen()
                    vm.notePlanSelected(plan.kind)
                    withAnimation(reduceMotion ? nil : DS.Motion.planSelect) { picked = plan.kind }
                }
                .disabled(isBusy)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Plans")
        // Room for the half of Once's tag that stands above its card.
        .padding(.top, bestValue == nil ? 0 : max(0, tagHalf + DS.Spacing.xs - DS.Spacing.l))
    }

    /// No plan to show: the store hasn't given a price, and one is never made up here.
    private var plansMissing: some View {
        VStack(spacing: DS.Spacing.s) {
            if isLoadingPlans {
                ProgressView()
                    .tint(DS.Palette.secondary)
                Text(UnlockCopy.plansLoading)
                    .font(.footnote)
                    .foregroundStyle(DS.Palette.secondary)
            } else {
                Text(UnlockCopy.plansUnavailable)
                    .font(.subheadline)
                    .foregroundStyle(DS.Palette.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(UnlockCopy.plansRetry) {
                    Task { await loadPlans() }
                }
                .buttonStyle(.pill(.outline))
                .accessibilityIdentifier("paywall.retryPlans")
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("paywall.plansMissing")
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            if let selected {
                buyButton(selected)
            }
            if let message = UnlockCopy.message(for: status) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(DS.Palette.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.top, DS.Spacing.xs)
                    .transition(.opacity)
                    .accessibilityIdentifier("paywall.message")
            }
            billingNote
                .padding(.top, DS.Spacing.xs)
            restore
            LegalLinks()
        }
    }

    private func buyButton(_ plan: UnlockPlan) -> some View {
        Button {
            Task {
                if await vm.purchaseUnlock(plan.kind) { Haptics.unlocked() }
            }
        } label: {
            ZStack {
                Text(UnlockCopy.buttonTitle(for: plan))
                    .contentTransition(reduceMotion ? .identity : .interpolate)
                    .opacity(isPurchasing ? 0 : 1)
                if isPurchasing {
                    ProgressView()
                        .tint(.white)
                        .transition(.opacity)
                }
            }
            .animation(DS.Motion.calm, value: isPurchasing)
        }
        .buttonStyle(.pill(.brick))
        .allowsHitTesting(!isBusy)
        .accessibilityLabel(UnlockCopy.buttonAccessibilityLabel(for: plan))
        .accessibilityValue(isPurchasing ? "Purchasing" : "")
        .accessibilityIdentifier("paywall.unlock")
    }

    /// How the chosen plan is billed, on its own line above Restore. It keeps the height of the longest
    /// plan's note, so switching plans changes the words in place and nothing under or above it moves:
    /// the note, the button title and the footer all change in the one `planSelect` animation.
    @ViewBuilder private var billingNote: some View {
        if let selected {
            ZStack(alignment: .top) {
                ForEach(plans) { plan in
                    noteText(plan).hidden()
                }
                noteText(selected)
                    .contentTransition(reduceMotion ? .identity : .interpolate)
                    .accessibilityIdentifier("paywall.billingNote")
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func noteText(_ plan: UnlockPlan) -> some View {
        Text(UnlockCopy.billingNote(for: plan))
            .font(.footnote)
            .foregroundStyle(DS.Palette.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var restore: some View {
        Button {
            Task {
                if await vm.restorePurchases() { Haptics.unlocked() }
            }
        } label: {
            HStack(spacing: DS.Spacing.xs) {
                if isRestoring {
                    ProgressView()
                        .controlSize(.small)
                        .tint(DS.Palette.secondary)
                }
                Text(isRestoring ? "Restoring…" : "Restore")
                    .underline()
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(DS.Palette.ink)
            .frame(minWidth: DS.Tap.minimum, minHeight: DS.Tap.minimum)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(isRestoring ? "Restoring" : "Restore purchase")
        .accessibilityIdentifier("paywall.restore")
    }
}

/// One thing the unlock adds: an icon, what it is, and a line on what that means.
private struct BenefitRow: View {
    let benefit: UnlockCopy.Benefit
    @ScaledMetric(relativeTo: .body) private var iconWidth = DS.Paywall.iconColumn

    var body: some View {
        HStack(alignment: .center, spacing: DS.Spacing.s) {
            Image(systemName: benefit.systemImage)
                .font(.body.weight(.medium))
                .foregroundStyle(DS.Palette.ink)
                .frame(width: iconWidth, alignment: .leading)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(benefit.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(DS.Palette.ink)
                Text(benefit.detail)
                    .font(.footnote)
                    .foregroundStyle(DS.Palette.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, DS.Spacing.xs)
        .frame(minHeight: DS.Paywall.benefitMinHeight)
        .accessibilityElement(children: .combine)
    }
}

/// A plan to choose: its name, a mark for whether it's the chosen one, its price, and how it's paid.
/// Once can carry a "Best value" tag on its top edge, with its comparison line under the price.
private struct PlanCard: View {
    let plan: UnlockPlan
    let isSelected: Bool
    /// Once's "Costs less than 2 months of Monthly." Nil hides the tag too.
    var bestValue: String?
    /// Leave room under the top edge for the tag, on every card while one shows, so the names line up.
    var reservesTag = false
    let action: () -> Void

    @ScaledMetric(relativeTo: .subheadline) private var mark = DS.Paywall.mark
    /// The tag's height, measured, so it can sit centred on the card's top edge at any text size.
    @State private var tagHeight: CGFloat = 0
    @ScaledMetric(relativeTo: .caption) private var tagHalf = DS.Paywall.tagHalf

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DS.Paywall.planRadius, style: .continuous)
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                HStack {
                    Text(UnlockCopy.title(for: plan.kind))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DS.Palette.ink)
                    Spacer(minLength: DS.Spacing.xs)
                    selectionMark
                }
                HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xxs) {
                    Text(plan.displayPrice)
                        .dsSerif(38, relativeTo: .largeTitle)
                        .tracking(-1)
                        .foregroundStyle(DS.Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let suffix = UnlockCopy.priceSuffix(for: plan.kind) {
                        Text(suffix)
                            .font(.footnote)
                            .foregroundStyle(DS.Palette.secondary)
                            .lineLimit(1)
                    }
                }
                Text(UnlockCopy.detail(for: plan.kind))
                    .font(.footnote)
                    .foregroundStyle(DS.Palette.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let bestValue {
                    Text(bestValue)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(DS.Palette.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(DS.Paywall.planInset)
            .padding(.top, reservesTag ? max(0, tagHalf + DS.Spacing.xxs - DS.Paywall.planInset) : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                // The shadow goes on the shape, so the text inside doesn't get a halo.
                shape
                    .fill(DS.Palette.card)
                    .softShadow(raised: true)
            }
            .overlay {
                shape.strokeBorder(
                    isSelected ? DS.Palette.ink : DS.Palette.outline,
                    lineWidth: isSelected ? DS.Paywall.selectedRing : DS.Control.ring
                )
            }
            .contentShape(shape)
            // The tag sits across the card's top edge, so the name row stays roomy on narrow cards.
            .overlay(alignment: .top) {
                if bestValue != nil {
                    Chip(text: UnlockCopy.bestValueTag, style: .plain, size: .caption)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tagHeight = $0 }
                        .offset(y: -tagHeight / 2)
                }
            }
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("paywall.plan.\(plan.kind.rawValue)")
    }

    /// The card in one sentence, the tag and its comparison included.
    private var accessibilityLabel: String {
        var label = "\(UnlockCopy.title(for: plan.kind)), \(plan.displayPrice)\(UnlockCopy.priceSuffix(for: plan.kind).map { " \($0)" } ?? ""). \(UnlockCopy.detail(for: plan.kind))"
        if let bestValue { label += " \(UnlockCopy.bestValueTag). \(bestValue)" }
        return label
    }

    /// A filled ink disc with a tick when chosen, an empty ring when not.
    private var selectionMark: some View {
        ZStack {
            Circle()
                .strokeBorder(DS.Palette.secondary, lineWidth: DS.Control.ring)
                .opacity(isSelected ? 0 : 1)
            Circle()
                .fill(DS.Palette.ink)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(DS.Palette.onInk)
                }
                .scaleEffect(isSelected ? 1 : 0.4)
                .opacity(isSelected ? 1 : 0)
        }
        .frame(width: mark, height: mark)
        .accessibilityHidden(true)
    }
}

/// Three photos in a loose pile. They start squared up and fan out as the screen appears; with Reduce
/// Motion they're simply fanned.
private struct PaywallHero: View {
    /// Back to front; the first three are used.
    var photos: [ImageReference] = standardPhotos
    /// Seconds to wait before fanning: in onboarding, until the pile has faded up into place.
    var fanDelay: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var width = DS.Paywall.heroWidth
    @State private var isFanned = false

    /// The pile on the swipe wall, in Settings and after a delete.
    static let standardPhotos: [ImageReference] = [.bundled("photo-coast"), .bundled("photo-hills"), .bundled("photo-sunset")]

    /// Back to front: how far each photo turns, and where it slides to.
    private static let poses: [(degrees: Double, x: CGFloat, y: CGFloat)] = [
        (-11, -16, 4),
        (9, 16, 6),
        (-1, 0, 0),
    ]

    var body: some View {
        let fanned = isFanned || reduceMotion
        ZStack {
            ForEach(Self.poses.indices, id: \.self) { i in
                let pose = Self.poses[i]
                ItemImage(photos[i % max(photos.count, 1)])
                    .frame(width: width, height: width * DS.Paywall.heroAspect)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Paywall.heroRadius, style: .continuous))
                    .cardShadow()
                    .offset(x: fanned ? pose.x : 0, y: fanned ? pose.y : 0)
                    .rotationEffect(.degrees(fanned ? pose.degrees : 0))
            }
        }
        .padding(.horizontal, DS.Spacing.l)
        .task {
            guard !reduceMotion else { return }
            if fanDelay > 0 { try? await Task.sleep(for: .seconds(fanDelay)) }
            withAnimation(DS.Motion.fan) { isFanned = true }
        }
        .accessibilityHidden(true)
    }
}

private extension View {
    /// Onboarding's staggered fade-up, only when the paywall is onboarding's last page.
    @ViewBuilder
    func entrance(order: Int, if active: Bool) -> some View {
        if active { onboardingEntrance(order: order) } else { self }
    }
}

#if DEBUG
#Preview("Paywall") {
    PaywallView {}
        .environment(FeedViewModel.mock(startingAt: .outOfSwipes))
}

#Preview("Dark") {
    PaywallView {}
        .environment(FeedViewModel.mock(startingAt: .outOfSwipes))
        .preferredColorScheme(.dark)
}

#Preview("XXL") {
    PaywallView {}
        .environment(FeedViewModel.mock(startingAt: .outOfSwipes))
        .dynamicTypeSize(.xxLarge)
}

#Preview("Purchasing") {
    let vm = FeedViewModel.mock(startingAt: .outOfSwipes)
    vm.previewWall(status: .purchasing)
    return PaywallView {}.environment(vm)
}

#Preview("Nothing to restore") {
    let vm = FeedViewModel.mock(startingAt: .outOfSwipes)
    vm.previewWall(status: .nothingToRestore)
    return PaywallView {}.environment(vm)
}
#endif
