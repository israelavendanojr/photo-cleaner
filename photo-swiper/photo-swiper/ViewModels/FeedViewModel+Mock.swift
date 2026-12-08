import Foundation

// MARK: - Mock setup

#if DEBUG
extension FeedViewModel {
    /// Named starting points for previews and `-startAt` launch arguments.
    enum MockStart: String {
        case first, video, similar, batch, duplicates, onboarding
        /// Partway through the first page with a few deletes pending, and the video it kept waiting to be trimmed.
        case pending
        /// Locked with no swipes left, the wall up over the deck.
        case outOfSwipes
        case caughtUp
    }

    /// Mocks start locked unless `entitlements` says otherwise (or `-unlocked YES` in debug builds),
    /// with a full allowance unless `allowance` says otherwise.
    static func mock(
        startingAt start: MockStart = .first,
        entitlements: (any EntitlementStore)? = nil,
        allowance: SwipeAllowance? = nil,
        allowanceTunables: SwipeAllowance.Tunables = .standard,
        freeTier: FreeTierTunables? = nil,
        features: FeatureAvailabilityTunables? = nil,
        notifier: RefillNotifier? = nil,
        compression: CompressionTunables? = nil,
        topCategories: TopCategoriesTunables? = nil,
        onboardingPhotos: OnboardingPhotoSettings? = nil,
        toastDuration: Duration = .seconds(4),
        tipTunables: TipTunables? = nil,
        tipsEnabled: Bool = true,
        trialTunables: TrialTunables? = nil,
        trialStore: (any TrialUsesStoring)? = nil,
        defaults: UserDefaults = .standard
    ) -> FeedViewModel {
        let entitlements = entitlements ?? EntitlementServices.make(mock: true)
        if start == .onboarding {
            // Unstarted, on a library that hasn't been asked yet, with nothing remembered.
            // Previews get a stand-in notification center that hasn't asked, so the reminders step shows.
            let suite = "mock.onboarding"
            let defaults = UserDefaults(suiteName: suite) ?? .standard
            defaults.removePersistentDomain(forName: suite)
            return FeedViewModel(
                library: MockPhotoLibrary(needsPrompt: true),
                builder: MockFeedBuilder(growsOverTime: true),
                entitlements: entitlements,
                defaults: defaults,
                firstSessionMinimum: onboardingPreparingMinimum,
                allowanceTunables: allowanceTunables,
                freeTier: freeTier,
                features: features,
                notifier: notifier ?? RefillNotifier(center: PreviewNotificationCenter(), defaults: defaults),
                onboardingPhotos: onboardingPhotos,
                toastDuration: toastDuration,
                tipTunables: tipTunables,
                tipsEnabled: tipsEnabled,
                trialTunables: trialTunables,
                trialStore: trialStore
            )
        }
        let builder = MockFeedBuilder()
        let library = MockPhotoLibrary()
        let vm = FeedViewModel(
            library: library,
            builder: builder,
            entitlements: entitlements,
            session: builder.makeSessionNow(number: 1),
            stats: LibraryStats(totalItems: library.totalItems, reviewedItems: library.reviewedItems, freedBytes: 0),
            allowanceStore: SwipeAllowanceStore(initial: allowance),
            allowanceTunables: allowanceTunables,
            freeTier: freeTier,
            features: features,
            notifier: notifier,
            editor: MockVideoEditor(),
            photoEditor: MockPhotoEditor(),
            sharer: MockMediaSharer(),
            compression: compression,
            topCategories: topCategories,
            onboardingPhotos: onboardingPhotos,
            toastDuration: toastDuration,
            tipTunables: tipTunables,
            tipsEnabled: tipsEnabled,
            trialTunables: trialTunables,
            trialStore: trialStore,
            defaults: defaults
        )
        switch start {
        case .first:
            break
        case .video:
            vm.debugMoveToFirstCard { if case .video = $0 { true } else { false } }
        case .similar:
            vm.debugMoveToFirstCard { if case .similar = $0 { true } else { false } }
        case .batch:
            vm.debugMoveToFirstCard { if case .batch = $0 { true } else { false } }
        case .duplicates:
            vm.debugMoveToFirstCard { if case .duplicates = $0 { true } else { false } }
        case .pending:
            vm.simulateSwipes(10)
        case .outOfSwipes:
            vm.debugMove(to: 4)
            vm.gate.allowance = SwipeAllowance(balance: 0, tunables: allowanceTunables, now: .now)
            vm.presentWall()
        case .caughtUp:
            vm.debugDeal(Session(number: 2, cards: []))
        case .onboarding:
            break
        }
        return vm
    }
}
#endif

#if DEBUG
extension FeedViewModel {

    /// Shows a wall state without going through a purchase, for previews.
    func previewWall(status: PaywallStatus) {
        gate.isWallPresented = true
        gate.paywallStatus = status
    }

    /// Decides the next `count` cards with a plausible mix of deletes, keeps, and laters.
    private func simulateSwipes(_ count: Int) {
        gate.chargesSwipes = false
        defer { gate.chargesSwipes = true }
        var videos = 0
        for _ in 0..<count where phase == .feed && currentCard != nil {
            let isVideo = if case .video = currentCard { true } else { false }
            let direction: SwipeDirection = switch index % 9 {
            case _ where isVideo: .right
            case 2, 6: .right
            case 4 where index < 20: .up
            default: .left
            }
            if let card = currentCard {
                // Kept videos are edited in turn (trimmed to their first quarter, compressed, then both),
                // so the bin's Edits section shows every kind of row.
                if case .video(let item) = card, let duration = item.duration {
                    let quarter = TrimRange(start: 0, end: duration / 4)
                    let edit = switch videos % 3 {
                    case 0: PendingEdit(range: quarter, originalDuration: duration)
                    case 1: PendingEdit(originalDuration: duration, compression: .balanced, compressedBytes: item.bytes * 3 / 10)
                    default: PendingEdit(range: quarter, originalDuration: duration, compression: .max, compressedBytes: item.bytes / 20)
                    }
                    videos += 1
                    decideEdit(edit, cardID: card.id)
                } else {
                    decide(direction, cardID: card.id)
                }
            }
        }
        dismissChip()
    }
}
#endif
