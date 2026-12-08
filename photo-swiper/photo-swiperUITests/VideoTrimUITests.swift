import XCTest

/// Trimming in the full-screen video (JUN-7): moving a handle shows what the trim saves, leaving with
/// the handles moved asks first, and saving keeps the card with the trim queued in the bin.
final class VideoTrimUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
        MainActor.assumeIsolated { XCUIDevice.shared.orientation = .portrait }
    }

    @MainActor
    func testUntouchedHandlesCloseWithoutAsking() throws {
        let app = launch()
        let scrubber = openVideo(app)
        XCTAssertTrue(trimStart(app).waitForExistence(timeout: 5), "The mock clip is long enough to trim")
        XCTAssertFalse(summary(app).exists, "No summary before a handle moves")
        attachScreenshot(app, "untouched")

        tapCenter(onScreen(app, "Close"))
        XCTAssertTrue(scrubber.waitForNonExistence(timeout: 3), "Closes at once")
    }

    @MainActor
    func testLeavingWithAMovedHandleAsksFirst() throws {
        let app = launch()
        let position = topCard(app)
        let scrubber = openVideo(app)
        moveStartHandle(app, scrubber: scrubber)
        XCTAssertTrue(summary(app).waitForExistence(timeout: 2), "Moving a handle shows what it saves")
        XCTAssertTrue((summary(app).label).contains("saves ~"))
        attachScreenshot(app, "trimmed")

        tapCenter(onScreen(app, "Close"))
        XCTAssertTrue(app.staticTexts["Save changes?"].waitForExistence(timeout: 3), "Closing asks first")
        attachScreenshot(app, "asking")
        keepEditing(app)
        XCTAssertTrue(scrubber.exists, "Keep editing stays")
        XCTAssertTrue(summary(app).exists, "and keeps the handles")

        swipeDown(app)
        let discard = app.buttons["Discard"]
        XCTAssertTrue(discard.waitForExistence(timeout: 2), "Swiping down asks too")
        discard.tap()
        XCTAssertTrue(scrubber.waitForNonExistence(timeout: 3), "Discard closes")
        XCTAssertTrue(waitForTopCard(app, is: position), "Discarding decides nothing")
        XCTAssertTrue(emptyPile(app).exists)
    }

    @MainActor
    func testSavingATrimKeepsTheCardAndOffersUndo() throws {
        let app = launch()
        let position = topCard(app)
        let scrubber = openVideo(app)
        moveStartHandle(app, scrubber: scrubber)
        let save = app.descendants(matching: .any)["video.trimSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 2))

        tapCenter(save)

        // The toast is looked for first: it hides itself after `-toastSeconds` (30 s here, 4 s in the app), and
        // the clock starts at Save, not when the viewer has finished closing.
        let toast = app.descendants(matching: .any)["feed.trimToast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5), "A toast says the trim is queued")
        XCTAssertTrue(scrubber.waitForNonExistence(timeout: 3), "Trim closes the viewer")
        XCTAssertTrue(waitForTopCard(app, not: position), "The video counts as kept and the feed moves on")
        // Undo is at the toast's trailing end.
        toast.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(waitForTopCard(app, is: position), "Undo brings the video back")
        XCTAssertTrue(toast.waitForNonExistence(timeout: 2), "and the toast goes")
    }

    /// JUN-167: a free user gets one free trim a day (ShippedDefaults.json). The first saves like an unlocked one;
    /// the next, after a relaunch (the try is saved), asks to unlock instead.
    @MainActor
    func testFreeTrialSavesOneTrimThenAsksToUnlock() throws {
        var app = launch(unlocked: false, resetTrials: true)
        let position = topCard(app)
        var scrubber = openVideo(app)
        moveStartHandle(app, scrubber: scrubber)
        let caption = app.descendants(matching: .any)["video.trialCaption"]
        XCTAssertTrue(caption.waitForExistence(timeout: 2), "Saving says it uses the free try")
        XCTAssertEqual(caption.label, "1 free trim left today")
        attachScreenshot(app, "free try")
        tapCenter(app.descendants(matching: .any)["video.trimSave"])
        XCTAssertTrue(scrubber.waitForNonExistence(timeout: 3), "The tried trim saves and closes the viewer")
        XCTAssertTrue(waitForTopCard(app, not: position), "and keeps the video")
        XCTAssertFalse(app.buttons["paywall.unlock"].exists, "No paywall for the free try")

        app.terminate()
        app = launch(unlocked: false, resetTrials: false)
        scrubber = openVideo(app)
        moveStartHandle(app, scrubber: scrubber)
        let save = app.descendants(matching: .any)["video.trimSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 2))
        XCTAssertFalse(app.descendants(matching: .any)["video.trialCaption"].exists, "No tries left to mention")
        tapCenter(save)
        XCTAssertTrue(app.buttons["paywall.unlock"].waitForExistence(timeout: 5), "The second trim asks to unlock")
        attachScreenshot(app, "asks to unlock")
    }

    // MARK: Helpers

    /// Unlocked by default: most of these test the trimmer, which free users only get to try (ShippedDefaults.json).
    @MainActor
    private func launch(unlocked: Bool = true, resetTrials: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockLibrary", "YES", "-hasSeenSwipeHint", "YES", "-resetTunables", "YES", "-startAt", "video",
                               // The trim toast stays up long enough for a slow runner to reach its Undo.
                               "-toastSeconds", "30",
                               "-unlocked", unlocked ? "YES" : "NO",
                               // Free tries of the trimmer are saved across launches (JUN-167).
                               "-resetTrials", resetTrials ? "YES" : "NO",
        ]
        app.launch()
        return app
    }

    @MainActor
    private func openVideo(_ app: XCUIApplication) -> XCUIElement {
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Video, ")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let scrubber = app.descendants(matching: .any)["videoScrubber"]
        XCTAssertTrue(scrubber.waitForExistence(timeout: 3))
        return scrubber
    }

    @MainActor
    private func trimStart(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["video.trimStart"]
    }

    @MainActor
    private func summary(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["video.trimSummary"]
    }

    /// Drags the start handle about a third of the way in.
    @MainActor
    private func moveStartHandle(_ app: XCUIApplication, scrubber: XCUIElement) {
        let handle = trimStart(app)
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)))
    }

    /// Answers the "Save changes?" dialog with Keep editing. It's the dialog's cancel button, which iOS 26
    /// and later don't draw: a tap outside the dialog cancels it there. iOS 18 shows the button. On a busy
    /// simulator the tap outside has been missed, like taps on the frame strip, so it's made once more if the
    /// dialog is still up.
    @MainActor
    private func keepEditing(_ app: XCUIApplication) {
        let title = app.staticTexts["Save changes?"]
        let button = app.buttons["Keep editing"]
        if button.waitForExistence(timeout: 1) {
            button.tap()
        } else {
            let outside = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            outside.tap()
            if !title.waitForNonExistence(timeout: 3) { outside.tap() }
        }
        XCTAssertTrue(title.waitForNonExistence(timeout: 5), "Keep editing closes the dialog")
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

    @MainActor
    private func waitForTopCard(_ app: XCUIApplication, not id: String, timeout: TimeInterval = 3) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", id), object: cardMarker(app))
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// The cover leaves the feed's buttons in the tree underneath; prefer the one on top.
    @MainActor
    private func onScreen(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
        return matches.last { $0.isEnabled && $0.isHittable } ?? matches.last { $0.isEnabled } ?? matches.last ?? app.buttons[label]
    }

    @MainActor
    private func emptyPile(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "0 MB to clear")).firstMatch
    }

    /// Through the upper part of the screen, clear of the strip.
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
