import XCTest

/// The full-screen photo and video viewers: opening, playing, zooming and closing decide nothing; swipes there
/// decide like on the card.
final class PreviewUITests: BristleUITestCase {

    @MainActor
    func testVideoPreviewPlaysScrubsAndClosesWithoutDeciding() throws {
        let app = launch("-startAt", "video")
        XCTAssertTrue(element(app, containing: "Video, ").waitForExistence(timeout: 5))
        let position = topCard(app)

        // The play button sits in the middle of the card.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let scrubber = app.descendants(matching: .any)["videoScrubber"]
        XCTAssertTrue(scrubber.waitForExistence(timeout: 3))
        let pause = onScreen(app, "Pause")
        XCTAssertTrue(pause.waitForExistence(timeout: 5), "Playback starts on open")
        attachScreenshot(app, "playing")

        tapCenter(pause)
        XCTAssertTrue(onScreen(app, "Play").waitForExistence(timeout: 2))

        let before = scrubber.value as? String
        scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: scrubber.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5)))
        XCTAssertNotEqual(scrubber.value as? String, before, "Dragging the timeline seeks")
        attachScreenshot(app, "scrubbed")

        tapCenter(onScreen(app, "Close"))
        XCTAssertTrue(scrubber.waitForNonExistence(timeout: 3), "The preview closes")
        XCTAssertTrue(waitForTopCard(app, is: position), "Watching doesn't move the feed")
        XCTAssertTrue(emptyPile(app).exists, "Watching decides nothing")

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(scrubber.waitForExistence(timeout: 3))
        swipeDown(app)
        XCTAssertTrue(scrubber.waitForNonExistence(timeout: 3), "Swiping down closes the preview")
        XCTAssertTrue(waitForTopCard(app, is: position), "Swiping out doesn't move the feed")
        XCTAssertTrue(emptyPile(app).exists, "Swiping out decides nothing")
    }

    @MainActor
    func testPhotoPreviewOpensZoomsAndClosesWithoutDeciding() throws {
        let app = launch()
        let position = topCard(app)

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let preview = app.descendants(matching: .any)["photoPreview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        attachScreenshot(app, "fit")

        // On the photo itself. `preview.doubleTap()` lets XCUITest pick a hittable point of the element, which
        // on a Live Photo is the start of the frame strip, where a double tap picks the first frame.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).doubleTap()
        XCTAssertTrue(waitForHittable(onScreen(app, "Close")))
        attachScreenshot(app, "zoomed")

        tapCenter(onScreen(app, "Close"))
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3), "The preview closes")
        XCTAssertTrue(waitForTopCard(app, is: position), "Looking doesn't move the feed")
        XCTAssertTrue(emptyPile(app).exists, "Looking decides nothing")

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        swipeDown(app)
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3), "Swiping down closes the preview")
        XCTAssertTrue(waitForTopCard(app, is: position), "Swiping out doesn't move the feed")
        XCTAssertTrue(emptyPile(app).exists, "Swiping out decides nothing")
    }

    @MainActor
    func testPhotoPreviewSwipesDecide() throws {
        let app = launch()
        let position = topCard(app)
        let preview = app.descendants(matching: .any)["photoPreview"]

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        drag(app, to: CGVector(dx: 0.02, dy: 0.5))
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3), "A decision closes the preview")
        XCTAssertTrue(waitForTopCard(app, not: position), "The card leaves the deck")
        XCTAssertFalse(emptyPile(app).exists, "Delete in full screen adds to the pile")

        app.buttons["Undo"].tap()
        XCTAssertTrue(waitForTopCard(app, is: position))
        XCTAssertTrue(emptyPile(app).waitForExistence(timeout: 3), "Undo restores a full-screen decision")
        XCTAssertTrue(waitForHittable(onScreen(app, "View full screen")), "The card is back in place")

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        drag(app, to: CGVector(dx: 0.5, dy: 0.1))
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3))
        XCTAssertTrue(waitForTopCard(app, not: position), "Swiping up is Later, not close")
        XCTAssertTrue(emptyPile(app).exists, "Later never adds to the pile")
    }

    /// A slow drag the way a finger does it: a short one springs back and decides nothing, a
    /// long one held past the threshold still decides on release.
    @MainActor
    func testPhotoPreviewSlowSwipeTracksFinger() throws {
        let app = launch()
        let position = topCard(app)
        let preview = app.descendants(matching: .any)["photoPreview"]

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        slowDrag(app, to: CGVector(dx: 0.4, dy: 0.5))
        XCTAssertTrue(stays(for: 1) { preview.exists }, "A short drag springs back")
        XCTAssertTrue(waitForTopCard(app, is: position))

        slowDrag(app, to: CGVector(dx: 0.12, dy: 0.5))
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3), "Held past the threshold, it decides")
        XCTAssertFalse(emptyPile(app).exists, "Delete in full screen adds to the pile")
    }

    @MainActor
    func testVideoPreviewSwipeRightKeeps() throws {
        let app = launch("-startAt", "video")
        XCTAssertTrue(element(app, containing: "Video, ").waitForExistence(timeout: 5))
        let position = topCard(app)

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let scrubber = app.descendants(matching: .any)["videoScrubber"]
        XCTAssertTrue(scrubber.waitForExistence(timeout: 3))
        slowDrag(app, to: CGVector(dx: 0.88, dy: 0.5))
        XCTAssertTrue(scrubber.waitForNonExistence(timeout: 3), "A decision closes the preview")
        XCTAssertTrue(waitForTopCard(app, not: position), "The card leaves the deck")
        XCTAssertTrue(emptyPile(app).exists, "Keep never adds to the pile")
    }
}
