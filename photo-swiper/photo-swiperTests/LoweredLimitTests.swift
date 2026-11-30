import Foundation
import Testing
@testable import photo_swiper

/// JUN-126 / JUN-128: when a build ships a lower default, nothing the user already has is taken away.
/// Extra swipes are kept until used, then refills follow the new cap. A bin already over the new limit
/// stays as it is: it takes no more deletes while it's over, and the new limit applies once it's cleared.
@MainActor
struct LoweredLimitTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Swipes

    @Test func extraSwipesAreKeptUntilUsedThenRefillsFollowTheNewCap() {
        // Saved full under the old default of 30; this build ships 20.
        let saved = SwipeAllowance(tunables: SwipeAllowance.Tunables(cap: 30), now: start)
        let lowered = FreeTierLimits(allowance: SwipeAllowance.Tunables(cap: 20, refillAmount: 10, refillInterval: 3600))
        var clock = start
        let gate = SwipeGate(entitlements: TestEntitlements(isUnlocked: false), allowanceStore: SwipeAllowanceStore(initial: saved),
                             freeTier: .fixed(lowered), now: { clock })

        _ = gate.creditRefills()
        #expect(gate.swipesLeft == 30, "Nothing is taken away")
        #expect(gate.nextRefillAt == nil)

        for _ in 0..<11 { #expect(gate.spend()) }
        #expect(gate.swipesLeft == 19)
        #expect(gate.nextRefillAt == start.addingTimeInterval(3600))

        clock = start.addingTimeInterval(5 * 3600)
        _ = gate.creditRefills()
        #expect(gate.swipesLeft == 20, "Refills stop at the new cap")
    }

    // MARK: The bin

    private let newLimit: Int64 = 500_000_000

    /// The mock deck on its first card, with 800 MB already in the bin: under the old 1 GB limit,
    /// over the new 500 MB one.
    private func vmWithFullerBin() -> FeedViewModel {
        let store = InMemoryProgressStore()
        let items = [item("bin-0", bytes: 400_000_000), item("bin-1", bytes: 400_000_000)]
        store.save(Dictionary(uniqueKeysWithValues: items.map { item -> (LibraryItem.ID, StoredDecision?) in
            (item.id, StoredDecision(decision: .delete, decidedAt: .now, sessionNumber: 0, item: item))
        }))
        let builder = MockFeedBuilder()
        return FeedViewModel(
            library: FakeLibrary(), builder: builder, store: store, entitlements: TestEntitlements(isUnlocked: false),
            session: builder.makeSessionNow(number: 1),
            stats: LibraryStats(totalItems: 500, reviewedItems: 0, freedBytes: 0),
            allowanceStore: SwipeAllowanceStore(initial: SwipeAllowance(balance: 500, tunables: SwipeAllowance.Tunables(cap: 1_000), now: .now)),
            freeTier: .fixed(FreeTierLimits(allowance: SwipeAllowance.Tunables(cap: 1_000), freeBinBytes: newLimit))
        )
    }

    private func item(_ id: String, bytes: Int64) -> LibraryItem {
        LibraryItem(id: id, kind: .photo, date: .now, location: nil, bytes: bytes, image: .bundled("photo-sunset"))
    }

    @Test func aBinOverTheNewLimitStaysAsItIs() {
        let vm = vmWithFullerBin()
        #expect(vm.pileLimitBytes == newLimit)
        #expect(Set(vm.pendingItems.map(\.id)) == ["bin-0", "bin-1"], "Nothing is dropped from the bin")
    }

    @Test func aBinOverTheNewLimitTakesNoMoreDeletesButKeepsStillGoThrough() {
        let vm = vmWithFullerBin()
        #expect(!vm.canDecideCurrent(.left))
        #expect(vm.canDecideCurrent(.right))
        vm.decideCurrent(.right)
        #expect(vm.pendingItems.count == 2)
    }

    @Test func theNewLimitAppliesOnceTheBinIsCleared() async {
        let vm = vmWithFullerBin()
        await vm.deleteNow(vm.pendingItems)
        #expect(vm.pendingItems.isEmpty)
        #expect(vm.canDecideCurrent(.left))
        #expect(vm.pileLimitBytes == newLimit)
    }
}
