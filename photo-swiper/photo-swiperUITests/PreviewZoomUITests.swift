import XCTest

/// Pinch zoom in the full-screen previews: zooming never decides, and while zoomed one finger
/// pans instead of swiping.
final class PreviewZoomUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
        // XCTest runs setUp on the main thread.
        MainActor.assumeIsolated { XCUIDevice.shared.orientation = .portrait }
    }

    @MainActor
    func testPinchedPhotoPansInsteadOfDeciding() throws {
        let app = launch()
        let position = topCard(app)
        let preview = app.descendants(matching: .any)["photoPreview"]

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        app.pinch(withScale: 3, velocity: 2)
        XCTAssertTrue(stays(for: 1) { preview.exists }, "Pinching doesn't close the preview")
        attachScreenshot(app, "pinched")

        drag(app, to: CGVector(dx: 0.02, dy: 0.5))
        XCTAssertTrue(stays(for: 1) { preview.exists }, "While zoomed, a swipe pans instead of deciding")
        attachScreenshot(app, "panned")

        // Back to fit, then a swipe closes again. On the photo itself: `app.doubleTap()` lets XCUITest pick the
        // point, which on a Live Photo can be its frame strip. The zoom-out animates with nothing to wait on,
        // and a swipe that starts before it ends would pan instead of closing.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).doubleTap()
        sleep(1)
        swipeDown(app)
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3), "At rest, swiping down closes")
        XCTAssertTrue(waitForTopCard(app, is: position), "Zooming doesn't move the feed")
        XCTAssertTrue(emptyPile(app).exists, "Zooming decides nothing")
    }

    @MainActor
    func testPinchedVideoKeepsPlayingAndPansInsteadOfDeciding() throws {
        let app = launch("-startAt", "video")
        XCTAssertTrue(element(app, containing: "Video, ").waitForExistence(timeout: 5))
        let position = topCard(app)

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let scrubber = app.descendants(matching: .any)["videoScrubber"]
        XCTAssertTrue(scrubber.waitForExistence(timeout: 3))
        XCTAssertTrue(onScreen(app, "Pause").waitForExistence(timeout: 5), "Playback starts on open")
        // The mock clip is short: back to the start so it's still playing after the pinch. On a slow simulator
        // the 8 s clip can already have finished, and a scrub doesn't restart a finished clip, so press Play then.
        scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)))
        if !waitForPlayButton(app, "Pause", timeout: 1), let play = playButton(app, "Play") {
            tapCenter(play)
        }
        XCTAssertTrue(waitForPlayButton(app, "Pause"), "Playing from the start")
        let startedAt = scrubber.value as? String

        app.pinch(withScale: 3, velocity: 2)
        attachScreenshot(app, "pinched")
        XCTAssertTrue(scrubber.exists, "Pinching doesn't close the preview")
        // A slow simulated pinch can outlast the clip, so check the clock moved, not the button.
        XCTAssertNotEqual(scrubber.value as? String, startedAt, "Pinching doesn't stop playback")

        drag(app, to: CGVector(dx: 0.88, dy: 0.45))
        XCTAssertTrue(stays(for: 1) { scrubber.exists }, "While zoomed, a swipe pans instead of deciding")

        // The controls stay on top and working while zoomed. The 8 s mock clip has nearly run out by now, so it
        // goes back to the start first: otherwise Play would reach the end and read Play again before the check.
        scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)))
        let shown = playButton(app, "Play") ?? playButton(app, "Pause")
        let frame = try XCTUnwrap(shown, "The play button shows while zoomed").frame
        let playPause = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY))
        if playButton(app, "Play") == nil { playPause.tap() }
        XCTAssertTrue(waitForPlayButton(app, "Play"), "Pause works while zoomed")
        playPause.tap()
        attachScreenshot(app, "play tapped while zoomed")
        XCTAssertTrue(waitForPlayButton(app, "Pause"), "Play works while zoomed")
        playPause.tap()
        XCTAssertTrue(waitForPlayButton(app, "Play"))
        let before = scrubber.value as? String
        scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
        XCTAssertNotEqual(scrubber.value as? String, before, "The timeline scrubs while zoomed")

        // As for the photo: the zoom-out animates with nothing to wait on.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).doubleTap()
        sleep(1)
        swipeDown(app)
        XCTAssertTrue(scrubber.waitForNonExistence(timeout: 3), "At rest, swiping down closes")
        XCTAssertTrue(waitForTopCard(app, is: position), "Zooming doesn't move the feed")
        XCTAssertTrue(emptyPile(app).exists, "Zooming decides nothing")
    }

    // MARK: Helpers

    @MainActor
    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockLibrary", "YES", "-hasSeenSwipeHint", "YES", "-resetTunables", "YES"] + arguments
        app.launch()
        return app
    }

    @MainActor
    private func cardMarker(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["feed.currentCard"]
    }

    @MainActor
    private func topCard(_ app: XCUIApplication) -> String {
        let marker = cardMarker(app)
        XCTAssertTrue(marker.waitForExistence(timeout: 5), "The feed shows")
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label != %@", "none"), object: marker)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: 5), .completed)
        return marker.label
    }

    @MainActor
    private func waitForTopCard(_ app: XCUIApplication, is id: String, timeout: TimeInterval = 3) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", id), object: cardMarker(app))
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// The cover leaves the feed's buttons in the tree underneath; prefer the one on top.
    @MainActor
    private func onScreen(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
        return matches.last { $0.isEnabled && $0.isHittable } ?? matches.last { $0.isEnabled } ?? matches.last ?? app.buttons[label]
    }

    /// The play button on top, by its label (Play or Pause), or nil. Read again each time, since the button
    /// changes label rather than being replaced.
    @MainActor
    private func playButton(_ app: XCUIApplication, _ label: String) -> XCUIElement? {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.last { $0.isHittable }
    }

    /// Polls every 0.25 s for the play button to read `label`. Each check lists the buttons with that label,
    /// so it isn't run more often than it needs to be.
    @MainActor
    private func waitForPlayButton(_ app: XCUIApplication, _ label: String, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            if playButton(app, label) != nil { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.25))
        } while Date.now < deadline
        return false
    }

    @MainActor
    private func element(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func emptyPile(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "0 MB to clear")).firstMatch
    }

    /// Checks that something stays true for `seconds`, for a gesture that must change nothing. Fails as soon
    /// as it stops being true.
    @MainActor
    private func stays(for seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(seconds)
        repeat {
            if !condition() { return false }
            RunLoop.current.run(until: .now.addingTimeInterval(0.1))
        } while Date.now < deadline
        return condition()
    }

    @MainActor
    private func drag(_ app: XCUIApplication, to target: CGVector) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: target))
    }

    /// Through the upper part of the screen, clear of the video timeline.
    @MainActor
    private func swipeDown(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
    }

    @MainActor
    private func tapCenter(_ element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
