import XCTest

/// The feed's filter and sort pills (JUN-87, JUN-125): their menus, focusing and sorting, and the paywall while
/// they're locked.
final class FeedControlsUITests: BristleUITestCase {

    @MainActor
    func testTheFilterPillOpensTheMenuAndFocusesTheFeed() throws {
        let app = launch("-unlocked", "YES")
        let pill = app.buttons["feed.filter"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        XCTAssertEqual(pill.label, "Showing everything")
        let photoOnTop = topCard(app)
        attachScreenshot(app, "feed top bar, unlocked")

        pill.tap()
        let menu = app.descendants(matching: .any)["feed.filter.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 3), "The menu opens")
        XCTAssertTrue(app.buttons["feed.filter.option.everything"].isSelected, "Everything is checked")
        XCTAssertFalse(app.buttons["feed.filter.option.video"].exists, "Large videos isn't offered: Videos covers it")
        XCTAssertTrue(app.buttons["feed.filter.option.recentlyAdded"].exists, "Recently added is offered")
        attachScreenshot(app, "filter menu open")

        app.buttons["feed.filter.option.allVideos"].tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 3), "Choosing closes it")
        XCTAssertTrue(waitForLabel(pill, containing: "videos", timeout: 3), "The pill names the focus")
        XCTAssertTrue(waitForTopCard(app, not: photoOnTop, timeout: 5), "The photo on top gives way to a video (JUN-78)")
        let videoOnTop = topCard(app)
        attachScreenshot(app, "focused on videos")

        pill.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        app.buttons["feed.filter.option.recentlyAdded"].tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 3))
        XCTAssertTrue(waitForLabel(pill, containing: "recently added", timeout: 3), "The pill names the focus")
        // The mock's first video is one of its recent cards, so it fits and stays (JUN-78).
        XCTAssertTrue(waitForTopCard(app, is: videoOnTop, timeout: 5), "A recent card on top stays")
        attachScreenshot(app, "focused on recently added")

        pill.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        app.buttons["feed.filter.option.everything"].tap()
        XCTAssertTrue(waitForLabel(pill, containing: "everything", timeout: 3), "Everything is always a way back")
    }

    @MainActor
    func testATapOutsideClosesTheFilterMenuWithoutSwiping() throws {
        let app = launch("-unlocked", "YES")
        let pill = app.buttons["feed.filter"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        let top = topCard(app)
        pill.tap()
        let menu = app.descendants(matching: .any)["feed.filter.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 3))

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.85)).tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 3), "A tap outside closes it")
        XCTAssertEqual(topCard(app), top, "And swipes nothing")
    }

    /// A free user focused from the Library can always get back to Everything, though the filter is locked.
    @MainActor
    func testALockedFilterStillLetsAFocusedFeedBackToEverything() throws {
        let app = launch("-unlocked", "NO", "-showLibrary", "YES")
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "library.row.")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        let pill = app.buttons["feed.filter"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5))

        pill.tap()
        let menu = app.descendants(matching: .any)["feed.filter.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 3), "Focused, the menu opens, not the paywall")
        attachScreenshot(app, "filter menu, locked and focused")
        // Documents is never one of the mock library's top three, so it's always a different focus.
        app.buttons["feed.filter.option.documents"].tap()
        let close = app.buttons["paywall.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "Another focus asks to unlock")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3))

        pill.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 3))
        app.buttons["feed.filter.option.everything"].tap()
        XCTAssertTrue(waitForLabel(pill, containing: "everything", timeout: 3), "Everything always works")
        XCTAssertFalse(close.exists)
    }

    @MainActor
    func testALockedFilterPillOpensThePaywall() throws {
        let app = launch("-unlocked", "NO")
        let pill = app.buttons["feed.filter"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "Locked still shows the pill")
        attachScreenshot(app, "feed top bar, locked")
        pill.tap()
        XCTAssertTrue(app.buttons["paywall.close"].waitForExistence(timeout: 5), "The paywall, not the menu")
        XCTAssertFalse(app.descendants(matching: .any)["feed.filter.menu"].exists)
        app.buttons["paywall.close"].tap()
        XCTAssertTrue(pill.waitForExistence(timeout: 3))
    }

    @MainActor
    func testTheSortPillOpensTheMenuAndSortsTheFeed() throws {
        let app = launch("-unlocked", "YES")
        let pill = app.buttons["feed.sort"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        XCTAssertEqual(pill.label, "Sorted by recommended")
        XCTAssertTrue(app.buttons["feed.filter"].exists, "Beside the filter pill")

        pill.tap()
        let menu = app.descendants(matching: .any)["feed.sort.menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 3), "The menu opens")
        XCTAssertTrue(app.buttons["feed.sort.option.recommended"].isSelected, "Recommended is checked")
        XCTAssertFalse(app.descendants(matching: .any)["feed.filter.menu"].exists, "One menu at a time")
        attachScreenshot(app, "sort menu open")

        app.buttons["feed.sort.option.oldest"].tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 3), "Choosing closes it")
        XCTAssertTrue(waitForLabel(pill, containing: "oldest", timeout: 3), "The pill names the sort")
        attachScreenshot(app, "sorted oldest first")
    }

    @MainActor
    func testALockedSortPillOpensThePaywall() throws {
        let app = launch("-unlocked", "NO")
        let pill = app.buttons["feed.sort"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "Locked still shows the pill")
        pill.tap()
        XCTAssertTrue(app.buttons["paywall.close"].waitForExistence(timeout: 5), "The paywall, not the menu")
        XCTAssertFalse(app.descendants(matching: .any)["feed.sort.menu"].exists)
    }
}
