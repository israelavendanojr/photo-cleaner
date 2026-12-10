//
//  photo_swiperApp.swift
//  photo-swiper
//
//  Created by Israel Avendano Jr. on 10/7/26.
//

import OSLog
import SwiftData
import SwiftUI

@main
struct photo_swiperApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var feed = FeedViewModel.launch()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(feed)
                .tint(DS.Palette.ink)
        }
    }
}

private extension FeedViewModel {
    /// The real library and saved progress by default. In debug builds, `-mockLibrary YES` uses mock
    /// services, `-startAt similar|batch|duplicates|video|pending|outOfSwipes|caughtUp|onboarding`
    /// jumps straight to a mock state, `-resetProgress YES` wipes saved progress first, and
    /// `-resetOnboarding YES` shows onboarding and the swipe hint again. `-unlocked YES|NO` forces the
    /// unlock on or off (saved for the real store; mocks start locked). Mocks never read or write the real saved progress and
    /// never start the feature index; `-mockProgress YES` gives them their own on-disk store, so a
    /// relaunch resumes the mock deck. `-logSimilarity YES` logs each session's similar groups and near misses
    /// (category "similar"). `-swipesLeft N` sets the free swipes left, and `-refillSoon YES` refills
    /// every minute instead of on the shipped interval. `-freeBinMB N` sets the free bin's size, so UI tests
    /// that fill the pile don't depend on `ShippedDefaults.json`. `-simulateComplete YES` shows the library as 100% reviewed
    /// (display only, nothing saved) and forgets that the confetti played, so it plays on the Library tab.
    /// `-resetDevMode YES` turns Developer mode back on, its debug default, whatever an earlier run saved,
    /// so UI tests always find the Admin tab. `-mockHistory YES` fills the mock cleanup history with about ten
    /// weeks of made-up deletes, for the Library dashboard; `-showLibrary YES` opens on that tab, and
    /// `-libraryScrollToBottom YES` scrolls it to the library card. `-limitedAccess YES` makes the mock library
    /// act as if only some photos were shared. With mocks, `-toastSeconds N` keeps the trim toast and the share notice up for
    /// N seconds instead of 4, so UI tests on a slow runner still find them. `-tips NO` turns first-time tips off, and
    /// `-resetTips YES` forgets which ones were seen. `-resetTunables YES` drops Developer mode's saved overrides and
    /// the saved appearance (back to Dark); every UI test launch passes it, so a test that picks Light can't leak.
    /// `-resetTrials YES` forgets the free tries of locked features spent today (JUN-167).
    /// Release builds always run on the real library.
    static func launch() -> FeedViewModel {
        // Files a share left behind when the app last quit mid-share (JUN-8).
        ShareFiles.sweep()
        let vm = launchServices()
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "simulateComplete") {
            vm.admin.debugResetCelebration()
            vm.admin.debugSetSimulatesComplete(true)
        }
        #endif
        return vm
    }

    /// The view model for `launch()`, before display-only debug overrides.
    private static func launchServices() -> FeedViewModel {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "resetOnboarding") {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.hasOnboarded)
            UserDefaults.standard.removeObject(forKey: DefaultsKey.hasSeenSwipeHint)
            UserDefaults.standard.removeObject(forKey: DefaultsKey.hasFinishedPractice)
            UserDefaults.standard.set(true, forKey: DefaultsKey.debugShowOnboarding)
        }
        // `-resetTips YES` forgets which first-time tips were seen or used (JUN-168).
        if UserDefaults.standard.bool(forKey: "resetTips") {
            UserDefaults.standard.removeObject(forKey: TipCoordinator.historyKey)
        }
        // `-resetTrials YES` forgets the free tries of locked features spent today (JUN-167).
        if UserDefaults.standard.bool(forKey: "resetTrials") {
            DefaultsTrialUsesStore(defaults: .standard).clear()
        }
        // `-resetUpsell YES` forgets when the delete offer last showed, so it's due again.
        if UserDefaults.standard.bool(forKey: "resetUpsell") {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.deleteUpsellShownAt)
        }
        // `-resetDevMode YES`: Developer mode is saved, so a test that turned it off would hide the Admin tab
        // from every later run. Uses the normal switch, which debug builds always allow.
        if UserDefaults.standard.bool(forKey: "resetDevMode") {
            DevMode.shared.setEnabled(true)
        }
        // `-resetTunables YES` drops Developer mode's saved free-limit, feature, Top Categories, tip, free-trial and
        // onboarding photo overrides, and the saved appearance, so UI tests run on the defaults (Dark).
        if UserDefaults.standard.bool(forKey: "resetTunables") {
            UserDefaults.standard.removeObject(forKey: DefaultsKey.appearance)
            FreeTierTunables.shared.resetToDefaults()
            FeatureAvailabilityTunables.shared.resetToDefaults()
            TopCategoriesTunables.shared.resetToDefaults()
            TipTunables.shared.resetToDefaults()
            TrialTunables.shared.resetToDefaults()
            OnboardingPhotoSettings.shared.resetToDefaults()
        }
        if LibraryServices.usesMock {
            let entitlements = EntitlementServices.make(mock: true)
            let suite = "mock.reminders"
            let reminderDefaults = UserDefaults(suiteName: suite) ?? .standard
            reminderDefaults.removePersistentDomain(forName: suite)
            let notifier = RefillNotifier(center: SystemNotificationCenter(), defaults: reminderDefaults)
            let allowance = debugSwipesLeft.map { SwipeAllowance(balance: $0, tunables: allowanceTunables, now: .now) }
            if let raw = UserDefaults.standard.string(forKey: "startAt"), let start = MockStart(rawValue: raw) {
                return .mock(startingAt: start, entitlements: entitlements, allowance: allowance,
                             freeTier: .shared, features: .shared, notifier: notifier, compression: .shared, topCategories: .shared,
                             onboardingPhotos: .shared, toastDuration: debugToastDuration,
                             tipTunables: .shared, tipsEnabled: debugTipsEnabled, trialTunables: .shared,
                             trialStore: DefaultsTrialUsesStore(defaults: .standard))
            }
            return FeedViewModel(
                library: MockPhotoLibrary(grantedAccess: UserDefaults.standard.bool(forKey: "limitedAccess") ? .limited : .full),
                builder: MockFeedBuilder(), store: mockProgressStore(), entitlements: entitlements,
                allowanceStore: SwipeAllowanceStore(initial: allowance), freeTier: .shared, features: .shared, notifier: notifier,
                editor: MockVideoEditor(), photoEditor: MockPhotoEditor(), sharer: MockMediaSharer(), compression: .shared,
                topCategories: .shared, onboardingPhotos: .shared, toastDuration: debugToastDuration,
                tipTunables: .shared, tipsEnabled: debugTipsEnabled, trialTunables: .shared,
                trialStore: DefaultsTrialUsesStore(defaults: .standard)
            )
        }
        if let left = debugSwipesLeft {
            SwipeAllowanceStore(defaults: .standard).save(SwipeAllowance(balance: left, tunables: allowanceTunables, now: .now))
        }
        #endif
        return real(entitlements: EntitlementServices.make(mock: false))
    }

    /// The product analytics logger for a real launch (JUN-151): PostHog where `AnalyticsPolicy` allows it, which
    /// in a debug build means Admin Tools' "Send analytics" is on, and never under tests. Mocks never reach here.
    /// Even then PostHog is only set up while "Share usage data" is on (`SwitchingProductEvents`).
    static func productEvents() -> any ProductEventLogging {
        #if DEBUG
        let isDebug = true
        let adminSendOn = UserDefaults.standard.bool(forKey: DefaultsKey.debugSendAnalytics)
        #else
        let isDebug = false
        let adminSendOn = false
        #endif
        guard AnalyticsPolicy.shouldSend(isDebug: isDebug, isRunningTests: AnalyticsPolicy.isRunningTests, usesMock: false,
                                         adminSendOn: adminSendOn, hasToken: !AppInfo.posthogToken.isEmpty) else {
            return NoProductEvents()
        }
        let sharing = UserDefaults.standard.object(forKey: DefaultsKey.shareUsage) as? Bool ?? true
        return SwitchingProductEvents(sharing: sharing) {
            PostHogProductEvents(token: AppInfo.posthogToken, host: AppInfo.posthogHost)
        }
    }

    /// Saved progress and the feature index share one on-disk container.
    static func real(entitlements: any EntitlementStore) -> FeedViewModel {
        let library = PhotoKitLibrary()
        let events = productEvents()
        let container: ModelContainer
        do {
            container = try SwiftDataProgressStore.makeContainer()
        } catch {
            // Keep the app usable; progress just won't outlive this launch, and nothing is indexed.
            // The saved file is left alone, and the user is told rather than seeing their pile vanish.
            Logger.app(category: "progress").error("Couldn't open saved progress: \(error)")
            assertionFailure("Couldn't open saved progress: \(error)")
            return FeedViewModel(
                library: library, builder: PhotoKitFeedBuilder(), store: InMemoryProgressStore(), entitlements: entitlements,
                allowanceStore: SwipeAllowanceStore(defaults: .standard), freeTier: .shared, features: .shared,
                progressLoadFailed: true, editor: PhotoKitVideoEditor(), photoEditor: PhotoKitPhotoEditor(), sharer: PhotoKitMediaSharer(),
                compression: .shared, topCategories: .shared, onboardingPhotos: .shared, events: events, tipTunables: .shared,
                trialTunables: .shared, trialStore: DefaultsTrialUsesStore(defaults: .standard)
            )
        }
        let store = SwiftDataProgressStore(container: container)
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "resetProgress") {
            store.reset()
            try? FileManager.default.removeItem(at: DashboardController.defaultCacheURL)
        }
        #endif
        let index = FeatureIndex(container: container)
        let indexer = LibraryIndexer(source: PhotoKitIndexSource(), analyzer: VisionImageAnalyzer(), index: index,
                                     canPrune: { library.currentAccess() == .full })
        return FeedViewModel(
            library: library,
            builder: PhotoKitFeedBuilder(index: index),
            store: store,
            entitlements: entitlements,
            indexScheduler: IndexScheduler(indexer: indexer, library: library),
            firstSessionMinimum: FeedViewModel.onboardingPreparingMinimum,
            allowanceStore: SwipeAllowanceStore(defaults: .standard),
            freeTier: .shared,
            features: .shared,
            notifier: RefillNotifier(center: SystemNotificationCenter(), defaults: .standard),
            dashboardCache: DashboardController.defaultCacheURL,
            editor: PhotoKitVideoEditor(),
            photoEditor: PhotoKitPhotoEditor(),
            sharer: PhotoKitMediaSharer(),
            compression: .shared, topCategories: .shared, onboardingPhotos: .shared, events: events, tipTunables: .shared,
            trialTunables: .shared, trialStore: DefaultsTrialUsesStore(defaults: .standard)
        )
    }

    /// The live free-tier tunables (`-refillSoon YES` is applied in `FreeTierLimits.launch`).
    static var allowanceTunables: SwipeAllowance.Tunables { FreeTierTunables.shared.limits.allowance }

    #if DEBUG
    /// `-mockProgress YES`: saved mock progress in its own file, apart from the real one. Otherwise in memory.
    /// `-mockHistory YES` gives an empty history about ten weeks of made-up cleanups.
    static func mockProgressStore() -> any ProgressStoring {
        let store = savedMockProgressStore() ?? InMemoryProgressStore()
        if UserDefaults.standard.bool(forKey: "mockHistory"), store.cleanupHistory().isEmpty {
            store.recordCleanup(MockHistory.entries(now: .now))
        }
        return store
    }

    private static func savedMockProgressStore() -> (any ProgressStoring)? {
        guard UserDefaults.standard.bool(forKey: "mockProgress") else { return nil }
        let url = URL.applicationSupportDirectory.appending(path: "mock-progress.store")
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        guard let container = try? SwiftDataProgressStore.makeContainer(url: url) else { return nil }
        let store = SwiftDataProgressStore(container: container, defaults: nil)
        if UserDefaults.standard.bool(forKey: "resetProgress") { store.reset() }
        return store
    }

    /// `-swipesLeft N`.
    static var debugSwipesLeft: Int? {
        UserDefaults.standard.object(forKey: "swipesLeft") == nil ? nil : UserDefaults.standard.integer(forKey: "swipesLeft")
    }

    /// `-toastSeconds N`: how long the trim toast and the share notice stay up in mock runs. 4 s otherwise, as in Release.
    /// `-tips NO` turns first-time tips off (JUN-168), which UI tests do so a tip never lands on what they tap.
    /// On unless asked.
    static var debugTipsEnabled: Bool {
        UserDefaults.standard.object(forKey: "tips") == nil || UserDefaults.standard.bool(forKey: "tips")
    }

    static var debugToastDuration: Duration {
        let seconds = UserDefaults.standard.integer(forKey: "toastSeconds")
        return seconds > 0 ? .seconds(seconds) : .seconds(4)
    }
    #endif
}
