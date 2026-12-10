import Foundation
import Testing
@testable import photo_swiper

/// After photo access, onboarding shows six different photos of the user's instead of stock (JUN-158):
/// Favorites first, then recent photos to make up the rest, never mixed with stock, never a repeat, and only
/// while the setting is on.
@MainActor
struct OnboardingFavoritesTests {
    private let favorites: [ImageReference] = (1...8).map { .photoKit(localIdentifier: "fav-\($0)") }
    private let recent: [ImageReference] = (1...8).map { .photoKit(localIdentifier: "recent-\($0)") }
    private let stock = OnboardingPhotos.photos(style: .stock)

    // MARK: Choosing

    @Test func sixDifferentPhotosFillTheSixPlacesWithoutStock() {
        let photos = OnboardingPhotos.photos(style: .stock, favorites: favorites, usesFavorites: true)
        #expect(photos.count == 6)
        #expect(Set(photos).count == 6, "No photo shows twice")
        #expect(photos.allSatisfy { favorites.contains($0) }, "Never mixed with stock")
    }

    @Test func aRepeatedPhotoIsUsedOnce() {
        let five = Array(favorites.prefix(5))
        let photos = OnboardingPhotos.photos(style: .stock, favorites: five + [five[0]], usesFavorites: true)
        #expect(photos == stock, "Five different ones aren't enough, even listed six times")
    }

    @Test func fewerThanSixKeepsStock() {
        #expect(OnboardingPhotos.photos(style: .stock, favorites: Array(favorites.prefix(5)), usesFavorites: true) == stock)
        #expect(OnboardingPhotos.photos(style: .stock, favorites: [], usesFavorites: true) == stock)
    }

    @Test func turningFavoritesOffKeepsTheChosenSet() {
        #expect(OnboardingPhotos.photos(style: .stock, favorites: favorites, usesFavorites: false) == stock)
        #expect(OnboardingPhotos.photos(style: .illustrated, favorites: favorites, usesFavorites: false)
            == OnboardingPhotos.photos(style: .illustrated))
    }

    // MARK: Picking

    @Test func enoughFavoritesNeedNoRecentPhotos() {
        var rng = SeededGenerator(seed: 3)
        let picked = OnboardingPhotos.pick(favorites: favorites, others: recent, count: 6, using: &rng)
        #expect(picked.count == 6)
        #expect(Set(picked).count == 6)
        #expect(picked.allSatisfy { favorites.contains($0) })
    }

    @Test func recentPhotosMakeUpTheRestAfterTheFavorites() {
        var rng = SeededGenerator(seed: 5)
        let two = Array(favorites.prefix(2))
        let picked = OnboardingPhotos.pick(favorites: two, others: recent, count: 6, using: &rng)
        #expect(picked.count == 6)
        #expect(Set(picked).count == 6)
        #expect(Set(picked.prefix(2)) == Set(two), "Favorites first")
        #expect(picked.dropFirst(2).allSatisfy { recent.contains($0) })
    }

    @Test func aPhotoInBothListsIsntPickedTwice() {
        let shared = favorites[0]
        for seed in 1...20 {
            var rng = SeededGenerator(seed: UInt64(seed))
            let picked = OnboardingPhotos.pick(favorites: [shared, shared], others: [shared] + Array(recent.prefix(5)),
                                               count: 6, using: &rng)
            #expect(Set(picked).count == picked.count)
            #expect(picked.count == 6)
        }
    }

    @Test func tooFewPhotosInAllReturnsWhatThereIs() {
        var rng = SeededGenerator(seed: 9)
        let picked = OnboardingPhotos.pick(favorites: Array(favorites.prefix(2)), others: Array(recent.prefix(2)),
                                           count: 6, using: &rng)
        #expect(picked.count == 4)
    }

    // MARK: Sampling

    @Test func samplingPicksDifferentFavorites() {
        var rng = SeededGenerator(seed: 7)
        let picked = OnboardingPhotos.sample(favorites, count: 3, using: &rng)
        #expect(picked.count == 3)
        #expect(Set(picked).count == 3)
        #expect(picked.allSatisfy { favorites.contains($0) })
    }

    @Test func samplingIsRandomAcrossSeeds() {
        var seen = Set<[ImageReference]>()
        for seed in 1...20 {
            var rng = SeededGenerator(seed: UInt64(seed))
            seen.insert(OnboardingPhotos.sample(favorites, count: 3, using: &rng))
        }
        #expect(seen.count > 1)
    }

    @Test func samplingFewerThanAskedReturnsThemAll() {
        var rng = SeededGenerator(seed: 1)
        #expect(OnboardingPhotos.sample(Array(favorites.prefix(2)), count: 3, using: &rng).count == 2)
    }

    // MARK: Loading

    private func onboardingModel(favorites: [ImageReference], recent: [ImageReference] = [],
                                 settings: OnboardingPhotoSettings = .fixed()) async -> FeedViewModel {
        let library = FakeLibrary()
        library.needsPrompt = true
        library.favorites = favorites
        library.recentPhotos = recent
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults(), onboardingPhotos: settings)
        await vm.start()
        return vm
    }

    @Test func favoritesReplaceStockOnceAccessIsGranted() async {
        let vm = await onboardingModel(favorites: favorites)
        #expect(vm.onboardingPhotos == stock, "Stock before access")
        await vm.start()
        #expect(vm.onboardingPhotos.allSatisfy { favorites.contains($0) })
        #expect(vm.onboardingPhotos.count == 6)
        #expect(Set(vm.onboardingPhotos).count == 6)
    }

    @Test func twoFavoritesAreToppedUpWithRecentPhotos() async {
        let two = Array(favorites.prefix(2))
        let vm = await onboardingModel(favorites: two, recent: recent)
        await vm.start()
        #expect(Set(vm.onboardingPhotos).count == 6)
        #expect(two.allSatisfy { vm.onboardingPhotos.contains($0) })
        #expect(!vm.onboardingPhotos.contains { stock.contains($0) })
    }

    @Test func aLibraryWithFewerThanSixPhotosKeepsStockAfterAccess() async {
        let vm = await onboardingModel(favorites: Array(favorites.prefix(2)), recent: Array(recent.prefix(3)))
        await vm.start()
        #expect(vm.onboardingPhotos == stock)
    }

    /// While the Favorites load, Allow is still "requesting", so a second tap can't ask again or deal a
    /// second first deck.
    @Test func aSecondTapWhileFavoritesLoadDoesNothing() async {
        let library = FakeLibrary()
        library.needsPrompt = true
        library.favorites = favorites
        let gate = AsyncStream.makeStream(of: Void.self)
        var loading = false
        library.whileLoadingPhotos = {
            loading = true
            for await _ in gate.stream { break }
        }
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        let first = Task { await vm.start() }
        while !loading { await Task.yield() }
        #expect(vm.isRequestingAccess)
        await vm.start()
        gate.continuation.yield()
        await first.value
        #expect(library.requestCount == 1)
        #expect(vm.session?.number == 1)
    }

    /// While Favorites are counted, Allow is still "requesting" too, so a second tap can't start again.
    @Test func aSecondTapWhileFavoritesAreCountedDoesNothing() async {
        let library = FakeLibrary()
        library.needsPrompt = true
        library.favoritesCount = 3
        let gate = AsyncStream.makeStream(of: Void.self)
        var counting = false
        library.whileCounting = {
            counting = true
            for await _ in gate.stream { break }
        }
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        let first = Task { await vm.start() }
        while !counting { await Task.yield() }
        #expect(vm.isRequestingAccess)
        await vm.start()
        gate.continuation.yield()
        await first.value
        #expect(library.requestCount == 1)
        #expect(vm.session?.number == 1)
        #expect(vm.onboardingFavoriteCount == 3)
    }

    @Test func favoritesOffInDeveloperModeKeepsStockAfterAccess() async {
        let defaults = freshDefaults()
        let settings = OnboardingPhotoSettings(defaults: defaults, devMode: DevMode(environment: .debug, defaults: defaults))
        settings.setUsesFavorites(false)
        let vm = await onboardingModel(favorites: favorites, settings: settings)
        await vm.start()
        #expect(vm.onboardingPhotos == stock)
    }

    // MARK: The Favorites step (JUN-188)

    @Test func theCountLineSaysHowManyFavorites() {
        #expect(OnboardingCopy.favoritesCount(1) == "You have 1 Favorite")
        #expect(OnboardingCopy.favoritesCount(214) == "You have 214 Favorites")
        #expect(OnboardingCopy.favoritesCount(1_250) == "You have \(Format.count(1_250)) Favorites")
    }

    @Test func theCountIsReadAsAccessIsGranted() async {
        let library = FakeLibrary()
        library.needsPrompt = true
        library.favoritesCount = 214
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: TestEntitlements(),
                               defaults: freshDefaults())
        await vm.start()
        #expect(vm.onboardingFavoriteCount == 0, "Nothing is read before access")
        await vm.start()
        #expect(vm.onboardingFavoriteCount == 214)
        #expect(vm.offersFavoritesStep)
    }

    @Test func theToggleWritesSettingsSkipFavorites() async {
        let store = InMemoryProgressStore()
        let vm = FeedViewModel(library: FakeLibrary(), builder: MockFeedBuilder(), store: store,
                               entitlements: TestEntitlements(), defaults: freshDefaults())
        #expect(vm.skipFavorites && store.skipFavorites, "On to start")
        vm.setSkipFavorites(false)
        #expect(!vm.skipFavorites)
        #expect(!store.skipFavorites)
        vm.setSkipFavorites(true)
        #expect(store.skipFavorites)
    }
}

/// A deterministic generator, so sampling tests don't depend on chance.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
