import Foundation
import Observation
import UIKit

/// When the indexer may run: in the foreground, outside Low Power Mode, and while the device is cool.
enum IndexGate {
    static func canRun(isForeground: Bool, isLowPower: Bool, thermal: ProcessInfo.ThermalState) -> Bool {
        isForeground && !isLowPower && (thermal == .nominal || thermal == .fair)
    }
}

/// Starts the library indexer once photo access is granted and pauses it when it shouldn't run.
///
/// Pausing cancels the run; the indexer's work queue is rebuilt from what's stored, so the next run
/// resumes without redoing anything. A run is due at access and on every return to the foreground,
/// which picks up photos taken since. Removals reported by the library are forwarded as they happen,
/// with full access only: a narrowed limited selection reports its unselected items as removed.
/// Foreground only for now: no background tasks.
///
/// Observable for onboarding's "Your library" (JUN-159), which says whether the scan is going, waiting
/// (`isPaused`) or done (`hasFinished`).
@Observable
@MainActor
final class IndexScheduler {
    @ObservationIgnored private let indexer: LibraryIndexer
    @ObservationIgnored private let library: any PhotoLibraryProviding
    @ObservationIgnored private var hasAccess = false
    @ObservationIgnored private var isForeground = true
    /// A run is wanted and hasn't finished since it was asked for.
    @ObservationIgnored private var isDue = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var runID = 0
    @ObservationIgnored private var vanishedTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    /// A run is wanted but can't go: Low Power Mode, a hot phone, or the background.
    private(set) var isPaused = false
    /// A run has gone all the way through since access was granted.
    private(set) var hasFinished = false

    init(indexer: LibraryIndexer, library: any PhotoLibraryProviding) {
        self.indexer = indexer
        self.library = library
    }

    /// Call once access is anything but denied. Later calls do nothing.
    func accessGranted() {
        guard !hasAccess else { return }
        hasAccess = true
        isDue = true
        isForeground = UIApplication.shared.applicationState != .background
        observe()
        let vanished = library.vanishedItems()
        vanishedTask = Task { [indexer, library] in
            for await ids in vanished where library.currentAccess() == .full { await indexer.remove(ids) }
        }
        update()
    }

    private func update() {
        let info = ProcessInfo.processInfo
        let allowed = hasAccess && IndexGate.canRun(isForeground: isForeground, isLowPower: info.isLowPowerModeEnabled, thermal: info.thermalState)
        isPaused = hasAccess && isDue && !allowed
        if !allowed {
            task?.cancel()
            task = nil
        } else if isDue, task == nil {
            runID += 1
            let id = runID
            task = Task(priority: .utility) { [indexer, weak self] in
                await indexer.run()
                self?.runEnded(id, cancelled: Task.isCancelled)
            }
        }
    }

    private func runEnded(_ id: Int, cancelled: Bool) {
        guard id == runID else { return }
        task = nil
        if !cancelled {
            isDue = false
            hasFinished = true
        }
    }

    private func observe() {
        let center = NotificationCenter.default
        let on = { [weak self] (name: Notification.Name, change: @escaping @Sendable @MainActor (IndexScheduler) -> Void) in
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    change(self)
                    self.update()
                }
            }
        }
        observers = [
            on(UIApplication.didEnterBackgroundNotification) { $0.isForeground = false },
            on(UIApplication.willEnterForegroundNotification) { $0.isForeground = true; $0.isDue = true },
            on(.NSProcessInfoPowerStateDidChange) { _ in },
            on(ProcessInfo.thermalStateDidChangeNotification) { _ in },
        ]
    }
}
