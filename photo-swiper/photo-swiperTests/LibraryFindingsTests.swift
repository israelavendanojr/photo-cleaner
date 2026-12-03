import Foundation
import Testing
@testable import photo_swiper

/// "Your library"'s rows (JUN-159): one per answer, counted from the dashboard, never a 0 that isn't real.
@MainActor
struct LibraryFindingsTests {
    private func row(_ focus: FocusTarget, _ count: Int, _ bytes: Int64) -> DashboardSnapshot.Row {
        DashboardSnapshot.Row(focus: focus, count: count, bytes: bytes)
    }

    private var dashboard: [DashboardSnapshot.Row] {
        [row(.category(.screenshot), 300, 500), row(.allVideos, 40, 9_000), row(.category(.duplicate), 10, 100),
         row(.category(.similar), 20, 200), row(.blurry, 5, 50), row(.accidental), row(.livePhotos, 99, 99_999)]
    }

    private func row(_ focus: FocusTarget) -> DashboardSnapshot.Row { row(focus, 3, 30) }

    @Test func oneRowPerPickInTheQuestionsOrder() {
        let rows = LibraryFindings.rows(picks: [.blurry, .screenshots], dashboard: dashboard, progress: .scanning)
        #expect(rows.map(\.answer) == [.screenshots, .blurry])
        #expect(rows[0].state == .found(count: 300, bytes: 500))
        #expect(rows[1].state == .found(count: 8, bytes: 80), "Blurry and accidental together")
    }

    @Test func duplicatesAndSimilarCountTogether() {
        let rows = LibraryFindings.rows(picks: [.duplicates], dashboard: dashboard, progress: .scanning)
        #expect(rows.first?.state == .found(count: 30, bytes: 300))
    }

    @Test func notSureShowsTheThreeBiggest() {
        let rows = LibraryFindings.rows(picks: [.notSure], dashboard: dashboard, progress: .scanning)
        #expect(rows.map(\.answer) == [.screenshots, .videos, .duplicates])
        #expect(LibraryFindings.rows(picks: [], dashboard: dashboard, progress: .scanning).map(\.answer)
            == [.screenshots, .videos, .duplicates])
    }

    /// Nothing found yet: no sizes to rank by, so the question's order breaks the tie.
    @Test func notSureWithNothingFoundKeepsTheQuestionsOrder() {
        let rows = LibraryFindings.rows(picks: [.notSure], dashboard: [], progress: .scanning)
        #expect(rows.map(\.answer) == [.screenshots, .videos, .duplicates])
        #expect(rows.allSatisfy { $0.state == .looking })
    }

    @Test func nothingFoundWhileScanningIsStillLooking() {
        let rows = LibraryFindings.rows(picks: [.screenshots, .videos], dashboard: [], progress: .scanning)
        #expect(rows.allSatisfy { $0.state == .looking })
        let paused = LibraryFindings.rows(picks: [.screenshots], dashboard: [], progress: .paused)
        #expect(paused.first?.state == .looking)
    }

    @Test func aFinishedScanWithNoneFoundIsARealZero() {
        let rows = LibraryFindings.rows(picks: [.screenshots, .blurry], dashboard: [], progress: .finished)
        #expect(rows.allSatisfy { $0.state == .none })
    }

    // MARK: Following the scan

    private func atYourLibrary() async -> FeedViewModel {
        let library = FakeLibrary()
        library.needsPrompt = true
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: TestEntitlements(isUnlocked: false),
                               defaults: freshDefaults())
        await vm.start()
        await vm.start()
        await vm.advanceOnboarding()
        return vm
    }

    @Test func followingTheScanFillsTheRowsAndStopsWhenOnboardingMovesOn() async {
        let vm = await atYourLibrary()
        #expect(vm.onboardingStep == .library)
        vm.toggleSpaceAnswer(.screenshots)
        vm.onboardingLibraryRefreshInterval = .milliseconds(5)
        let follow = Task { await vm.followLibraryScan() }
        while vm.dashboardSnapshot == nil { await Task.yield() }
        #expect(vm.onboardingFindings.first?.state == .found(count: 312, bytes: 540_000_000))

        await vm.advanceOnboarding()
        await follow.value
        #expect(vm.onboardingStep == .upsell, "The loop ended on its own once the step moved on")
    }

    @Test func followingOutsideYourLibraryDoesNothing() async {
        let library = FakeLibrary()
        library.needsPrompt = true
        let vm = FeedViewModel(library: library, builder: MockFeedBuilder(), entitlements: TestEntitlements(), defaults: freshDefaults())
        await vm.start()
        await vm.followLibraryScan()
        #expect(vm.dashboardSnapshot == nil)
    }

    /// The onboarding mock's scan grows, so the screen can be checked counting up in the simulator.
    @Test func theMockScanGrowsToTheFullLibrary() {
        let start = MockFeedBuilder.scan(grownBy: 0)
        let middle = MockFeedBuilder.scan(grownBy: 0.4)
        let end = MockFeedBuilder.scan(grownBy: 1)
        #expect(start.buckets[.screenshot]?.count == 0)
        #expect((middle.buckets[.screenshot]?.count ?? 0) > 0)
        #expect(middle.buckets[.duplicate]?.count == 0, "Duplicates lag behind")
        #expect(middle.scanPercent == 40)
        #expect(end == MockFeedBuilder.scan.withScanPercent(nil))
    }

    /// Groups come from the first deck and don't grow during onboarding, so duplicates never claim zero.
    @Test func duplicatesNeverClaimZero() {
        let rows = LibraryFindings.rows(picks: [.duplicates], dashboard: [], progress: .finished)
        #expect(rows.first?.state == .looking)
    }
}

private extension LibraryScan {
    func withScanPercent(_ percent: Int?) -> LibraryScan {
        var scan = self
        scan.scanPercent = percent
        return scan
    }
}
