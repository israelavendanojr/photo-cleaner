import XCTest

/// Flattening a Live Photo from the full-screen viewer (JUN-79): it keeps the card with a flatten queued in the
/// bin's Flattens section, where swiping it away cancels it and clearing the bin makes the still. Picking
/// another frame from the strip turns it into Change & Flatten (JUN-106). The mock deck's first card is a
/// Live Photo.
final class LivePhotoFlattenUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
        // XCTest runs setUp on the main thread.
        MainActor.assumeIsolated { XCUIDevice.shared.orientation = .portrait }
    }

    @MainActor
    func testFlatteningKeepsTheCardAndOffersUndo() throws {
        let app = launch()
        let position = topCard(app)
        openTopCard(app)
        let flatten = app.buttons["photo.flatten"]
        XCTAssertTrue(flatten.waitForExistence(timeout: 3), "A Live Photo offers Flatten")
        XCTAssertTrue(app.descendants(matching: .any)["photo.flattenSummary"].label.contains("saves"), "It says what it saves")
        attachScreenshot(app, "flatten bar")

        flatten.tap()

        // The toast first: it hides itself `-toastSeconds` after the tap (see VideoTrimUITests).
        let toast = app.descendants(matching: .any)["feed.trimToast"]
        XCTAssertTrue(toast.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForTopCard(app, not: position), "The photo counts as kept and the feed moves on")
        XCTAssertTrue(toast.label.contains("Flatten queued"), "The toast names the flatten: \(toast.label)")
        toast.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(waitForTopCard(app, is: position), "Undo brings it back")
    }

    @MainActor
    func testTheBinListsTheFlattenAndSwipingItAwayCancelsIt() throws {
        let app = launch()
        flattenTopCard(app)

        tapCenter(element(app, containing: "to clear"))
        let row = app.descendants(matching: .any)["pile.flattenRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 3), "Flattens has the photo")
        XCTAssertTrue(app.staticTexts["Flattens"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["pile.editRow"].exists, "Not under Edits")
        XCTAssertTrue(app.buttons["binButton"].label.hasPrefix("Clear bin"))
        attachScreenshot(app, "flattens section")

        row.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: -0.4, dy: 0.5)))
        XCTAssertTrue(row.waitForNonExistence(timeout: 3), "Swiping it away cancels the flatten")
    }

    @MainActor
    func testClearingTheBinMakesTheStill() throws {
        let app = launch()
        flattenTopCard(app)

        tapCenter(element(app, containing: "to clear"))
        let bin = app.buttons["binButton"]
        XCTAssertTrue(bin.waitForExistence(timeout: 3))
        bin.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.label.contains("Clear the bin") || alert.staticTexts["Clear the bin?"].exists)
        XCTAssertTrue(element(app, containing: "1 flattened photo").exists, "The confirm names the flatten")
        app.alerts.buttons["Clear"].tap()

        let freed = element(app, containing: "Freed ")
        XCTAssertTrue(freed.waitForExistence(timeout: 10), "The bin says what was freed")
    }

    // MARK: Picking another key photo (JUN-106)

    @MainActor
    func testPickingAnotherFrameOffersChangeAndFlattenAndResetGoesBack() throws {
        let app = launch()
        openTopCard(app)
        let flatten = app.buttons["photo.flatten"]
        XCTAssertTrue(flatten.waitForExistence(timeout: 3))
        pickEarlyFrame(app)

        XCTAssertTrue(waitForLabel(flatten, "Change & Flatten"), "Another frame always flattens: \(flatten.label)")
        XCTAssertTrue(app.descendants(matching: .any)["photo.frameNote"].exists, "It says the frame is lower resolution")
        attachScreenshot(app, "change and flatten")

        app.buttons["photo.frameReset"].tap()
        XCTAssertTrue(waitForLabel(flatten, "Flatten"), "Reset goes back to the key photo")
        XCTAssertFalse(app.descendants(matching: .any)["photo.frameNote"].exists)
    }

    @MainActor
    func testLeavingWithAnotherFramePickedAsksFirst() throws {
        let app = launch()
        let position = topCard(app)
        openTopCard(app)
        XCTAssertTrue(app.buttons["photo.flatten"].waitForExistence(timeout: 3))
        pickEarlyFrame(app)
        XCTAssertTrue(waitForLabel(app.buttons["photo.flatten"], "Change & Flatten"))

        closeButton(app).tap()
        XCTAssertTrue(app.staticTexts["Save changes?"].waitForExistence(timeout: 3), "Leaving asks first")
        keepEditing(app)
        XCTAssertTrue(app.descendants(matching: .any)["photoPreview"].exists, "Keep editing stays")
        XCTAssertEqual(app.buttons["photo.flatten"].label, "Change & Flatten", "and keeps the frame")

        closeButton(app).tap()
        XCTAssertTrue(app.buttons["Discard"].waitForExistence(timeout: 3))
        app.buttons["Discard"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["photoPreview"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(waitForTopCard(app, is: position), "Discarding decides nothing")
    }

    @MainActor
    func testADecisionSwipeWithAnotherFramePickedAsksAndDiscardDecidesAsSwiped() throws {
        let app = launch()
        let position = topCard(app)
        openTopCard(app)
        XCTAssertTrue(app.buttons["photo.flatten"].waitForExistence(timeout: 3))
        pickEarlyFrame(app)
        XCTAssertTrue(waitForLabel(app.buttons["photo.flatten"], "Change & Flatten"))

        app.descendants(matching: .any)["photoPreview"].swipeLeft()
        XCTAssertTrue(app.buttons["Discard"].waitForExistence(timeout: 3), "A decision swipe asks first too")
        app.buttons["Discard"].tap()

        XCTAssertTrue(waitForTopCard(app, not: position))
        tapCenter(element(app, containing: "to clear"))
        XCTAssertTrue(app.descendants(matching: .any)["pendingTile"].waitForExistence(timeout: 3), "Binned, as swiped")
        XCTAssertFalse(app.descendants(matching: .any)["pile.flattenRow"].exists, "Nothing flattened")
    }

    @MainActor
    func testADecisionSwipeWithAnotherFramePickedCanSaveTheFlattenInstead() throws {
        let app = launch()
        let position = topCard(app)
        openTopCard(app)
        XCTAssertTrue(app.buttons["photo.flatten"].waitForExistence(timeout: 3))
        pickEarlyFrame(app)
        XCTAssertTrue(waitForLabel(app.buttons["photo.flatten"], "Change & Flatten"))

        app.descendants(matching: .any)["photoPreview"].swipeLeft()
        XCTAssertTrue(app.buttons["Save changes"].waitForExistence(timeout: 3))
        app.buttons["Save changes"].tap()

        XCTAssertTrue(waitForTopCard(app, not: position))
        tapCenter(element(app, containing: "to clear"))
        XCTAssertTrue(app.descendants(matching: .any)["pile.flattenRow"].waitForExistence(timeout: 3), "Kept and flattened")
        XCTAssertFalse(app.descendants(matching: .any)["pendingTile"].exists, "Not binned")
    }

    @MainActor
    func testChangeAndFlattenQueuesTheChosenFrame() throws {
        let app = launch()
        let position = topCard(app)
        openTopCard(app)
        let flatten = app.buttons["photo.flatten"]
        XCTAssertTrue(flatten.waitForExistence(timeout: 3))
        pickEarlyFrame(app)
        XCTAssertTrue(waitForLabel(flatten, "Change & Flatten"))

        flatten.tap()
        XCTAssertTrue(waitForTopCard(app, not: position), "Queued like Flatten, and the feed moves on")

        tapCenter(element(app, containing: "to clear"))
        let row = app.descendants(matching: .any)["pile.flattenRow"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(row.label.contains("new key photo"), "The row names the new key photo: \(row.label)")
        attachScreenshot(app, "flattens row with a chosen frame")
    }

    // MARK: Helpers

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-mockLibrary", "YES", "-resetProgress", "YES", "-hasSeenSwipeHint", "YES", "-resetTunables", "YES",
                               // The flatten toast stays up long enough for a slow runner to reach its Undo.
                               "-toastSeconds", "30",
                               // Unlocked: these test flattening, which free users may not have (ShippedDefaults.json).
                               "-unlocked", "YES",
        ]
        app.launch()
        return app
    }

    @MainActor
    private func openTopCard(_ app: XCUIApplication) {
        _ = topCard(app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(app.descendants(matching: .any)["photoPreview"].waitForExistence(timeout: 3), "The photo opens full screen")
    }

    /// Flattens the top card at its own key photo. The bar grows when the frame strip loads, moving Flatten
    /// up, so the tap waits for the strip first.
    @MainActor
    private func flattenTopCard(_ app: XCUIApplication) {
        let position = topCard(app)
        openTopCard(app)
        let flatten = app.buttons["photo.flatten"]
        XCTAssertTrue(flatten.waitForExistence(timeout: 3))
        XCTAssertTrue(waitForStill(app.descendants(matching: .any)["videoScrubber"]), "The frame strip shows")
        XCTAssertTrue(waitForStill(flatten))
        flatten.tap()
        XCTAssertTrue(waitForTopCard(app, not: position))
    }

    /// Taps the frame strip near its start, well before the key photo (1.25 s into the mock motion). The strip
    /// fades in once the motion has loaded.
    ///
    /// Even once hittable, the strip sometimes misses a synthesized tap: the tap reaches nothing in the app at
    /// all, and in one run three taps in a row missed. A held press that drags a little gives the strip's seek
    /// gesture a longer touch with movement. So the test tries a tap, then press-and-drags, at most four times
    /// in all, until the strip's value says a frame was picked. That waits on the strip taking the touch; it
    /// doesn't retry the test, and anything else that's wrong still fails.
    @MainActor
    private func pickEarlyFrame(_ app: XCUIApplication) {
        let strip = app.descendants(matching: .any)["videoScrubber"]
        XCTAssertTrue(waitForStill(strip), "The frame strip shows")
        let start = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.5))
        let end = strip.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
        for attempt in 0..<4 {
            if attempt == 0 {
                end.tap()
            } else {
                start.press(forDuration: 0.3, thenDragTo: end)
            }
            if waitForValue(strip, notEqual: "Key photo", timeout: 1) { return }
        }
        XCTFail("Touching the frame strip picks a frame")
    }

    /// Polls every 0.1 s for an element's accessibility value to be anything but `value`.
    @MainActor
    private func waitForValue(_ element: XCUIElement, notEqual value: String, timeout: TimeInterval) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            if element.exists, let current = element.value as? String, current != value { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.1))
        } while Date.now < deadline
        return false
    }

    @MainActor
    private func closeButton(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["photo.close"]
    }

    /// Polls every 0.1 s; `XCTNSPredicateExpectation` checks about once a second.
    @MainActor
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            if element.exists, element.label == label { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.1))
        } while Date.now < deadline
        return false
    }

    /// Waits until an element is hittable and two reads of its frame, 0.2 s apart, agree: it has finished
    /// appearing or moving, so a tap lands on it.
    @MainActor
    private func waitForStill(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        var last = CGRect.null
        repeat {
            if element.exists, element.isHittable {
                let frame = element.frame
                if frame == last { return true }
                last = frame
            }
            RunLoop.current.run(until: .now.addingTimeInterval(0.2))
        } while Date.now < deadline
        return false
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

    /// The debug `feed.currentCard` markers, each naming the top card. Normally there's one. After the viewer
    /// closes from under its "Save changes?" dialog, iOS 26 and later can keep a stale copy of the feed in the
    /// accessibility tree, frozen on the card it showed. So waits ask whether any marker matches, in one
    /// query that XCTest polls itself, rather than reading a single marker (or reading them all, which is a
    /// full snapshot each time and can stall testmanagerd).
    @MainActor
    private func cardMarkers(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "feed.currentCard")
    }

    /// Waits for the feed, then names its top card. At launch there's no stale copy yet.
    @MainActor
    private func topCard(_ app: XCUIApplication) -> String {
        let marker = cardMarkers(app).matching(NSPredicate(format: "label != %@", "none")).firstMatch
        XCTAssertTrue(marker.waitForExistence(timeout: 5), "The feed shows")
        return marker.label
    }

    @MainActor
    private func waitForTopCard(_ app: XCUIApplication, is id: String, timeout: TimeInterval = 3) -> Bool {
        cardMarkers(app).matching(NSPredicate(format: "label == %@", id)).firstMatch.waitForExistence(timeout: timeout)
    }

    /// A stale copy keeps the old id, so this waits for the live marker to name another card.
    @MainActor
    private func waitForTopCard(_ app: XCUIApplication, not id: String, timeout: TimeInterval = 3) -> Bool {
        cardMarkers(app).matching(NSPredicate(format: "label != %@", id)).firstMatch.waitForExistence(timeout: timeout)
    }

    @MainActor
    private func element(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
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
