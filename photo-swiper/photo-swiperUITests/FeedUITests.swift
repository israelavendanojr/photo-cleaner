import XCTest

/// Swiping the deck: the gestures, what each direction does, undo, card labels, and the endless deck across
/// pages and relaunches.
final class FeedUITests: BristleUITestCase {

    @MainActor
    func testSwipeLeftAddsToPileAndUndoRestores() throws {
        let app = launch()
        let first = topCard(app)
        XCTAssertTrue(emptyPile(app).exists)

        drag(app, to: CGVector(dx: 0.02, dy: 0.5))

        XCTAssertTrue(waitForTopCard(app, not: first))
        XCTAssertFalse(emptyPile(app).exists, "Delete should add to the pile")

        app.buttons["Undo"].tap()

        XCTAssertTrue(waitForTopCard(app, is: first))
        XCTAssertTrue(emptyPile(app).waitForExistence(timeout: 3))
    }

    /// JUN-198: caught up on everything, a fresh pass is offered, and confirming it deals a deck.
    @MainActor
    func testCaughtUpOffersAFreshPassThatDealsADeck() throws {
        let app = launch("-startAt", "caughtUp")
        let link = app.buttons["caughtUp.freshPass"]
        XCTAssertTrue(link.waitForExistence(timeout: 5))
        attachScreenshot(app, "caught up with fresh pass")
        link.tap()
        let alert = app.alerts["Start a fresh pass?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        alert.buttons["Start fresh"].firstMatch.tap()
        XCTAssertTrue(cardMarker(app).waitForExistence(timeout: 8), "A new deck is dealt")
        XCTAssertTrue(link.waitForNonExistence(timeout: 3), "The caught-up screen gives way")
    }

    @MainActor
    func testShortDragSnapsBack() throws {
        let app = launch()
        let first = topCard(app)

        drag(app, to: CGVector(dx: 0.4, dy: 0.5), hold: 0.4)

        XCTAssertTrue(stays(for: 1) { cardMarker(app).label == first }, "A short drag must not commit")
    }

    @MainActor
    func testSwipeUpIsLaterAndRightIsKeep() throws {
        let app = launch()
        let first = topCard(app)

        drag(app, to: CGVector(dx: 0.5, dy: 0.1))
        XCTAssertTrue(waitForTopCard(app, not: first))
        let second = cardMarker(app).label

        drag(app, to: CGVector(dx: 0.98, dy: 0.5))
        XCTAssertTrue(waitForTopCard(app, not: second))

        XCTAssertTrue(emptyPile(app).exists, "Later and Keep never add to the pile")
    }

    @MainActor
    func testFlaggedPhotoCardShowsNoFlag() throws {
        let app = launch("-startAt", "similar")
        XCTAssertTrue(similarHero(app).waitForExistence(timeout: 5))
        // Card 12, a blurry photo (see MockDeckTests), is six keeps past the similar card.
        for _ in 0..<6 {
            let card = topCard(app)
            // Right after launch the button can be on screen before it takes taps; a missed Keep isn't retried,
            // since a second one could decide twice.
            let keep = onScreen(app, "Keep")
            XCTAssertTrue(waitForHittable(keep))
            tapAndWait(keep)
            XCTAssertTrue(waitForTopCard(app, not: card, timeout: 5))
        }
        XCTAssertTrue(waitForTopCard(app, containing: "s1-i30"), "On the blurry photo")
        XCTAssertFalse(element(app, containing: "Possibly blurry").exists)
        XCTAssertFalse(element(app, containing: "Best pick").exists)
        XCTAssertTrue(element(app, containing: "Photo, ").exists, "Date, place and size stay")
        attachScreenshot(app, "flagged photo card")
    }

    @MainActor
    func testSimilarCardHeadlinesTheCount() throws {
        let app = launch("-startAt", "similar")
        XCTAssertTrue(similarHero(app).waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, containing: "6 similar shots").exists)
        XCTAssertTrue(element(app, containing: "The other five can go.").exists)
        XCTAssertFalse(element(app, containing: "Sharpest of the set").exists, "The pick's reason isn't shown")
        XCTAssertEqual(similarHero(app).label, "Best pick")
    }

    @MainActor
    func testBatchCardHasNoKindChip() throws {
        let app = launch("-startAt", "batch")
        let title = element(app, containing: "14 screenshots from last week")
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(title.label.hasPrefix("14 screenshots from last week"), "The title leads, with no chip before it")
    }

    @MainActor
    func testVideoCardShowsJustTheDuration() throws {
        let app = launch("-startAt", "video")
        XCTAssertTrue(element(app, containing: "Video, 4:12").waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, containing: "Video ·").exists)
    }

    @MainActor
    func testSwipingPastTheFirstPageKeepsGoing() throws {
        let app = launch("-unlocked", "YES")
        let first = topCard(app)
        XCTAssertTrue(first.contains("s1-"), "The deck opens on the first page")

        // Past the first page's last card, with time for each fly-out.
        for _ in 0..<22 { tapAndWait(onScreen(app, "Keep")) }

        XCTAssertTrue(waitForTopCard(app, containing: "s2-"), "The next page carries straight on")
        XCTAssertFalse(element(app, containing: "All caught up").exists)
        XCTAssertTrue(app.buttons["Undo"].isEnabled, "Still the same feed: the last swipe can be undone")
        attachScreenshot(app, "second page")
    }

    @MainActor
    func testRelaunchResumesOnTheSameCard() throws {
        var app = launch("-mockProgress", "YES", "-resetProgress", "YES")
        _ = topCard(app)
        for direction in [CGVector(dx: 0.02, dy: 0.5), CGVector(dx: 0.98, dy: 0.5), CGVector(dx: 0.02, dy: 0.5)] {
            let card = cardMarker(app).label
            drag(app, to: direction)
            XCTAssertTrue(waitForTopCard(app, not: card))
        }
        // No wait before quitting: every decision is saved before the card moves on (write-through).
        let resumed = cardMarker(app).label
        let pile = element(app, containing: "to clear").label
        app.terminate()

        app = launch("-mockProgress", "YES")
        XCTAssertTrue(waitForTopCard(app, is: resumed, timeout: 8), "Relaunching lands on the card left off at")
        XCTAssertEqual(element(app, containing: "to clear").label, pile, "The pile comes back too")
    }
}
