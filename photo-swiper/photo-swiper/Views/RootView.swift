import StoreKit
import SwiftUI

/// Switches between onboarding, the tabs (feed, library, and Admin in Developer mode), and the access states.
struct RootView: View {
    @Environment(FeedViewModel.self) private var vm
    @State private var tab: AppTab = .feed
    @State private var isPilePresented = false
    /// The unlock offered after a free user's delete.
    @State private var isUpsellPresented = false
    /// The tabs' bottom safe area, tab bar included.
    @State private var tabBarInset: CGFloat = 0
    /// The feed is about to replace onboarding, so its first deck deals in.
    @State private var dealsInDeck = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.requestReview) private var requestReview
    private let router = NotificationRouter.shared
    private let devMode = DevMode.shared

    var body: some View {
        ZStack {
            PaperBackground()
            switch vm.phase {
            case .loading:
                DelayedProgressView()
            case .onboarding:
                OnboardingView()
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .onAppear { dealsInDeck = true }
            case .noAccess:
                LibraryAccessView()
                    .transition(.opacity)
            case .feed, .caughtUp:
                tabs
                    .transition(.opacity)
            }
        }
        .environment(\.dealsInFirstDeck, dealsInDeck)
        // Settings' Appearance, Dark unless chosen (JUN-153), on the whole window so every sheet follows it.
        .windowColorScheme(vm.appearance.colorScheme)
        .animation(DS.Motion.gentle, value: vm.phase)
        .onChange(of: vm.phase) { old, new in
            // Only the feed that replaces onboarding deals in.
            if old != .onboarding, new != .onboarding { dealsInDeck = false }
            // The feed's own sheets and menus went with it, without saying so.
            if new != .feed { vm.tipLeftFeed() }
        }
        .onChange(of: scenePhase) { _, phase in
            // Refills earned while away land on return.
            if phase == .active { vm.refreshAllowance() }
            if phase == .background { vm.sceneBackgrounded() }
        }
        .onChange(of: devMode.isEnabled) { _, enabled in
            // Developer mode went off with the Admin tab up: it's gone, so back to the feed.
            tab = AppTab.fallback(tab, devModeEnabled: enabled)
        }
        .onChange(of: router.feedRequests) {
            // A refill reminder was tapped.
            tab = .feed
        }
        // Initial too, so a tap that launched the app, handled before this view was up, is still reported.
        .onChange(of: router.feedRequests, initial: true) {
            if let tap = router.consumeReminderTap() { vm.reminderOpened(tap) }
        }
        .alert("Couldn't load your saved progress", isPresented: progressLoadNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your photos are untouched.")
        }
        .sheet(isPresented: $isPilePresented) {
            PendingPileView(showsDone: true)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground { PaperBackground() }
                .presentationCornerRadius(DS.Radius.card)
        }
        // A locked feature the user tried to commit. Closing it without buying lets the view model
        // deal a locked card as its photos (`lockedPromptDismissed`).
        .sheet(isPresented: lockedPrompt) {
            UnlockSheet(source: .lockedFeature)
                .presentationDragIndicator(.visible)
                .presentationBackground { PaperBackground() }
                .presentationCornerRadius(DS.Radius.card)
        }
        .sheet(isPresented: $isUpsellPresented) {
            UnlockSheet(source: .postDelete)
                .presentationDragIndicator(.visible)
                .presentationBackground { PaperBackground() }
                .presentationCornerRadius(DS.Radius.card)
        }
        .task(id: vm.isDeleteUpsellDue) {
            guard vm.isDeleteUpsellDue else { return }
            // Let the pile finish closing first.
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled, vm.isDeleteUpsellDue else { return }
            // Never over the wall, or once unlocked meanwhile.
            let shows = !vm.isWallPresented && !vm.isUnlocked
            if shows { isUpsellPresented = true }
            vm.finishDeleteUpsell(shown: shows)
        }
        .onChange(of: vm.isUnlocked) {
            vm.entitlementChanged()
        }
        // Nothing tips over a sheet, the paywall or another tab (JUN-168). Opening the pile is what the bin's tip teaches.
        .onChange(of: isPilePresented) { _, isUp in
            if isUp {
                vm.tipFeatureUsed(.bin)
                vm.pileOpened()
            }
            vm.tipCover(.pile, isUp: isUp)
        }
        .onChange(of: vm.lockedPrompt != nil) { _, isUp in vm.tipCover(.paywall, isUp: isUp) }
        .onChange(of: isUpsellPresented) { _, isUp in vm.tipCover(.upsell, isUp: isUp) }
        .onChange(of: vm.isWallPresented) { _, isUp in vm.tipCover(.wall, isUp: isUp) }
        .onChange(of: vm.isProgressLoadNoticePresented, initial: true) { _, isUp in vm.tipCover(.alert, isUp: isUp) }
        .onChange(of: tab, initial: true) { old, tab in
            vm.tipCover(.otherTab, isUp: tab != .feed)
            if old == .feed, tab != .feed { vm.feedLeft() }
        }
        .task(id: vm.isReviewPromptDue) {
            guard vm.isReviewPromptDue else { return }
            // Let the pile finish closing first.
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled, vm.isReviewPromptDue else { return }
            // Never over the wall or right after a purchase.
            let asks = !vm.isWallPresented && !vm.purchasedThisLaunch
            if asks { requestReview() }
            vm.finishReviewPrompt(asked: asks)
        }
        .task {
            await vm.start()
            #if DEBUG
            // `-showLibrary YES` opens on the Library tab, for screenshots.
            if UserDefaults.standard.bool(forKey: "showLibrary") { tab = .library }
            // `-showPile YES` opens the pending pile at launch.
            if UserDefaults.standard.bool(forKey: "showPile") { isPilePresented = true }
            #endif
        }
    }

    /// The paywall for a locked feature. Closing it tells the view model, which may unbundle the card.
    private var lockedPrompt: Binding<Bool> {
        Binding(get: { vm.lockedPrompt != nil }, set: { if !$0 { vm.lockedPromptDismissed() } })
    }

    /// Shown once when saved progress couldn't be opened at launch.
    private var progressLoadNotice: Binding<Bool> {
        Binding(get: { vm.isProgressLoadNoticePresented }, set: { if !$0 { vm.dismissProgressLoadNotice() } })
    }

    /// Every tab stays mounted so the deck keeps its place while another is up.
    private var tabs: some View {
        ZStack {
            feedTab
                .tabVisibility(tab == .feed)
            LibraryView(isActive: tab == .library)
                .tabVisibility(tab == .library)
            if devMode.isEnabled {
                AdminToolsView(isActive: tab == .admin, onOpenFeed: { tab = .feed }, onOpenLibrary: { tab = .library })
                    .tabVisibility(tab == .admin)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { tabBarInset = $0 }
        // The dashboard asks for the feed: a suggestion was tapped, or "Start reviewing".
        .onChange(of: vm.feedRequests) { tab = .feed }
        .environment(\.tabBarInset, tabBarInset)
        // Over whichever tab is up, and over caught up too, so Admin Tools can raise it from their tab.
        .sheet(isPresented: Bindable(vm).isWallPresented) {
            SwipeWallView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground { PaperBackground() }
                .presentationCornerRadius(DS.Radius.card)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PillTabBar(items: AppTab.visible(devModeEnabled: devMode.isEnabled).map(\.tabItem), selection: $tab)
                .padding(.top, DS.Spacing.xs)
                .padding(.bottom, DS.Spacing.xxs)
        }
    }

    @ViewBuilder
    private var feedTab: some View {
        switch vm.phase {
        case .caughtUp:
            CaughtUpView()
                .transition(.opacity)
        default:
            FeedView(onOpenPile: { isPilePresented = true })
                .transition(.opacity)
        }
    }
}

/// A spinner that only shows if loading takes a moment, so a quick launch into onboarding or
/// the feed doesn't flash it.
private struct DelayedProgressView: View {
    @State private var isShown = false

    var body: some View {
        ProgressView()
            .tint(DS.Palette.secondary)
            .opacity(isShown ? 1 : 0)
            .task {
                try? await Task.sleep(for: .seconds(0.6))
                withAnimation(.easeIn(duration: 0.2)) { isShown = true }
            }
    }
}

extension EnvironmentValues {
    /// How far the tab bar reaches up from the bottom edge, home indicator included. Zero outside the tabs.
    /// Screens pushed inside a tab don't always get the tab bar's inset, so they can pad by what's missing.
    @Entry var tabBarInset: CGFloat = 0
}

private extension View {
    /// Crossfades a tab in or out without unmounting it.
    func tabVisibility(_ isVisible: Bool) -> some View {
        opacity(isVisible ? 1 : 0)
            .animation(.easeInOut(duration: 0.22), value: isVisible)
            .allowsHitTesting(isVisible)
            .accessibilityHidden(!isVisible)
    }
}

#if DEBUG
#Preview {
    RootView()
        .environment(FeedViewModel.mock())
}
#endif
