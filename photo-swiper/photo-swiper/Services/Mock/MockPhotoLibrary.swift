import Foundation

#if DEBUG
/// Pretends to be a ~17,800 item library that is a fifth of the way reviewed.
struct MockPhotoLibrary: PhotoLibraryProviding {
    var totalItems = 17_820
    var reviewedItems = 3_740
    /// Simulated latency of the system delete prompt.
    var deleteDelay: Duration = .milliseconds(350)
    /// True to act like a fresh install that hasn't been asked for access yet.
    var needsPrompt = false
    /// What the system prompt grants.
    var grantedAccess = LibraryAccess.full

    func needsAccessPrompt() -> Bool {
        needsPrompt
    }

    func currentAccess() -> LibraryAccess {
        grantedAccess
    }

    func requestAccess() async -> LibraryAccess {
        grantedAccess
    }

    func presentLimitedPicker() async {}

    /// A few mock catalog photos, so onboarding's Favorites can be seen on the mock library.
    var favorites: [ImageReference] = ["photo-cafe", "photo-dusk", "photo-night", "photo-room"].map { .bundled($0) }
    /// Mock "recent photos" that make up the rest when there are too few Favorites, as on a real library.
    var recentPhotos: [ImageReference] = ["video-party", "video-waves", "similar-a-1", "similar-b-1", "photo-pocket"]
        .map { .bundled($0) }

    func onboardingPhotos(upTo count: Int) async -> [ImageReference] {
        var generator = SystemRandomNumberGenerator()
        return OnboardingPhotos.pick(favorites: favorites, others: recentPhotos, count: count, using: &generator)
    }

    /// How many Favorites onboarding says the mock library has. The mock deck deals some once they're let in.
    var favoritesCount = 214

    func favoriteCount() async -> Int { favoritesCount }

    func stats() async -> LibraryStats {
        LibraryStats(totalItems: totalItems, reviewedItems: reviewedItems, freedBytes: 0)
    }

    func delete(_ items: [LibraryItem]) async throws -> DeletionOutcome {
        try await Task.sleep(for: deleteDelay)
        return DeletionOutcome(deleted: items.map(\.id))
    }

    func vanishedItems() -> AsyncStream<Set<LibraryItem.ID>> {
        AsyncStream { $0.finish() }
    }

    func missing(from ids: Set<LibraryItem.ID>) async -> Set<LibraryItem.ID> {
        []
    }
}
#endif
