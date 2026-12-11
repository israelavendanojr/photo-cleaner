import Foundation
import Testing
@testable import photo_swiper

/// Deals one fixed deck, then nothing, so paging never changes what's on the table.
private final class LockedDeckBuilder: FeedBuilding, @unchecked Sendable {
    private let cards: [FeedCard]
    private var dealt = false

    init(_ cards: [FeedCard]) {
        self.cards = cards
    }

    func makeSession(number: Int, options: FeedOptions) async -> Session {
        defer { dealt = true }
        return Session(number: number, cards: dealt ? [] : cards)
    }
}

/// A locked feature (JUN-87) can be seen and tried, but committing it opens the paywall and is a no-op
/// for the model: nothing decided, no swipe charged, no undo step, the deck where it was, nothing saved.
@MainActor
struct LockedFeatureTests {
    private let tunables = SwipeAllowance.Tunables(cap: 20, refillAmount: 10, refillInterval: 6 * 3600)
    private let clock = TestClock()

    private func item(_ id: String) -> LibraryItem {
        LibraryItem(id: id, kind: .photo, date: .now, location: nil, bytes: 1_000_000, image: .bundled("photo-sunset"))
    }

    private var photo: FeedCard { .photo(item("A")) }
    private var similar: FeedCard {
        .similar(SimilarGroup(id: "S", items: [item("S1"), item("S2"), item("S3")], bestID: "S1", reason: "Sharpest of the set"))
    }

    private var duplicates: FeedCard {
        .duplicates(DuplicateGroup(id: "D", items: [item("D1"), item("D2")], keepID: "D1", reason: "Highest resolution"))
    }

    private var batch: FeedCard {
        .batch(ItemBatch(id: "X", kind: .screenshots, label: "Screenshots", title: "2 screenshots", items: [item("X1"), item("X2")]))
    }

    private var video: LibraryItem {
        LibraryItem(id: "V", kind: .video(duration: 100), date: .now, location: nil, bytes: 400_000_000, image: .bundled("photo-sunset"))
    }

    private var videoCard: FeedCard { .video(video) }

    /// The ID a photo gets as a card of its own.
    private func single(_ id: LibraryItem.ID) -> FeedCard.ID { FeedCard.photo(item(id)).id }

    private static let lockedForFree = PlanAccess(free: .locked, paid: .unlocked)

    /// Every bundle, the trimmer and compression locked on the free plan. No free tries unless `trials` gives some
    /// (JUN-167), so a locked feature asks at once, as before trials.
    private func started(
        _ cards: [FeedCard],
        locked: [TierFeature] = [.similarShots, .duplicates, .screenshotBatches, .videoTrimmer, .videoCompression],
        entitlements: TestEntitlements = TestEntitlements(isUnlocked: false),
        store: InMemoryProgressStore = InMemoryProgressStore(),
        balance: Int = 5,
        freeBinBytes: Int64 = 1_000_000_000,
        trials: TrialLimits = .none,
        trialStore: InMemoryTrialUsesStore = InMemoryTrialUsesStore(),
        calendar: Calendar = Self.newYork,
        editor: FakeVideoEditor? = nil,
        library: FakeLibrary = FakeLibrary(),
        events: any ProductEventLogging = NoProductEvents()
    ) async -> FeedViewModel {
        let features = FeatureAvailabilityTunables.fixed(Dictionary(uniqueKeysWithValues: locked.map { ($0, Self.lockedForFree) }))
        let vm = FeedViewModel(
            library: library,
            builder: LockedDeckBuilder(cards),
            store: store,
            entitlements: entitlements,
            defaults: freshDefaults(),
            allowanceStore: SwipeAllowanceStore(initial: SwipeAllowance(balance: balance, tunables: tunables, now: clock.now)),
            freeTier: .fixed(FreeTierLimits(allowance: tunables, freeBinBytes: freeBinBytes)),
            features: features,
            editor: editor,
            events: events,
            trialTunables: .fixed(trials),
            trialStore: trialStore,
            calendar: calendar,
            now: { [clock] in clock.now }
        )
        await vm.start()
        await vm.waitForPage()
        return vm
    }

    private func allIDs(_ cards: [FeedCard]) -> Set<LibraryItem.ID> {
        Set(cards.flatMap { $0.items.map(\.id) })
    }

    // MARK: Swipes

    @Test(arguments: [TierFeature.similarShots, .duplicates, .screenshotBatches], [SwipeDirection.left, .right, .up])
    func swipingALockedBundleOpensThePaywallAndRecordsNothing(_ feature: TierFeature, _ direction: SwipeDirection) async throws {
        let card = try #require([similar, duplicates, batch].first { $0.feature == feature })
        let store = InMemoryProgressStore()
        let vm = await started([card, photo], store: store)
        let swipesBefore = vm.swipesLeft
        #expect(vm.currentCard?.id == card.id, "Dealt whole, not as its photos")

        #expect(!vm.canDecide(direction, cardID: card.id), "The deck springs it back")
        vm.refuse(direction, cardID: card.id)
        #expect(vm.lockedPrompt == LockedPrompt(feature: feature, cardID: card.id))
        #expect(!vm.isWallPresented, "The paywall, not the swipe wall")

        vm.decide(direction, cardID: card.id)
        #expect(vm.decisions.isEmpty)
        #expect(vm.swipesLeft == swipesBefore, "No swipe charged")
        #expect(vm.index == 0)
        #expect(!vm.canUndo)
        #expect(store.decisions(for: allIDs([card, photo])).isEmpty, "Nothing written")
    }

    @Test func aFinishedReviewOfALockedBundleIsKeptAsADraft() async throws {
        let store = InMemoryProgressStore()
        let vm = await started([similar, photo], store: store)
        let swipesBefore = vm.swipesLeft
        let outcome: [LibraryItem.ID: Decision] = ["S1": .keep, "S2": .delete, "S3": .delete]

        #expect(!vm.canDecideIndividually(outcome, cardID: "S"))
        vm.decideIndividually(outcome, cardID: "S")

        #expect(vm.decisions.isEmpty)
        #expect(vm.draft(for: "S") == outcome, "The review isn't lost")
        #expect(vm.swipesLeft == swipesBefore)
        #expect(vm.index == 0)
        #expect(!vm.canUndo)
        #expect(store.decisions(for: allIDs([similar])).isEmpty)
    }

    @Test func anUnlockedBundleSwipesAsBefore() async throws {
        let vm = await started([similar, photo], locked: [])
        #expect(vm.canDecide(.left, cardID: "S"))
        vm.decide(.left, cardID: "S")
        #expect(!vm.decisions.isEmpty)
        #expect(vm.currentCard?.id == photo.id)
    }

    // MARK: Closing the paywall (D1)

    @Test func closingThePaywallWithoutBuyingDealsTheCardAsItsPhotos() async throws {
        let store = InMemoryProgressStore()
        let vm = await started([similar, photo], store: store)
        let swipesBefore = vm.swipesLeft
        vm.saveDraft(["S2": .delete], for: "S")
        vm.refuse(.left, cardID: "S")

        vm.lockedPromptDismissed()

        #expect(vm.lockedPrompt == nil)
        #expect(vm.cards.map(\.id) == ["S1", "S2", "S3"].map(single) + [photo.id], "Same photos, same order, one card each")
        #expect(vm.currentCard?.id == single("S1"))
        #expect(vm.draft(for: "S").isEmpty, "Its partial review goes with it")
        #expect(vm.decisions.isEmpty)
        #expect(vm.swipesLeft == swipesBefore)
        #expect(!vm.canUndo)
        #expect(store.decisions(for: allIDs([similar, photo])).isEmpty)

        let saved = try #require(store.loadSession(), "The new deck is saved")
        #expect(saved.session.cards.map(\.id) == ["S1", "S2", "S3"].map(single) + [photo.id])
        #expect(saved.index == 0)
        #expect(saved.drafts["S"] == nil)

        vm.decide(.left, cardID: "S")
        #expect(vm.decisions.isEmpty, "The old bundle's ID decides nothing")
        vm.decide(.left, cardID: single("S1"))
        #expect(vm.decisions == ["S1": .delete])
    }

    @Test func undoStillReachesTheCardBeforeAnUnbundledOne() async throws {
        let vm = await started([photo, similar])
        let swipesBefore = vm.swipesLeft
        vm.decide(.right, cardID: photo.id)
        vm.refuse(.left, cardID: "S")
        vm.lockedPromptDismissed()
        #expect(vm.currentCard?.id == single("S1"))

        vm.undo()
        #expect(vm.currentCard?.id == photo.id)
        #expect(vm.cards.map(\.id) == [photo.id] + ["S1", "S2", "S3"].map(single))
        #expect(vm.decisions.isEmpty)
        #expect(vm.swipesLeft == swipesBefore, "The swipe is refunded")
    }

    @Test func aLockedBundleOutOfSwipesStillGetsThePaywallNotTheWall() async throws {
        let vm = await started([similar, photo], balance: 0)
        #expect(!vm.canDecide(.left, cardID: "S"))
        vm.refuse(.left, cardID: "S")
        #expect(vm.lockedPrompt == LockedPrompt(feature: .similarShots, cardID: "S"))
        #expect(!vm.isWallPresented)
        #expect(vm.swipesLeft == 0)
    }

    @Test func aLockedBundleWithAFullPileStillGetsThePaywallNotTheNotice() async throws {
        let vm = await started([similar, photo], freeBinBytes: 1)
        vm.refuse(.left, cardID: "S")
        #expect(vm.lockedPrompt != nil)
        #expect(!vm.isPileFullNoticePresented)
    }

    @Test func buyingKeepsTheBundleAndItSwipes() async throws {
        let entitlements = TestEntitlements(isUnlocked: false)
        let vm = await started([similar, photo], entitlements: entitlements)
        vm.refuse(.right, cardID: "S")

        entitlements.isUnlocked = true
        vm.lockedPromptDismissed()

        #expect(vm.currentCard?.id == "S", "Still a bundle")
        #expect(vm.canDecide(.right, cardID: "S"))
        vm.decide(.right, cardID: "S")
        #expect(vm.currentCard?.id == photo.id)
    }

    @Test func aPromptThatIsntForACardChangesNoCards() async throws {
        let vm = await started([similar, photo], locked: [.similarShots, .feedFilters])
        vm.requestUnlock(.feedFilters)
        #expect(vm.lockedPrompt == LockedPrompt(feature: .feedFilters, cardID: nil))

        vm.lockedPromptDismissed()
        #expect(vm.cards.map(\.id) == ["S", photo.id])
    }

    @Test func anUnlockedFeatureNeverAsksToUnlock() async throws {
        let vm = await started([photo], locked: [])
        vm.requestUnlock(.feedFilters)
        #expect(vm.lockedPrompt == nil)
    }

    @Test func aRefusalForACardNotOnTopOpensNothing() async throws {
        let vm = await started([photo, similar])
        vm.refuse(.left, cardID: "S")
        #expect(vm.lockedPrompt == nil)
        vm.lockedPromptDismissed()
        #expect(vm.cards.map(\.id) == [photo.id, "S"])
    }

    // MARK: Video edits

    @Test func aLockedTrimOrCompressionRecordsNothing() async throws {
        let store = InMemoryProgressStore()
        let vm = await started([videoCard, photo], store: store)
        let swipesBefore = vm.swipesLeft

        vm.decideEdit(PendingEdit(range: TrimRange(start: 0, end: 25), originalDuration: 100), cardID: videoCard.id)
        vm.decideEdit(PendingEdit(originalDuration: 100, compression: .balanced, compressedBytes: 80_000_000), cardID: videoCard.id)

        #expect(vm.decisions.isEmpty)
        #expect(vm.pendingEdits.isEmpty)
        #expect(vm.swipesLeft == swipesBefore)
        #expect(vm.currentCard?.id == videoCard.id)
        #expect(!vm.canUndo)
        #expect(store.decisions(for: ["V"]).isEmpty)
    }

    @Test func theViewerAsksToUnlockOnlyForTheLockedPartOfAnEdit() {
        let trim = PendingEdit(range: TrimRange(start: 0, end: 25), originalDuration: 100)
        let compress = PendingEdit(originalDuration: 100, compression: .balanced, compressedBytes: 80_000_000)
        let trimLocked = VideoEditOptions(trimLocked: true)
        #expect(trimLocked.needsUnlock(trim))
        #expect(!trimLocked.needsUnlock(compress))
        #expect(!trimLocked.needsUnlock(level: .max))
        #expect(!trimLocked.needsUnlock(nil))

        let compressLocked = VideoEditOptions(compressLocked: true)
        #expect(compressLocked.needsUnlock(compress))
        #expect(compressLocked.needsUnlock(level: .light))
        #expect(!compressLocked.needsUnlock(level: nil), "Choosing no compression is always fine")
        #expect(!compressLocked.needsUnlock(trim))
        #expect(!VideoEditOptions().needsUnlock(trim))
    }

    @Test func onlyTheLockedPartOfAnEditIsHeldBack() async throws {
        let vm = await started([videoCard, photo], locked: [.videoTrimmer])
        #expect(vm.videoEditOptions.trimLocked && !vm.videoEditOptions.compressLocked)
        #expect(vm.videoEditOptions.canTrim, "Locked still shows the handles")

        vm.decideEdit(PendingEdit(originalDuration: 100, compression: .balanced, compressedBytes: 80_000_000), cardID: videoCard.id)
        #expect(vm.decisions == ["V": .keep], "Compression isn't locked, so it's queued")
    }

    // MARK: Free trials (JUN-167)

    private static let newYork: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    private func video(_ id: String) -> LibraryItem {
        LibraryItem(id: id, kind: .video(duration: 100), date: .now, location: nil, bytes: 400_000_000, image: .bundled("photo-sunset"))
    }

    private var livePhoto: LibraryItem {
        var item = item("L")
        item.isLivePhoto = true
        return item
    }

    private let trim = PendingEdit(range: TrimRange(start: 0, end: 25), originalDuration: 100)
    private let flatten = PendingEdit(originalDuration: 0, live: LiveEdit(stillBytes: 300_000))
    private let oneEach = TrialLimits(videoTrimmer: 1, videoCompression: 1, livePhotoFlatten: 1)

    @Test func oneTrialTrimSavesAndTheSecondAsksToUnlock() async throws {
        let first = FeedCard.video(video("V1"))
        let second = FeedCard.video(video("V2"))
        let vm = await started([first, second, photo], trials: oneEach)
        #expect(!vm.videoEditOptions.trimLocked, "A free try left: the viewer saves rather than asking")
        #expect(vm.videoEditOptions.trimUsesLeft == 1)
        #expect(vm.videoEditOptions.trialCaption(trim) == "1 free trim left today")

        vm.decideEdit(trim, cardID: first.id)
        #expect(vm.decisions == ["V1": .keep])
        #expect(vm.pendingEdit(for: "V1") == trim, "The tried trim is queued like an unlocked one")
        #expect(vm.lockedPrompt == nil)

        #expect(vm.videoEditOptions.trimLocked, "None left: the viewer asks to unlock")
        #expect(vm.videoEditOptions.trimUsesLeft == nil)
        #expect(!vm.canCommitEdit(trim, cardID: second.id))
        vm.decideEdit(trim, cardID: second.id)
        #expect(vm.decisions["V2"] == nil, "The second is refused")
        #expect(vm.currentCard?.id == second.id)
        #expect(vm.lockedPrompt == LockedPrompt(feature: .videoTrimmer, cardID: nil), "and opens the paywall, not silently dropped")
    }

    /// Analytics (JUN-151): a tried edit says it was tried, which feature it used, and how many tries are left.
    @Test func aTriedEditIsCountedAsATrial() async throws {
        let events = TrialRecordingEvents()
        let first = FeedCard.video(video("V1"))
        let vm = await started([first, photo], trials: oneEach, events: events)
        vm.decideEdit(trim, cardID: first.id)
        #expect(events.events.contains(.editCommitted(.trim, savedBytes: trim.savedBytes(from: 400_000_000), viaTrial: true)))
        #expect(events.events.contains(.featureUsed(.videoTrimmer, access: .trial)))
        #expect(events.events.contains(.trialUseSpent(.videoTrimmer, usesLeft: 0)))
    }

    @Test func undoGivesTheTryBack() async throws {
        let store = InMemoryTrialUsesStore()
        let first = FeedCard.video(video("V1"))
        let vm = await started([first, photo], trials: oneEach, trialStore: store)
        vm.decideEdit(trim, cardID: first.id)
        #expect(vm.trials.remaining(.videoTrimmer) == 0)
        #expect(store.load()?.used(.videoTrimmer) == 1, "Saved as it's spent")

        vm.undo()
        #expect(vm.trials.remaining(.videoTrimmer) == 1)
        #expect(store.load()?.used(.videoTrimmer) == 0)
        vm.decideEdit(trim, cardID: first.id)
        #expect(vm.pendingEdit(for: "V1") == trim, "It can be spent again")
    }

    @Test func undoTheNextDayGivesNothingBack() async throws {
        let first = FeedCard.video(video("V1"))
        let second = FeedCard.video(video("V2"))
        let vm = await started([first, second, photo], trials: oneEach)
        vm.decideEdit(trim, cardID: first.id)
        clock.advance(hours: 24)
        vm.decideEdit(trim, cardID: second.id)
        #expect(vm.pendingEdit(for: "V2") == trim, "A new day, a new try")
        vm.undo()
        #expect(vm.trials.remaining(.videoTrimmer) == 1, "Undoing today's gives today's back")
        vm.undo()
        #expect(vm.trials.remaining(.videoTrimmer) == 1, "Undoing yesterday's adds nothing")
    }

    @Test func trimAndCompressionInOneEditSpendOneOfEach() async throws {
        let first = FeedCard.video(video("V1"))
        let vm = await started([first, photo], trials: oneEach)
        let both = PendingEdit(range: TrimRange(start: 0, end: 25), originalDuration: 100, compression: .balanced,
                               compressedBytes: 80_000_000)
        #expect(vm.videoEditOptions.trialCaption(both) == "1 free trim and 1 free compression left today")
        vm.decideEdit(both, cardID: first.id)
        #expect(vm.pendingEdit(for: "V1") == both)
        #expect(vm.trials.remaining(.videoTrimmer) == 0)
        #expect(vm.trials.remaining(.videoCompression) == 0)
        #expect(vm.trials.remaining(.livePhotoFlatten) == 1)
    }

    @Test func paidUsersAreNeverCounted() async throws {
        let first = FeedCard.video(video("V1"))
        let second = FeedCard.video(video("V2"))
        let vm = await started([first, second, photo], entitlements: TestEntitlements(isUnlocked: true), trials: oneEach)
        #expect(vm.videoEditOptions.trimUsesLeft == nil, "No caption once unlocked")
        vm.decideEdit(trim, cardID: first.id)
        vm.decideEdit(trim, cardID: second.id)
        #expect(vm.decisions == ["V1": .keep, "V2": .keep])
        #expect(vm.trials.remaining(.videoTrimmer) == 1)
    }

    @Test func noTriesADayIsTheLockAsBefore() async throws {
        let first = FeedCard.video(video("V1"))
        let vm = await started([first, photo], trials: TrialLimits(videoTrimmer: 0, videoCompression: 1, livePhotoFlatten: 1))
        #expect(vm.videoEditOptions.trimLocked)
        #expect(vm.videoEditOptions.trimUsesLeft == nil)
        let swipesBefore = vm.swipesLeft
        vm.decideEdit(trim, cardID: first.id)
        #expect(vm.decisions.isEmpty)
        #expect(vm.swipesLeft == swipesBefore)
        #expect(!vm.canUndo)
    }

    @Test func aTriedFlattenFromTheViewerSpendsOne() async throws {
        let card = FeedCard.photo(livePhoto)
        let vm = await started([card, photo], locked: [.livePhotoFlatten], trials: oneEach)
        #expect(!vm.photoEditOptions.flattenLocked)
        #expect(vm.photoEditOptions.trialCaption == "1 free flatten left today")
        vm.decideEdit(flatten, cardID: card.id)
        #expect(vm.pendingEdit(for: "L") == flatten)
        #expect(vm.photoEditOptions.flattenLocked)
    }

    @Test func aReviewOffersOnlyTheFlattensLeftAndHoldsBackTheRest() async throws {
        var s1 = item("S1")
        s1.isLivePhoto = true
        var s2 = item("S2")
        s2.isLivePhoto = true
        let set = FeedCard.similar(SimilarGroup(id: "S", items: [s1, s2, item("S3")], bestID: "S1", reason: "Sharpest of the set"))
        let vm = await started([set, photo], locked: [.livePhotoFlatten], trials: oneEach)
        #expect(!vm.photoEditOptions(drafted: 0).flattenLocked)
        #expect(vm.photoEditOptions(drafted: 1).flattenLocked, "One drafted uses the one try left")

        // Two flattens drafted (the viewer stops this unless the limit drops mid-review): one goes through.
        vm.decideIndividually(["S1": .keep, "S2": .keep, "S3": .delete], edits: ["S1": flatten, "S2": flatten], cardID: set.id)
        #expect(vm.pendingEdit(for: "S1") == flatten, "Item order: the first takes the try")
        #expect(vm.pendingEdit(for: "S2") == nil)
        #expect(vm.decisions["S2"] == .keep, "The photo is still kept")
        #expect(vm.lockedPrompt == LockedPrompt(feature: .livePhotoFlatten, cardID: nil), "and the paywall says why")
        vm.undo()
        #expect(vm.trials.remaining(.livePhotoFlatten) == 1)
    }

    @Test func anAdmittedEditSurvivesRunningOutAndADayChangeThroughClearingTheBin() async throws {
        let editor = FakeVideoEditor()
        let first = FeedCard.video(video("V1"))
        let vm = await started([first, photo], trials: oneEach, editor: editor)
        vm.decideEdit(trim, cardID: first.id)
        #expect(vm.trials.remaining(.videoTrimmer) == 0, "Tries run out")
        clock.advance(hours: 30)

        await vm.deleteNow([])

        #expect(editor.calls.map(\.id) == ["V1"], "The tried trim is still made")
        #expect(editor.calls.first?.edit == trim)
        #expect(vm.pendingEdits.isEmpty)
    }

    @Test func undoAfterTheBinMadeTheCopyKeepsTheTrySpent() async throws {
        let library = FakeLibrary()
        library.onDelete = { _ in throw DeletionError.cancelled }
        let first = FeedCard.video(video("V1"))
        let vm = await started([first, photo], trials: oneEach, editor: FakeVideoEditor(), library: library)
        vm.decideEdit(trim, cardID: first.id)
        // The copy is made, then the system's delete prompt is cancelled, so the swipe can still be undone.
        await vm.deleteNow([])
        #expect(vm.canUndo)
        vm.undo()
        #expect(vm.trials.remaining(.videoTrimmer) == 0, "The trimmed copy exists, so the try stays used")
    }

    @Test func aTriedCompressionAloneSpendsOnlyCompression() async throws {
        let first = FeedCard.video(video("V1"))
        let second = FeedCard.video(video("V2"))
        let vm = await started([first, second, photo], trials: oneEach)
        let compress = PendingEdit(originalDuration: 100, compression: .balanced, compressedBytes: 80_000_000)
        #expect(vm.canCommitEdit(compress, cardID: first.id))
        vm.decideEdit(compress, cardID: first.id)
        #expect(vm.pendingEdit(for: "V1") == compress)
        #expect(vm.trials.remaining(.videoCompression) == 0)
        #expect(vm.trials.remaining(.videoTrimmer) == 1)

        #expect(!vm.canCommitEdit(compress, cardID: second.id))
        vm.refuseEdit(compress, cardID: second.id)
        #expect(vm.lockedPrompt == LockedPrompt(feature: .videoCompression, cardID: nil))
    }

    @Test func anEditUsingAFeatureThatsOffIsRefusedWithoutAPaywall() async throws {
        let first = FeedCard.video(video("V1"))
        let features = FeatureAvailabilityTunables.fixed([.videoTrimmer: PlanAccess(free: .off, paid: .unlocked)])
        let vm = FeedViewModel(library: FakeLibrary(), builder: LockedDeckBuilder([first, photo]), entitlements: TestEntitlements(isUnlocked: false),
                               defaults: freshDefaults(), features: features, trialTunables: .fixed(oneEach))
        await vm.start()
        await vm.waitForPage()
        #expect(!vm.videoEditOptions.canTrim)
        #expect(!vm.canCommitEdit(trim, cardID: first.id))
        vm.decideEdit(trim, cardID: first.id)
        #expect(vm.decisions.isEmpty)
        #expect(vm.lockedPrompt == nil, "Off is hidden, never sold")
        #expect(vm.trials.remaining(.videoTrimmer) == 1)
    }

    @Test func spentTriesAreRememberedByTheNextLaunch() async throws {
        let store = InMemoryTrialUsesStore()
        let first = FeedCard.video(video("V1"))
        let vm = await started([first, photo], trials: oneEach, trialStore: store)
        vm.decideEdit(trim, cardID: first.id)
        let relaunched = await started([FeedCard.video(video("V2")), photo], trials: oneEach, trialStore: store)
        #expect(relaunched.videoEditOptions.trimLocked)
        #expect(relaunched.trials.remaining(.videoTrimmer) == 0)
    }

    @Test func aSwipeCarryingAReviewsFlattenSpendsATryAndUndoGivesItBack() async throws {
        var s1 = item("S1")
        s1.isLivePhoto = true
        let set = FeedCard.similar(SimilarGroup(id: "S", items: [s1, item("S2")], bestID: "S1", reason: "Sharpest of the set"))
        let vm = await started([set, photo], locked: [.livePhotoFlatten], trials: oneEach)
        vm.saveDraft(["S1": .keep], edits: ["S1": flatten], for: set.id)
        vm.decideCurrent(.right)
        #expect(vm.pendingEdit(for: "S1") == flatten)
        #expect(vm.trials.remaining(.livePhotoFlatten) == 0)
        #expect(vm.lockedPrompt == nil)
        vm.undo()
        #expect(vm.trials.remaining(.livePhotoFlatten) == 1)
    }
}

/// Records product events. Unchecked: only touched from the main-actor test that owns it.
private final class TrialRecordingEvents: ProductEventLogging, @unchecked Sendable {
    private(set) var events: [ProductEvent] = []
    func log(_ event: ProductEvent) { events.append(event) }
}
