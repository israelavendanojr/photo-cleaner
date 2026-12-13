import Foundation
import SwiftData
import Testing
@testable import photo_swiper

/// The contract both stores must meet. Each test runs against both.
@MainActor
struct ProgressStoreTests {
    enum Kind: CaseIterable, CustomTestStringConvertible {
        case inMemory, swiftData
        var testDescription: String { self == .inMemory ? "in-memory" : "SwiftData" }
    }

    private func makeStore(_ kind: Kind) throws -> any ProgressStoring {
        switch kind {
        case .inMemory: InMemoryProgressStore()
        case .swiftData: try SwiftDataProgressStore.inMemory()
        }
    }

    private let session = MockFeedBuilder().makeSessionNow(number: 3)
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func record(_ item: LibraryItem, _ decision: Decision, at date: Date? = nil) -> StoredDecision {
        StoredDecision(decision: decision, decidedAt: date ?? now, sessionNumber: session.number, item: item)
    }

    @Test(arguments: Kind.allCases)
    func savesReplacesAndRemoves(_ kind: Kind) throws {
        let store = try makeStore(kind)
        let item = session.items[0]

        store.save([item.id: record(item, .later)])
        store.save([item.id: record(item, .keep)])
        #expect(store.decisions(for: [item.id])[item.id]?.decision == .keep)
        #expect(store.decisions(for: [item.id])[item.id]?.item == item)

        store.save([item.id: nil])
        #expect(store.decisions(for: [item.id]).isEmpty)
    }

    @Test(arguments: Kind.allCases)
    func pileIsUnsettledDeletesOnly(_ kind: Kind) throws {
        let store = try makeStore(kind)
        let items = Array(session.items.prefix(4))
        store.save([
            items[0].id: record(items[0], .delete, at: now),
            items[1].id: record(items[1], .delete, at: now.addingTimeInterval(1)),
            items[2].id: record(items[2], .keep),
            items[3].id: record(items[3], .delete),
        ])
        store.settle([items[3].id], as: .undeletable)

        #expect(store.pile().map(\.id) == [items[0].id, items[1].id])
    }

    @Test(arguments: Kind.allCases)
    func totalsCountReviewedAndOnlyFreeConfirmedDeletes(_ kind: Kind) throws {
        let store = try makeStore(kind)
        let items = Array(session.items.prefix(4))
        store.save([
            items[0].id: record(items[0], .delete),
            items[1].id: record(items[1], .delete),
            items[2].id: record(items[2], .keep),
            items[3].id: record(items[3], .later),
        ])
        store.settle([items[0].id], as: .deleted)
        store.settle([items[1].id], as: .gone)
        // A later settlement doesn't overwrite the first.
        store.settle([items[0].id], as: .gone)

        // Only the keep: the deleted and gone items aren't in the library anymore, and later isn't reviewed.
        #expect(store.reviewedCount() == 1)
        #expect(store.freedBytes() == items[0].bytes)
    }

    /// Saved for later, any age; deciding the item again takes it out.
    @Test(arguments: Kind.allCases)
    func laterIDsAreWhatsSavedForLaterUntilDecidedAgain(_ kind: Kind) throws {
        let store = try makeStore(kind)
        let items = session.items
        store.save([
            items[0].id: record(items[0], .later, at: now.addingTimeInterval(-3 * 86_400)),
            items[1].id: record(items[1], .later),
            items[2].id: record(items[2], .keep),
        ])
        #expect(store.laterIDs() == [items[0].id, items[1].id])

        store.save([items[1].id: record(items[1], .keep)])
        #expect(store.laterIDs() == [items[0].id])
        _ = store.excludedFromNewSession(asOf: now)
        #expect(store.laterIDs() == [items[0].id], "The same once the store has its decisions in memory")
    }

    @Test(arguments: Kind.allCases)
    func laterItemsSitOutForADay(_ kind: Kind) throws {
        let store = try makeStore(kind)
        let kept = session.items[0], later = session.items[1]
        store.save([kept.id: record(kept, .keep), later.id: record(later, .later)])

        #expect(store.excludedFromNewSession(asOf: now.addingTimeInterval(23 * 3600)) == [kept.id, later.id])
        #expect(store.excludedFromNewSession(asOf: now.addingTimeInterval(25 * 3600)) == [kept.id])
    }

    @Test(arguments: Kind.allCases)
    func sessionRoundTripsAndClears(_ kind: Kind) throws {
        let store = try makeStore(kind)
        let saved = SavedSession(session: session, index: 7, marks: ["g": ["a", "b"]], finished: false)

        store.saveSession(saved)
        #expect(store.loadSession() == saved)
        #expect(store.lastSessionNumber() == session.number)

        var next = saved
        next.index = 8
        next.finished = true
        store.saveSession(next)
        #expect(store.loadSession() == next)

        store.saveSession(nil)
        #expect(store.loadSession() == nil)
    }

    /// Every kind of row, and exactly which a fresh pass forgets: open keeps and laters with no edit
    /// waiting. The pile, pending edits, settled rows (so freed bytes), the history, the deck and
    /// preferences all stay.
    @Test(arguments: Kind.allCases)
    func aFreshPassForgetsOnlyOpenKeepsAndLatersWithoutAnEdit(_ kind: Kind) throws {
        let store = try makeStore(kind)
        let settlements: [Settlement?] = [nil, .deleted, .gone, .undeletable]
        let edit = PendingEdit(range: TrimRange(start: 0, end: 1), originalDuration: 3)
        var expectedGone: Set<LibraryItem.ID> = []
        var all: Set<LibraryItem.ID> = []
        var n = 0
        for decision in [Decision.keep, .later, .delete] {
            for settlement in settlements {
                for hasEdit in [false, true] {
                    n += 1
                    let item = LibraryItem(id: "row-\(n)", kind: .video(duration: 3), date: now, location: nil, bytes: Int64(n) * 1_000,
                                           image: .photoKit(localIdentifier: "row-\(n)"))
                    // Each row its own time, so the pile and edits keep one order (oldest decision first).
                    var stored = record(item, decision, at: now.addingTimeInterval(Double(n)))
                    stored.edit = hasEdit ? edit : nil
                    store.save([item.id: stored])
                    if let settlement { store.settle([item.id], as: settlement) }
                    all.insert(item.id)
                    // Only a keep keeps its edit; any other decision drops it as it's saved.
                    let editWaits = hasEdit && decision == .keep
                    if decision != .delete, settlement == nil, !editWaits { expectedGone.insert(item.id) }
                }
            }
        }
        store.recordCleanup([CleanupEntry(at: now, category: .video, count: 1, bytes: 5_000)])
        store.saveSession(SavedSession(session: session, index: 1, marks: [:], finished: false))
        store.skipFavorites = false
        let pile = store.pile()
        let edits = store.pendingEdits()
        let freed = store.freedBytes()
        let history = store.cleanupHistory()
        let saved = store.loadSession()

        store.startFreshPass()

        #expect(Set(store.decisions(for: all).keys) == all.subtracting(expectedGone))
        #expect(expectedGone.count == 3)
        #expect(store.pile() == pile)
        #expect(!pile.isEmpty)
        #expect(store.pendingEdits() == edits)
        #expect(!edits.isEmpty)
        #expect(store.freedBytes() == freed)
        #expect(freed > 0)
        #expect(store.cleanupHistory() == history)
        #expect(store.loadSession() == saved)
        #expect(!store.skipFavorites)
        #expect(store.excludedFromNewSession(asOf: now).isDisjoint(with: expectedGone))
        #expect(store.laterIDs().isDisjoint(with: expectedGone))
    }

    @Test(arguments: Kind.allCases)
    func resetForgetsEverything(_ kind: Kind) throws {
        let store = try makeStore(kind)
        let item = session.items[0]
        store.save([item.id: record(item, .delete)])
        store.saveSession(SavedSession(session: session, index: 1, marks: [:], finished: false))
        store.skipFavorites = false

        store.reset()

        #expect(store.decisions(for: [item.id]).isEmpty)
        #expect(store.pile().isEmpty)
        #expect(store.loadSession() == nil)
        #expect(store.lastSessionNumber() == 0)
        #expect(store.skipFavorites)
    }
}

/// Decks and decisions saved while the "receipt" flag existed hold it inside their item JSON.
/// They must still load: pending deletes stay in the pile, undo records stay, and the deck isn't dropped.
@MainActor
struct RemovedReceiptFlagStoreTests {
    private static let blurry = #""flags":["blurry"]"#
    private static let receiptAndBlurry = #""flags":["receipt","blurry"]"#

    private let session = MockFeedBuilder().makeSessionNow(number: 3)

    @Test func pileAndDecisionsSavedWithAReceiptFlagStillLoad() throws {
        let container = try SwiftDataProgressStore.makeContainer(inMemory: true)
        let store = SwiftDataProgressStore(container: container, defaults: nil)
        let item = try #require(session.items.first { $0.flags == [.blurry] }, "The mock deck has a blurry photo")
        store.save([item.id: StoredDecision(decision: .delete, decidedAt: .now, sessionNumber: session.number, item: item)])

        let row = try #require(try container.mainContext.fetch(FetchDescriptor<ItemProgress>()).first)
        let json = try #require(String(data: row.itemData, encoding: .utf8))
        #expect(json.contains(Self.blurry))
        row.itemData = Data(json.replacingOccurrences(of: Self.blurry, with: Self.receiptAndBlurry).utf8)
        try container.mainContext.save()

        #expect(store.pile() == [item])
        #expect(store.decisions(for: [item.id])[item.id]?.item == item)
    }

    @Test func aSavedSessionWithAReceiptFlagStillLoads() throws {
        let container = try SwiftDataProgressStore.makeContainer(inMemory: true)
        let store = SwiftDataProgressStore(container: container, defaults: nil)
        let saved = SavedSession(session: session, index: 2, marks: [:], finished: false)
        store.saveSession(saved)

        let row = try #require(try container.mainContext.fetch(FetchDescriptor<SessionProgress>()).first)
        let json = try #require(String(data: row.snapshot, encoding: .utf8))
        #expect(json.contains(Self.blurry))
        row.snapshot = Data(json.replacingOccurrences(of: Self.blurry, with: Self.receiptAndBlurry).utf8)
        try container.mainContext.save()

        #expect(store.loadSession() == saved)
    }
}
