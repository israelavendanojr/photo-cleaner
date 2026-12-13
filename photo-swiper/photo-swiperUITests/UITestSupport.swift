import XCTest

/// What the UI test classes share: setup, launching on the mock library, and the waits and gestures they use.
/// They drive the real swipe gesture and buttons against the mock deck. The deck has no position to read, so
/// tests follow the top card through the debug `feed.currentCard` marker instead.
///
/// Split out of one file in JUN-132, so a change to one area runs only its classes (`make test-ui-affected`).
class BristleUITestCase: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
        // Drags and taps use portrait coordinates; a simulator left rotated breaks them.
        // XCTest runs setUp on the main thread.
        MainActor.assumeIsolated { XCUIDevice.shared.orientation = .portrait }
    }

    /// A sideways swipe across the middle of the screen: forward is right to left.
    @MainActor
    func swipe(_ app: XCUIApplication, forward: Bool) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: forward ? 0.8 : 0.2, dy: 0.45))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: forward ? 0.2 : 0.8, dy: 0.45))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0)
    }

    @MainActor
    func topCategoryRows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "library.row."))
    }

    /// Library tab, then the gear.
    @MainActor
    func openSettings(_ app: XCUIApplication) {
        let library = app.buttons["Library"]
        if library.waitForExistence(timeout: 5), library.isHittable { library.tap() }
        let gear = app.buttons["library.settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 5))
        gear.tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.title"].waitForExistence(timeout: 3), "Settings opens")
    }

    @MainActor
    func closeSettings(_ app: XCUIApplication) {
        let done = app.buttons["settings.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 3), "Settings closes")
    }

    /// The Admin tab, shown in Developer mode (on by default in debug builds).
    @MainActor
    func openAdmin(_ app: XCUIApplication) {
        let admin = app.buttons["Admin"]
        XCTAssertTrue(admin.waitForExistence(timeout: 5), "The Admin tab shows")
        admin.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.title"].waitForExistence(timeout: 3), "Admin Tools opens")
    }

    /// Taps a SwiftUI switch on its knob; a tap on the label doesn't always flip it.
    @MainActor
    func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    @MainActor
    func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 3) -> Bool {
        let predicate = NSPredicate(format: "value == %@", value)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }

    /// Polls every 0.1s; `XCTNSPredicateExpectation` checks about once a second, which can miss
    /// a short-lived label like "Restoring…".
    @MainActor
    func waitForLabel(_ element: XCUIElement, containing text: String, timeout: TimeInterval) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            if element.exists, element.label.contains(text) { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.1))
        } while Date.now < deadline
        return false
    }

    /// Waits for an element to be on screen and tappable, for example once a cover has finished sliding up.
    @MainActor
    func waitForHittable(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            if element.exists, element.isHittable { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.1))
        } while Date.now < deadline
        return false
    }

    /// Checks that something stays true for `seconds`, for a gesture that must change nothing. Fails as soon
    /// as it stops being true, so a regression shows straight away rather than after a fixed sleep.
    @MainActor
    func stays(for seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(seconds)
        repeat {
            if !condition() { return false }
            RunLoop.current.run(until: .now.addingTimeInterval(0.1))
        } while Date.now < deadline
        return condition()
    }

    @MainActor
    func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        // Admin Tools is long (JUN-158 added Onboarding photos, JUN-191 the tip raise), so allow enough swipes
        // for its last panel.
        for _ in 0..<14 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(element.exists)
    }

    /// The debug marker naming the top card by id, "none" while the deck waits on more.
    /// The debug marker saying whether the one-by-one review is on the best pick.
    @MainActor
    func bestPickMarker(_ app: XCUIApplication) -> XCUIElement {
        let marker = app.descendants(matching: .any)["review.bestPick"]
        XCTAssertTrue(marker.waitForExistence(timeout: 3), "The review shows")
        return marker
    }

    @MainActor
    func similarHero(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["similar.hero"]
    }

    @MainActor
    func cardMarker(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["feed.currentCard"]
    }

    /// Waits for the feed, then names its top card.
    @MainActor
    func topCard(_ app: XCUIApplication) -> String {
        let marker = cardMarker(app)
        XCTAssertTrue(marker.waitForExistence(timeout: 5), "The feed shows")
        XCTAssertTrue(waitForTopCard(app, not: "none", timeout: 5))
        return marker.label
    }

    @MainActor
    func waitForTopCard(_ app: XCUIApplication, is id: String, timeout: TimeInterval = 3) -> Bool {
        waitForMarker(app, NSPredicate(format: "label == %@", id), timeout: timeout)
    }

    @MainActor
    func waitForTopCard(_ app: XCUIApplication, not id: String, timeout: TimeInterval = 3) -> Bool {
        waitForMarker(app, NSPredicate(format: "exists == true AND label != %@", id), timeout: timeout)
    }

    @MainActor
    func waitForTopCard(_ app: XCUIApplication, containing text: String, timeout: TimeInterval = 5) -> Bool {
        waitForMarker(app, NSPredicate(format: "label CONTAINS %@", text), timeout: timeout)
    }

    @MainActor
    func waitForMarker(_ app: XCUIApplication, _ predicate: NSPredicate, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: cardMarker(app))
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// The full-screen batch review leaves the feed's buttons in the tree underneath it.
    /// Prefer an enabled match (the feed's Undo is disabled behind the review); tapping its
    /// center skips the scroll-to-visible step that fails on covered elements.
    /// Deletes everything in the open pile and waits for it to close.
    @MainActor
    func deleteAllInPile(_ app: XCUIApplication) {
        let bin = app.buttons["binButton"]
        XCTAssertTrue(bin.waitForExistence(timeout: 5))
        XCTAssertTrue(bin.isHittable, "The Delete button is clear of the home indicator")
        bin.tap()
        // The mock pile carries a pending video edit, so the alert offers "Clear"; "Delete" without one.
        let confirm = app.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Clear", "Delete"])).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(element(app, containing: "they stay in Recently Deleted").waitForExistence(timeout: 5))
        XCTAssertTrue(bin.waitForNonExistence(timeout: 4))
    }

    @MainActor
    func onScreen(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
        // A full-screen cover leaves the feed's buttons in the tree underneath, in no fixed order.
        return matches.last { $0.isEnabled && $0.isHittable } ?? matches.last { $0.isEnabled } ?? matches.last ?? app.buttons[label]
    }

    @MainActor
    func tapAndWait(_ button: XCUIElement) {
        tapCenter(button)
        // Let the fly-out finish before the next card accepts input.
        usleep(550_000)
    }

    /// Through the upper part of the screen, clear of the video timeline.
    @MainActor
    func swipeDown(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
    }

    @MainActor
    func tapCenter(_ element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    @MainActor
    func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        // Always the mock library, so tests never hit the photo permission prompt. The swipe
        // hint's nudge would move the card under a drag, so it counts as already seen. The unlock
        // offer after a delete shows once a day, so each launch starts with it due. Developer mode is
        // saved, so it's turned back on in case an earlier test left it off. First-time tips are off unless a
        // test asks for them (`-tips YES`), so none lands on what a test taps. Free tries of locked features are
        // saved across launches (JUN-167), so each launch starts with today's full count.
        var defaults = [
            "-mockLibrary", "YES", "-hasSeenSwipeHint", "YES", "-resetUpsell", "YES", "-resetTunables", "YES",
            "-resetDevMode", "YES", "-resetTrials", "YES",
        ]
        if !arguments.contains("-tips") { defaults += ["-tips", "NO"] }
        app.launchArguments = defaults + arguments
        app.launch()
        return app
    }

    @MainActor
    func element(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// The "to clear" counter at zero. A plain substring match would also hit "7.0 MB to clear", and a bare
    /// "0 MB " prefix would hit the Library hero ("0 MB cleared"), which stays in the tree under the feed.
    @MainActor
    func emptyPile(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "0 MB to clear")).firstMatch
    }

    @MainActor
    func drag(_ app: XCUIApplication, to target: CGVector, hold: TimeInterval = 0.05) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: hold, thenDragTo: app.coordinate(withNormalizedOffset: target))
    }

    /// Moves slowly and holds at the end before lifting, so every step of the drag registers.
    @MainActor
    func slowDrag(_ app: XCUIApplication, to target: CGVector) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: target), withVelocity: .slow, thenHoldForDuration: 1)
    }
}

extension XCUIElement {
    /// Drags the video timeline (`videoScrubber`) from near its start to `fraction` of its width, and says whether
    /// the playhead then reads that fraction of the clip (`waitForPlayhead`). The timeline maps x linearly onto the
    /// clip, so a paused video sits there. A busy simulator sometimes drops a synthesized drag on this strip, as on
    /// the Live Photo frame strip (docs/ci.md), so it drags up to 3 times; a seek that's really broken fails all 3.
    @MainActor
    func seek(to fraction: CGFloat) -> Bool {
        for _ in 0..<3 {
            coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: fraction, dy: 0.5)))
            if waitForPlayhead(at: fraction, timeout: 2) { return true }
        }
        return false
    }

    /// Waits for the timeline's value ("0:15 of 0:30") to read within `tolerance` seconds of `fraction` of the
    /// clip. A seek check against a known target: "the value changed" can't pass when the clip already sat there.
    @MainActor
    func waitForPlayhead(at fraction: Double, tolerance: Double = 1, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if let (current, duration) = Self.playhead(value as? String), duration > 0,
               abs(current - fraction * duration) <= tolerance {
                return true
            }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < deadline
        return false
    }

    /// The current time and length, in seconds, from "m:ss of m:ss".
    private static func playhead(_ value: String?) -> (Double, Double)? {
        let parts = value?.components(separatedBy: " of ").map { $0.split(separator: ":").compactMap { Double($0) } }
        guard let parts, parts.count == 2, parts.allSatisfy({ $0.count == 2 }) else { return nil }
        return (parts[0][0] * 60 + parts[0][1], parts[1][0] * 60 + parts[1][1])
    }
}
