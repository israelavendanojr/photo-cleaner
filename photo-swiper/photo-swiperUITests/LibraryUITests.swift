import XCTest

/// The Library tab: Top Categories (JUN-88) and the 100% celebration.
final class LibraryUITests: BristleUITestCase {

    @MainActor
    func testATopCategoryFocusesTheFeed() throws {
        let app = launch("-unlocked", "YES", "-showLibrary", "YES")
        let first = topCategoryRows(app).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 8), "Top Categories shows")
        XCTAssertEqual(topCategoryRows(app).count, 3, "Three by default")
        XCTAssertFalse(app.descendants(matching: .any)["library.toClearTotal"].exists, "No total")
        attachScreenshot(app, "library top categories")

        let title = first.label
        first.tap()
        let pill = app.buttons["feed.filter"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5) && pill.isHittable, "Switches to the feed")
        XCTAssertFalse(pill.label.contains("everything"), "Focused on \(title)")
    }

    @MainActor
    func testWhileLockedOnlyTheFirstTopCategoryIsFree() throws {
        let app = launch("-unlocked", "NO", "-showLibrary", "YES")
        let rows = topCategoryRows(app)
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8), "Locked still shows the rows")
        rows.element(boundBy: 1).tap()
        let close = app.buttons["paywall.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "The second row asks to unlock")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3))

        rows.firstMatch.tap()
        XCTAssertTrue(app.buttons["feed.filter"].waitForExistence(timeout: 5), "The first row is free and opens the feed")
        XCTAssertFalse(close.exists)
    }

    @MainActor
    func testSimulatedCompleteShowsHundredPercentAndConfettiOnce() throws {
        let app = launch("-simulateComplete", "YES")
        let library = app.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        library.tap()
        let confetti = app.descendants(matching: .any)["library.confetti"]
        // The tab builds its snapshot first, which takes longer while the simulator is busy.
        XCTAssertTrue(confetti.waitForExistence(timeout: 5), "Confetti falls at 100%")
        XCTAssertTrue(element(app, containing: "100%").exists)
        XCTAssertTrue(element(app, containing: "17,820 of 17,820 photos reviewed").exists)
        XCTAssertTrue(confetti.waitForNonExistence(timeout: 6), "Gone after a moment")

        app.buttons["Feed"].tap()
        library.tap()
        XCTAssertFalse(confetti.waitForExistence(timeout: 1.5), "Only once per 100%")
    }

    /// Before the first cleanup the hero is the usual one at zero, not an empty state (JUN-130).
    @MainActor
    func testTheHeroReadsZeroBeforeAnythingIsCleared() throws {
        let app = launch("-resetProgress", "YES")
        let library = app.buttons["Library"]
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        library.tap()
        let cleared = app.descendants(matching: .any)["library.cleared"]
        XCTAssertTrue(cleared.waitForExistence(timeout: 5), "The hero shows with nothing cleared")
        XCTAssertEqual(cleared.label, "0 MB cleared", "No weekly line while neither week cleared anything")
        XCTAssertTrue(app.descendants(matching: .any)["library.reviewed"].exists, "The share reviewed stays")
        XCTAssertFalse(element(app, containing: "Nothing cleared yet").exists)
        XCTAssertFalse(app.buttons["library.startReviewing"].exists)
        attachScreenshot(app, "hero at zero, empty bin")

        // A card in the bin isn't cleared yet: the hero still reads zero.
        app.buttons["Feed"].tap()
        let card = topCard(app)
        let delete = onScreen(app, "Delete")
        XCTAssertTrue(waitForHittable(delete))
        tapAndWait(delete)
        XCTAssertTrue(waitForTopCard(app, not: card, timeout: 5))
        XCTAssertFalse(emptyPile(app).exists, "The card is in the bin")
        library.tap()
        XCTAssertTrue(cleared.waitForExistence(timeout: 5))
        XCTAssertEqual(cleared.label, "0 MB cleared", "The bin isn't counted as cleared")
        attachScreenshot(app, "hero at zero, bin with a card")
    }
}
