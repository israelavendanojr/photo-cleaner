import Foundation
import Testing
@testable import photo_swiper

/// After photo access, onboarding shows three of the user's Favorites instead of stock (JUN-158): never
/// mixed with stock, never with fewer than three, and only while the setting is on.
@MainActor
struct OnboardingFavoritesTests {
    private let favorites: [ImageReference] = (1...5).map { .photoKit(localIdentifier: "fav-\($0)") }
    private let stock = OnboardingPhotos.photos(style: .stock)

    // MARK: Choosing

    @Test func threeFavoritesFillTheSixPlacesWithoutStock() {
        let three = Array(favorites.prefix(3))
        let photos = OnboardingPhotos.photos(style: .stock, favorites: three, usesFavorites: true)
        #expect(photos.count == 6)
        #expect(Set(photos) == Set(three))
        #expect(photos.allSatisfy { three.contains($0) }, "Never mixed with stock")
    }

    /// The access grid is three wide: no photo sits beside or above itself.
    @Test func noFavoriteSitsNextToItselfInTheGrid() {
        let photos = OnboardingPhotos.photos(style: .stock, favorites: Array(favorites.prefix(3)), usesFavorites: true)
        for i in 0..<6 {
            if i % 3 < 2 { #expect(photos[i] != photos[i + 1]) }
            if i < 3 { #expect(photos[i] != photos[i + 3]) }
        }
    }

    @Test func fewerThanThreeFavoritesKeepsStock() {
        #expect(OnboardingPhotos.photos(style: .stock, favorites: Array(favorites.prefix(2)), usesFavorites: true) == stock)
        #expect(OnboardingPhotos.photos(style: .stock, favorites: [], usesFavorites: true) == stock)
    }

    @Test func turningFavoritesOffKeepsTheChosenSet() {
        #expect(OnboardingPhotos.photos(style: .stock, favorites: favorites, usesFavorites: false) == stock)
        #expect(OnboardingPhotos.photos(style: .illustrated, favorites: favorites, usesFavorites: false)
            == OnboardingPhotos.photos(style: .illustrated))
    }

    // MARK: Sampling

    @Test func samplingPicksThreeDifferentFavorites() {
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

    private func onboardingModel(favorites: [ImageReference], settings: OnboardingPhotoSettings = .fixed()) async -> FeedViewModel {
        let library = FakeLibrary()
        library.needsPrompt = true
        library.favorites = favorites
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
    }

    @Test func aLibraryWithTwoFavoritesKeepsStockAfterAccess() async {
        let vm = await onboardingModel(favorites: Array(favorites.prefix(2)))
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
        library.whileLoadingFavorites = {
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

    @Test func favoritesOffInDeveloperModeKeepsStockAfterAccess() async {
        let defaults = freshDefaults()
        let settings = OnboardingPhotoSettings(defaults: defaults, devMode: DevMode(environment: .debug, defaults: defaults))
        settings.setUsesFavorites(false)
        let vm = await onboardingModel(favorites: favorites, settings: settings)
        await vm.start()
        #expect(vm.onboardingPhotos == stock)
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
