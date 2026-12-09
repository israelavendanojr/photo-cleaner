import Foundation

#if DEBUG
/// Builds 20-card pages from the bundled mock images: three pages with fresh ids each, then
/// nothing, so the endless deck and caught up can both be reached.
///
/// Card positions mirror the reference demo: videos at 3 and 11, similar shots
/// at 6 and 15, a screenshot batch at 8, three copies of one photo at 13, single photos everywhere
/// else. That's 45 photos, more than a real page's target, so the demo shows off every card kind.
/// The first page's first single cards are dated in the last week, so Recently added has a deck.
struct MockFeedBuilder: FeedBuilding {
    static let cardsPerSession = 20
    /// Pages after this come back empty.
    static let pageCount = 3
    /// How long the growing scan takes to find everything, from the first time it's asked.
    static let growthSeconds: TimeInterval = 12

    /// Onboarding's mock (`-startAt onboarding`): the scan finds things over `growthSeconds`, so "Your
    /// library" can be seen counting up. Otherwise it's the fixed `scan`.
    let growsOverTime: Bool
    private let clock = ScanClock()

    init(growsOverTime: Bool = false) {
        self.growsOverTime = growsOverTime
    }

    func makeSession(number: Int, options: FeedOptions) async -> Session {
        makeSessionNow(number: number, options: options)
    }

    /// A plausible mid-sized library.
    func clutterEstimate(excluding: Set<LibraryItem.ID>, now: Date) async -> ClutterEstimate? {
        ClutterEstimate(likelyClearCount: 1_240, likelyClearBytes: 8_400_000_000, screenshotCount: 312, similarGroupCount: 46)
    }

    /// A plausible mid-sized library, mostly analyzed; or, growing, partway there.
    func libraryScan(excluding: Set<LibraryItem.ID>, removed: Set<LibraryItem.ID>, later: Set<LibraryItem.ID>) async -> LibraryScan? {
        guard growsOverTime else { return Self.scan }
        return Self.scan(grownBy: min(clock.secondsSinceFirstAsked() / Self.growthSeconds, 1))
    }

    /// `scan` as found partway, 0...1. Screenshots and videos come first, blurry shots a little later and
    /// duplicates last, as analysis and grouping lag on a real library.
    static func scan(grownBy fraction: Double) -> LibraryScan {
        func grown(_ bucket: LibraryScan.Bucket, after start: Double) -> LibraryScan.Bucket {
            let f = max(0, min(1, (fraction - start) / (1 - start)))
            return .init(count: Int(Double(bucket.count) * f), bytes: Int64(Double(bucket.bytes) * f))
        }
        var grownScan = scan
        for (category, bucket) in scan.buckets {
            grownScan.buckets[category] = grown(bucket, after: category == .duplicate || category == .similar ? 0.5 : 0)
        }
        for (focus, bucket) in scan.focusBuckets {
            grownScan.focusBuckets[focus] = grown(bucket, after: focus == .blurry || focus == .accidental ? 0.25 : 0)
        }
        grownScan.scanPercent = fraction < 1 ? Int(fraction * 100) : nil
        return grownScan
    }

    static let scan = LibraryScan(
        buckets: [
            .video: .init(count: 38, bytes: 6_120_000_000),
            .duplicate: .init(count: 214, bytes: 1_870_000_000),
            .similar: .init(count: 486, bytes: 1_310_000_000),
            .screenshot: .init(count: 312, bytes: 540_000_000),
            .burst: .init(count: 92, bytes: 260_000_000),
            .photo: .init(count: 7_260, bytes: 17_900_000_000),
        ],
        focusBuckets: [
            .allVideos: .init(count: 1_120, bytes: 18_700_000_000),
            .livePhotos: .init(count: 4_010, bytes: 11_900_000_000),
            .accidental: .init(count: 140, bytes: 410_000_000),
            .blurry: .init(count: 380, bytes: 1_120_000_000),
            .documents: .init(count: 260, bytes: 520_000_000),
            .savedForLater: .init(count: 27, bytes: 96_000_000),
        ],
        indexedCount: 17_820, indexedBytes: 64_000_000_000, scanPercent: 86
    )

    /// When the growing scan was first asked for. Shared by copies of the builder.
    /// Unchecked: `lock` guards `start`, its only mutable state.
    private final class ScanClock: @unchecked Sendable {
        private let lock = NSLock()
        private var start: Date?

        func secondsSinceFirstAsked() -> TimeInterval {
            lock.withLock {
                let start = start ?? .now
                self.start = start
                return Date.now.timeIntervalSince(start)
            }
        }
    }

    /// Synchronous variant for previews and launch-time setup. `now` dates the recent cards and sets
    /// Recently added's cutoff.
    func makeSessionNow(number: Int, options: FeedOptions = FeedOptions(), now: Date = .now) -> Session {
        guard number <= Self.pageCount else { return Session(number: number, cards: []) }
        var factory = Factory(session: number, options: options, now: now)
        let recentSince = FocusTarget.recentCutoff(now: now, calendar: .current)
        let cards = (0..<Self.cardsPerSession).map { factory.card(at: $0) }.enumerated().filter { offset, card in
            guard let focus = options.focus else { return true }
            // Each page's first card is the mock's one real Live Photo; under this focus, single photos at
            // even positions stand in for more, though without a LIVE chip or motion.
            if focus == .livePhotos, case .photo = card { return offset.isMultiple(of: 2) }
            return card.matches(focus, only: options.only, recentSince: recentSince)
        }.map(\.element)
        // The sort holds within each page, enough for the demo and the tests.
        return Session(number: number, cards: options.sort.ordered(cards), scanPercentAtStart: number == 1 ? 38 : nil)
    }
}

// MARK: - Factory

/// The bundled mock images and places, shared by the mock deck and Admin Tools' mock cards.
enum MockImages {
    static let photos = [
        "photo-sunset", "photo-beach", "photo-desert", "photo-hills", "photo-dusk",
        "photo-coast", "photo-pink", "photo-night", "photo-room", "photo-cafe",
    ]
    static let pocket = "photo-pocket"
    static let receipt = "photo-receipt"
    /// The still of the bundled Live Photo pair (`mock-live.heic`, `mock-live.mov`).
    static let live = "photo-dusk"
    static let screenshots = ["shot-light", "shot-dark", "shot-cream", "shot-sand", "shot-lavender"]
    static let videos = ["video-waves", "video-party"]
    /// Similar sets: each has variants 1 to `similarVariants`, e.g. "similar-a-3".
    static let similarSets = ["similar-a", "similar-b"]
    static let similarVariants = 6
    static let locations = ["Santa Monica", "Los Angeles", "Joshua Tree", "Ojai", "Malibu", "Pasadena", "Big Sur", "Home"]
}

private struct Factory {
    private static let photoImages = MockImages.photos
    private static let screenshotImages = MockImages.screenshots
    private static let locations = MockImages.locations

    /// How many of the first page's first cards are recent: the single ones among them are re-dated to the
    /// last week.
    static let recentCards = 8

    let session: Int
    let options: FeedOptions
    /// The start of today, so two pages built the same day are equal.
    private let today: Date
    private var rng: SeededGenerator
    private let start: Date
    private var day: Date
    private var itemCount = 0

    init(session: Int, options: FeedOptions, now: Date) {
        self.session = session
        self.options = options
        today = Calendar.current.startOfDay(for: now)
        rng = SeededGenerator(seed: UInt64(17 + session * 101))
        // Session 1 starts on Saturday, September 14, 2024; each later session goes back a month.
        let start = Calendar.current.date(from: DateComponents(year: 2024, month: 9, day: 14, hour: 18))!
        self.start = Calendar.current.date(byAdding: .day, value: -30 * (session - 1), to: start)!
        day = self.start
    }

    mutating func card(at index: Int) -> FeedCard {
        let card = drawnCard(at: index)
        guard session == 1, index < Self.recentCards else { return card }
        // Drawn first, so the random draws and the rest of the deck don't shift; then dated yesterday noon,
        // the day before, and so on.
        let date = Calendar.current.date(byAdding: .hour, value: 12 - 24 * (index + 1), to: today)!
        switch card {
        case .photo(let item): return .photo(item.redated(date))
        case .video(let item): return .video(item.redated(date))
        default: return card
        }
    }

    private mutating func drawnCard(at index: Int) -> FeedCard {
        switch index {
        case 3: .video(video(bytes: 1_228_000_000, duration: 252, image: "video-waves", location: "Malibu"))
        case 11: .video(video(bytes: 846_000_000, duration: 167, image: "video-party", location: "Home"))
        case 6: .similar(similar(cardIndex: index, image: "similar-a", reason: "Sharpest of the set"))
        case 15: .similar(similar(cardIndex: index, image: "similar-b", reason: "Best exposure"))
        case 8: .batch(screenshots(cardIndex: index))
        case 13: .duplicates(duplicates(cardIndex: index, image: "photo-coast"))
        case 0: .photo(livePhoto())
        default: .photo(photo())
        }
    }

    // MARK: Card kinds

    private mutating func photo() -> LibraryItem {
        let roll = rng.unit()
        let flags: [LibraryItem.Flag] = roll < 0.14 ? [.blurry] : roll < 0.24 ? [.accidental] : []
        // An untagged receipt-looking photo. Same odds and random draws as before, so the mock deck doesn't shift.
        let isReceipt = (0.24..<0.29).contains(roll)
        let image = if flags.first == .accidental {
            MockImages.pocket
        } else if isReceipt {
            MockImages.receipt
        } else {
            Self.photoImages[Int(rng.unit() * Double(Self.photoImages.count))]
        }
        // Favorites only appear when the user hasn't asked to skip them.
        let isFavorite = !options.skipFavorites && flags.isEmpty && !isReceipt && rng.unit() < 0.15
        return LibraryItem(
            id: nextID(),
            kind: .photo,
            date: nextDate(),
            location: Self.locations[Int(rng.unit() * Double(Self.locations.count))],
            bytes: megabytes(1.8 + rng.unit() * 4),
            flags: flags,
            isFavorite: isFavorite,
            image: .bundled(image)
        )
    }

    /// The page's first card: a Live Photo whose still and motion are the bundled pair (`MockLivePhoto`).
    /// Drawn like any photo, so the rest of the deck doesn't shift.
    private mutating func livePhoto() -> LibraryItem {
        let drawn = photo()
        var item = LibraryItem(id: drawn.id, kind: .photo, date: drawn.date, location: drawn.location, bytes: drawn.bytes,
                               flags: drawn.flags, isFavorite: drawn.isFavorite, image: .bundled(MockImages.live))
        item.isLivePhoto = true
        return item
    }

    private mutating func video(bytes: Int64, duration: TimeInterval, image: String, location: String) -> LibraryItem {
        LibraryItem(id: nextID(), kind: .video(duration: duration), date: nextDate(), location: location, bytes: bytes, image: .bundled(image))
    }

    private mutating func similar(cardIndex: Int, image: String, reason: String) -> SimilarGroup {
        let date = nextDate()
        let items = (1...6).map { variant in
            LibraryItem(
                id: nextID(), kind: .photo, date: date, location: "Santa Monica",
                bytes: megabytes(3 + rng.unit() * 0.6), image: .bundled("\(image)-\(variant)")
            )
        }
        return SimilarGroup(id: cardID(cardIndex), items: items, bestID: items[0].id, reason: reason)
    }

    /// One photo saved three times, months apart; the newest copy is the largest, so it's the keeper.
    private mutating func duplicates(cardIndex: Int, image: String) -> DuplicateGroup {
        let saved = nextDate()
        let dates = [
            saved,
            Calendar.current.date(byAdding: .day, value: -47, to: saved)!,
            Calendar.current.date(byAdding: .day, value: -212, to: saved)!,
        ]
        let sizes = [4.2, 1.6, 1.4]
        let items = zip(dates, sizes).map { date, mb in
            LibraryItem(id: nextID(), kind: .photo, date: date, location: "Malibu", bytes: megabytes(mb), image: .bundled(image))
        }
        let others = items.dropFirst().sorted { $0.date < $1.date }
        return DuplicateGroup(id: cardID(cardIndex), items: [items[0]] + others, keepID: items[0].id, reason: "Highest resolution")
    }

    private mutating func screenshots(cardIndex: Int) -> ItemBatch {
        // "Last week" relative to the session's newest photo.
        let weekStart = Calendar.current.date(byAdding: .day, value: 8, to: start)!
        let items = (0..<14).map { k in
            LibraryItem(
                id: nextID(), kind: .photo,
                date: Calendar.current.date(byAdding: .day, value: k % 7, to: weekStart)!,
                location: "iPhone", bytes: megabytes(2 + rng.unit() * 1.2), flags: [.screenshot],
                image: .bundled(Self.screenshotImages[k % Self.screenshotImages.count])
            )
        }
        return ItemBatch(id: cardID(cardIndex), kind: .screenshots, label: "Screenshots", title: "14 screenshots from last week", items: items)
    }

    // MARK: Helpers

    private mutating func nextID() -> LibraryItem.ID {
        defer { itemCount += 1 }
        return "s\(session)-i\(itemCount)"
    }

    private func cardID(_ index: Int) -> String { "s\(session)-c\(index)" }

    /// Walks backwards through time, 0–2 days per item.
    private mutating func nextDate() -> Date {
        day = Calendar.current.date(byAdding: .day, value: -Int(rng.unit() * 2.2), to: day)!
        return day
    }

    private func megabytes(_ mb: Double) -> Int64 {
        Int64((mb * 10).rounded() * 100_000)
    }
}

private extension LibraryItem {
    /// The same item, taken on `date`.
    func redated(_ date: Date) -> LibraryItem {
        LibraryItem(id: id, kind: kind, date: date, location: location, bytes: bytes, flags: flags, isFavorite: isFavorite,
                    image: image, features: features, isLivePhoto: isLivePhoto)
    }
}
#endif
