import Foundation

/// How far the library scan has got, as onboarding's "Your library" tells it (JUN-159).
enum LibraryScanProgress: Equatable, Sendable {
    case scanning
    /// Waiting on Low Power Mode or a hot phone; it carries on by itself.
    case paused
    case finished
}

/// One row of "Your library": one of the user's answers to "What's taking up space?" and what the scan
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

/// Builds "Your library"'s rows from the dashboard's rows. Pure; ties go by `SpaceAnswer` order.
enum LibraryFindings {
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

    /// One row per pick, in the question's order. "Not sure", or no answer, shows the three biggest.
    ///
    /// Duplicates and similar shots come from the first deck's grouping, which doesn't grow while onboarding
    /// is up, so that row never claims a zero: it's found or still looking. The others come from the index
    /// and are a real zero only once the scan has finished.
    static func rows(picks: Set<SpaceAnswer>, dashboard: [DashboardSnapshot.Row], progress: LibraryScanProgress) -> [LibraryFinding] {
        let totals = Dictionary(uniqueKeysWithValues: SpaceAnswer.allCases.map { ($0, total($0, in: dashboard)) })
        let chosen = SpaceAnswer.allCases.filter { picks.contains($0) && $0 != .notSure }
        let shown = chosen.isEmpty
            ? Array(SpaceAnswer.allCases.filter { $0 != .notSure }
                .sorted { (totals[$0]?.bytes ?? 0) > (totals[$1]?.bytes ?? 0) }
                .prefix(3))
            .sorted { SpaceAnswer.allCases.firstIndex(of: $0)! < SpaceAnswer.allCases.firstIndex(of: $1)! }
            : chosen
        return shown.map { answer in
            let total = totals[answer] ?? (0, 0)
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

    private static func total(_ answer: SpaceAnswer, in rows: [DashboardSnapshot.Row]) -> (count: Int, bytes: Int64) {
        let targets = targets(for: answer)
        return rows.filter { targets.contains($0.focus) }.reduce((0, 0)) { ($0.0 + $1.count, $0.1 + $1.bytes) }
    }
}
