import Foundation

/// A refill reminder Admin Tools can raise as a test notification.
enum AdminNotification: String, CaseIterable, Identifiable {
    /// The next refill after hitting zero.
    case refill
    /// The balance back at the cap.
    case full

    var id: Self { self }

    var title: String {
        switch self {
        case .refill: "Swipes are back"
        case .full: "Swipes are full"
        }
    }

    /// Which list of lines the real reminder picks from.
    var copyKind: ReminderCopy.Kind {
        switch self {
        case .refill: .next
        case .full: .full
        }
    }

    /// The real reminder's id with the test prefix, so it shows in the foreground and is never
    /// cancelled or counted with the real ones.
    var testID: String {
        RefillReminder.testIDPrefix + copyKind.id
    }
}

/// Whether test notifications can show.
enum AdminNotificationPermission: Equatable {
    case granted, denied, notAsked
}

/// The Admin tab's tools, shown in Developer mode (see `DevMode`). Views reach it as `vm.admin`.
///
/// It changes the deck only through `FeedViewModel`'s own intents, so nothing outside the view model
/// can set its state; it reaches the collaborators and the entitlement store directly, as the view
/// model would.
@MainActor
final class AdminController {
    private unowned let vm: FeedViewModel
    private let entitlements: any EntitlementStore
    private let defaults: UserDefaults
    /// Nil where notifications can't be raised (tests and previews without one).
    private let notifier: RefillNotifier?
    private let now: () -> Date

    init(vm: FeedViewModel, entitlements: any EntitlementStore, defaults: UserDefaults,
         notifier: RefillNotifier? = nil, now: @escaping () -> Date = Date.init) {
        self.vm = vm
        self.entitlements = entitlements
        self.defaults = defaults
        self.notifier = notifier
        self.now = now
    }

    /// Replaces the free swipes left. Nil fills them to the cap.
    func debugSetSwipes(_ balance: Int?) {
        vm.gate.debugSetSwipes(balance)
    }

    #if DEBUG
    /// Flips the stand-in purchase. Only the mock store can, and mocks are debug-only.
    func debugSetUnlocked(_ unlocked: Bool) {
        (entitlements as? DebugEntitlementStore)?.setUnlocked(unlocked)
        if unlocked { vm.reminders.cancelAll() }
    }
    #endif

    /// The override over the real StoreKit store. Nil on mocks, which use `debugSetUnlocked`.
    var debugUnlockOverride: UnlockOverride? {
        (entitlements as? DebugOverrideEntitlementStore)?.override
    }

    /// What StoreKit itself says, under the override. Nil on mocks.
    var debugStoreKitUnlocked: Bool? {
        (entitlements as? DebugOverrideEntitlementStore)?.base.isUnlocked
    }

    func debugSetUnlockOverride(_ override: UnlockOverride) {
        (entitlements as? DebugOverrideEntitlementStore)?.setOverride(override)
        if vm.isUnlocked { vm.reminders.cancelAll() }
    }

    /// Onboarding, its practice deck and the swipe hint show again on the next launch.
    func debugResetOnboarding() {
        defaults.removeObject(forKey: DefaultsKey.hasOnboarded)
        defaults.removeObject(forKey: DefaultsKey.hasSeenSwipeHint)
        defaults.removeObject(forKey: DefaultsKey.hasFinishedPractice)
        // Access is usually granted by now, which on its own skips onboarding.
        defaults.set(true, forKey: DefaultsKey.debugShowOnboarding)
    }

    /// Forgets every saved decision, the pile, and preferences, then deals a fresh first deck.
    func debugClearAllDecisions() async {
        await vm.adminClearAllDecisions()
    }

    /// Progress reads 100% while on. Only what's shown changes; nothing is saved.
    func debugSetSimulatesComplete(_ on: Bool) {
        vm.adminSetSimulatesComplete(on)
    }

    /// Plays the 100% confetti now.
    func debugPlayCelebration() {
        vm.adminRequestCelebration()
    }

    /// Forgets that the 100% confetti played, so it plays again at 100%.
    func debugResetCelebration() {
        vm.adminResetCelebration()
    }

    // MARK: Upsell

    /// The next delete offers the unlock again: forgets when it last showed and that the wall showed this session.
    func adminResetDeleteUpsell() {
        vm.followUps.adminResetDeleteUpsell()
    }

    /// Readies an upsell screen the Admin tab is about to show over itself: a plausible headline for the
    /// post-delete offer, or the real wall (RootView presents it over any tab). The sheets and the
    /// onboarding pitch are presented by the Admin tab, so closing them lands back there.
    func adminRaiseUpsell(_ screen: AdminUpsell) {
        switch screen {
        case .postDelete: vm.followUps.adminPickFreedBytes()
        case .wall: vm.presentWall()
        case .onboarding, .unlockSheet: break
        }
    }

    // MARK: Notifications

    /// How long after "Raise" a test notification fires: long enough to lock the phone or leave the app.
    static let notificationDelay: TimeInterval = 5

    var canRaiseNotifications: Bool { notifier != nil }

    func notificationPermission() async -> AdminNotificationPermission {
        guard let notifier else { return .denied }
        if await notifier.isDenied() { return .denied }
        return await notifier.canAsk() ? .notAsked : .granted
    }

    /// Shows the system prompt if it hasn't been answered. Doesn't opt in to refill reminders.
    func requestNotificationPermission() async -> AdminNotificationPermission {
        await notifier?.requestPermissionOnly()
        return await notificationPermission()
    }

    /// Schedules a test copy of the reminder `notificationDelay` from now, with a line picked the way the
    /// real ones are, from the same rotation, so two raises in a row read differently. The real
    /// reminders' schedule, opt-in, daily cap and quiet hours are untouched. Returns what was scheduled.
    @discardableResult
    func raiseNotification(_ kind: AdminNotification) async -> RefillReminder? {
        guard let notifier else { return nil }
        let body = notifier.testBody(for: kind.copyKind)
        let reminder = RefillReminder(id: kind.testID, fireAt: now().addingTimeInterval(Self.notificationDelay), body: body)
        await notifier.raiseTest(reminder)
        return reminder
    }

    // MARK: Mock cards

    /// Queues an Admin Tools mock card at the top of the deck, after any already queued. Stays on the Admin tab.
    func adminInsertMockCard(_ card: FeedCard) {
        vm.adminInsertMockCard(card)
    }

    /// Takes the mock cards still ahead out of the deck. Swiped ones stay behind until trimmed.
    func adminRemoveMockCards() {
        vm.adminRemoveMockCards()
    }

    // MARK: Developer mode

    /// Settings' Developer mode switch. Turning it off also drops the unlock override and the
    /// simulated 100%, and the free tier goes back to its defaults.
    func setDevModeEnabled(_ enabled: Bool) {
        let before = vm.allowanceTunables
        DevMode.shared.setEnabled(enabled)
        devModeChanged(from: before)
    }

    /// A tap on Settings' version row. Returns the toast to show when it flipped Developer mode.
    func registerVersionTap() -> String? {
        let before = vm.allowanceTunables
        guard let toast = DevMode.shared.registerVersionTap() else { return nil }
        devModeChanged(from: before)
        return toast
    }

    /// Changes one free-tier limit; it applies right away.
    func setFreeTierValue(_ tunable: FreeTierTunable, _ value: Int) {
        let before = vm.allowanceTunables
        vm.freeTier.set(tunable, value)
        freeTierChanged(from: before)
    }

    func resetFreeTierToDefaults() {
        let before = vm.allowanceTunables
        vm.freeTier.resetToDefaults()
        freeTierChanged(from: before)
    }

    // MARK: Compression levels

    /// Changes one compression setting. The next estimate, preview and export use it.
    func setCompressionValue(_ tunable: CompressionTunable, _ value: Int) {
        vm.compression.set(tunable, value)
    }

    func resetCompressionToDefaults() {
        vm.compression.resetToDefaults()
    }

    // MARK: Onboarding photos

    /// Stock or illustrated photos in onboarding. Onboarding follows it at once.
    func setOnboardingPhotoStyle(_ style: OnboardingPhotoStyle) {
        vm.onboardingPhotoSettings.setStyle(style)
    }

    /// Whether the user's Favorites replace the onboarding photos once access is granted.
    func setUsesOnboardingFavorites(_ uses: Bool) {
        vm.onboardingPhotoSettings.setUsesFavorites(uses)
    }

    // MARK: Top Categories

    /// Changes one Top Categories limit. The Library follows it at once.
    func setTopCategoriesValue(_ tunable: TopCategoriesTunable, _ value: Int) {
        vm.topCategories.set(tunable, value)
    }

    func resetTopCategoriesToDefaults() {
        vm.topCategories.resetToDefaults()
    }

    // MARK: Tips

    /// Changes tips' spacing (JUN-168). The next tip follows it.
    func setTipValue(_ tunable: TipTunable, _ value: Int) {
        vm.tipTunables.set(tunable, value)
    }

    func resetTipsToDefaults() {
        vm.tipTunables.resetToDefaults()
    }

    // MARK: Free trials

    /// Changes one locked feature's free tries a day (JUN-167). The viewers follow it at once.
    func setTrialValue(_ tunable: TrialTunable, _ value: Int) {
        vm.trialTunables.set(tunable, value)
    }

    func resetTrialsToDefaults() {
        vm.trialTunables.resetToDefaults()
    }

    /// Forgets the free tries spent today, so each locked feature has its full count again.
    func debugResetTrials() {
        vm.trials.reset()
    }

    /// Every tip can show again, as after "Replay tutorial".
    func showEveryTipAgain() {
        vm.tips.resetAll()
    }

    /// Shows `tip` at its next moment, ignoring spacing, its swipe wait and whether it was seen (JUN-191).
    /// False, with nothing queued, when its feature is off for the plan, since it could never show.
    @discardableResult
    func raiseTip(_ tip: FeatureTip) -> Bool {
        guard TipScheduler.isAvailable(tip, access: vm.featureAccess) else { return false }
        vm.tips.raise(tip)
        return true
    }

    /// The raised tip stops waiting.
    func cancelRaisedTip() {
        vm.tips.cancelRaise()
    }

    // MARK: Feature availability

    /// Changes what one plan gets of a feature. The next page follows it; `adminRebuildDeck()` applies it now.
    func setFeatureAccess(_ feature: TierFeature, on plan: Plan, _ access: FeatureAccess) {
        vm.features.set(feature, on: plan, access)
    }

    func resetFeatureAvailability() {
        vm.features.resetToDefaults()
    }

    // MARK: Save as defaults

    /// Every value of the six tunable sets as tuned on this phone, in `ShippedDefaults.json`'s format
    /// (JUN-128). Shared or copied off the phone and brought in with `make import-defaults`. Launch
    /// arguments, swipes left, mock cards, the unlock override and the simulated 100% aren't in it.
    func shippedDefaultsExport() -> Data {
        ShippedDefaults.tuned(freeTier: vm.freeTier, features: vm.features,
                              topCategories: vm.topCategories, compression: vm.compression,
                              tips: vm.tipTunables, trials: vm.trialTunables).encoded()
    }

    /// Deals a fresh deck on the current rules, keeping every decision.
    func adminRebuildDeck() async {
        await vm.adminRebuildDeck()
    }

    private func devModeChanged(from before: SwipeAllowance.Tunables) {
        if !DevMode.shared.isEnabled {
            (entitlements as? DebugOverrideEntitlementStore)?.setOverride(.off)
            if vm.debugSimulatesComplete { debugSetSimulatesComplete(false) }
        }
        freeTierChanged(from: before)
    }

    /// Fits the saved allowance to new swipe tunables, and re-times a pending refill reminder.
    private func freeTierChanged(from before: SwipeAllowance.Tunables) {
        guard vm.gate.fitAllowance(from: before) else { return }
        if !vm.isUnlocked, vm.allowance.remaining == 0, vm.isRemindersOptedIn {
            vm.reminders.cancelAll()
            Task { await vm.scheduleReminders() }
        }
    }
}
