import Foundation

/// How far the library scan has got, as onboarding's "Your library" tells it (JUN-159).
enum LibraryScanProgress: Equatable, Sendable {
    case scanning
    /// Waiting on Low Power Mode or a hot phone; it carries on by itself.
    case paused
    case finished
}

/// One row of "Your library": one of the main categories from "What's taking up space?" and what the scan
/// has found of it so far.
struct LibraryFinding: Equatable, Identifiable, Sendable {
    enum State: Equatable, Sendable {
        case found(count: Int, bytes: Int64)
        /// The scan has finished and found none: a real zero.
        case none
        /// Nothing yet. Never shown as 0, since more may turn up.
        case looking
    }

    let answer: SpaceAnswer
    let state: State
    var id: SpaceAnswer { answer }
}

/// Builds "Your library"'s rows from the dashboard's rows. Pure.
enum LibraryFindings {
    /// The categories every user sees, whatever they picked: the question's answers, in its order, without
    /// "Not sure". A full page reads better than one or two rows, and the picks already shaped the photo
    /// access caption.
    static let shown: [SpaceAnswer] = SpaceAnswer.allCases.filter { $0 != .notSure }

    /// What each answer counts. Duplicates and similar shots count only the extras.
    static func targets(for answer: SpaceAnswer) -> [FocusTarget] {
        switch answer {
        case .screenshots: [.category(.screenshot)]
        case .videos: [.allVideos]
        case .duplicates: [.category(.duplicate), .category(.similar)]
        case .blurry: [.blurry, .accidental]
        case .notSure: []
        }
    }

    /// One row per main category, in `shown`'s order.
    ///
    /// Duplicates and similar shots come from the first deck's grouping, which doesn't grow while onboarding
    /// is up, so that row never claims a zero: it's found or still looking. The others come from the index
    /// and are a real zero only once the scan has finished.
    static func rows(dashboard: [DashboardSnapshot.Row], progress: LibraryScanProgress) -> [LibraryFinding] {
        shown.map { answer in
            let total = total(answer, in: dashboard)
            let state: LibraryFinding.State = if total.count > 0 {
                .found(count: total.count, bytes: total.bytes)
            } else if progress == .finished, answer != .duplicates {
                .none
            } else {
                .looking
            }
            return LibraryFinding(answer: answer, state: state)
        }
    }

    /// The rows' sizes added up, for the page's big number. A photo in two categories (a blurry screenshot)
    /// counts in both, as the rows show it.
    static func totalBytes(_ rows: [LibraryFinding]) -> Int64 {
        rows.reduce(0) { sum, row in
            if case .found(_, let bytes) = row.state { sum + bytes } else { sum }
        }
    }

    private static func total(_ answer: SpaceAnswer, in rows: [DashboardSnapshot.Row]) -> (count: Int, bytes: Int64) {
        let targets = targets(for: answer)
        return rows.filter { targets.contains($0.focus) }.reduce((0, 0)) { ($0.0 + $1.count, $0.1 + $1.bytes) }
    }
}
