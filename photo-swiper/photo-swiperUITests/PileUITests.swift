import XCTest

/// The pile: deleting from it, keeping what was unmarked, the free pile limit, and what follows a delete.
final class PileUITests: BristleUITestCase {

    @MainActor
    func testPendingPileDeletesByDefaultAndKeepsUnmarked() throws {
        let app = launch()
        for _ in 1...3 {
            let card = topCard(app)
            drag(app, to: CGVector(dx: 0.02, dy: 0.5))
            XCTAssertTrue(waitForTopCard(app, not: card))
        }
        let fourth = cardMarker(app).label

        tapCenter(element(app, containing: "to clear"))
        let tiles = app.descendants(matching: .any).matching(identifier: "pendingTile")
        XCTAssertTrue(tiles.firstMatch.waitForExistence(timeout: 3), "The pile shows the deleted photos")
        XCTAssertEqual(tiles.count, 3)
        let bin = app.buttons["binButton"]
        let keep = app.buttons["keepButton"]
        XCTAssertTrue(bin.waitForExistence(timeout: 3))
        XCTAssertTrue(bin.label.hasPrefix("Delete 3"), "Everything starts marked to delete")
        XCTAssertFalse(keep.exists, "Nothing to keep yet")

        tiles.element(boundBy: 0).tap()
        XCTAssertTrue(keep.waitForExistence(timeout: 3), "Unmarking offers to keep it")
        XCTAssertEqual(keep.label, "Keep 1")
        XCTAssertTrue(bin.label.hasPrefix("Delete 2"))
        attachScreenshot(app, "keep and delete")

        keep.tap()
        XCTAssertTrue(keep.waitForNonExistence(timeout: 3))
        XCTAssertEqual(tiles.count, 2, "Kept photos leave the pile")

        bin.tap()
        let confirm = app.alerts.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 3))
        confirm.tap()

        let freed = element(app, containing: "they stay in Recently Deleted for 30 days")
        XCTAssertTrue(freed.waitForExistence(timeout: 3), "The pile says what was freed")
        XCTAssertTrue(freed.label.hasPrefix("Freed "))
        attachScreenshot(app, "freed")
        XCTAssertTrue(bin.waitForNonExistence(timeout: 4), "Then it closes by itself")

        // Mocks start locked, so the unlock is offered once the pile has closed.
        let notNow = app.buttons["paywall.close"]
        XCTAssertTrue(notNow.waitForExistence(timeout: 4))
        notNow.tap()
        XCTAssertTrue(notNow.waitForNonExistence(timeout: 3))

        XCTAssertTrue(emptyPile(app).waitForExistence(timeout: 3))
        XCTAssertEqual(cardMarker(app).label, fourth, "The pile doesn't move the feed")
    }

    @MainActor
    func testAFullPileOffersNoUnlock() throws {
        // The first video is 1.2 GB: bigger than the whole free bin, so it only fits an empty pile.
        let app = launch("-startAt", "video", "-unlocked", "NO", "-freeBinMB", "1000")
        let video = topCard(app)
        drag(app, to: CGVector(dx: 0.02, dy: 0.5))
        XCTAssertTrue(waitForTopCard(app, not: video), "An empty pile takes it")
        XCTAssertTrue(element(app, containing: "of 1 GB").waitForExistence(timeout: 3), "The counter shows the limit")

        let next = topCard(app)
        drag(app, to: CGVector(dx: 0.02, dy: 0.5))
        let alert = app.alerts["Your pile is full"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3))
        XCTAssertTrue(alert.buttons["Review pile"].exists)
        XCTAssertFalse(alert.buttons["Unlock"].exists, "Free users clear the pile; the pitch comes after the delete")
        attachScreenshot(app, "pile full")
        alert.buttons["Not now"].tap()
        XCTAssertEqual(topCard(app), next, "Nothing was decided")
    }

    @MainActor
    func testFreeDeleteOffersTheUnlockAfterThePileCloses() throws {
        let app = launch("-startAt", "pending", "-showPile", "YES", "-unlocked", "NO", "-freeBinMB", "1000")
        let limit = app.descendants(matching: .any)["pile.limit"]
        XCTAssertTrue(limit.waitForExistence(timeout: 5), "Free users see how full the pile is")
        XCTAssertTrue(limit.label.contains("of 1 GB"), "The free pile is capped by storage")
        deleteAllInPile(app)

        let unlock = app.buttons["paywall.unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 5), "The unlock is offered after the delete")
        XCTAssertEqual(app.staticTexts["paywall.title"].label, "Clear without limits.", "The same paywall as everywhere")
        attachScreenshot(app, "unlock after delete")

        app.buttons["paywall.close"].tap()
        XCTAssertTrue(unlock.waitForNonExistence(timeout: 3))
        XCTAssertTrue(emptyPile(app).waitForExistence(timeout: 3))
    }

    @MainActor
    func testUnlockedDeleteOffersNothing() throws {
        let app = launch("-startAt", "pending", "-showPile", "YES", "-unlocked", "YES")
        XCTAssertTrue(app.buttons["binButton"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["pile.limit"].exists, "No limit once unlocked")
        deleteAllInPile(app)

        // The pile closes once the deletes are done. The mock's pending trim stays in the bin, and
        // unlocked the counter shows the whole bin, so it doesn't read 0 MB.
        XCTAssertTrue(app.descendants(matching: .any)["pile.freed"].waitForNonExistence(timeout: 5), "The pile closes")
        XCTAssertFalse(app.buttons["paywall.unlock"].waitForExistence(timeout: 2))
    }
}
