import XCTest

/// The swipe wall and the paywall: refusing a swipe out of swipes, the plans and their wording, unlocking,
/// restoring and the legal links.
final class PaywallUITests: BristleUITestCase {

    @MainActor
    func testOutOfSwipesRefusesThenNotNowKeepsTheDeck() throws {
        let app = launch("-swipesLeft", "1", "-unlocked", "NO")
        let keep = onScreen(app, "Keep")
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["feed.swipesLeft"].exists, "No swipes-left pill (JUN-87); the wall says it")
        let first = topCard(app)
        tapAndWait(keep)
        XCTAssertTrue(waitForTopCard(app, not: first))
        let second = cardMarker(app).label

        tapCenter(onScreen(app, "Keep"))
        let unlock = app.buttons["paywall.unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 5), "The swipe is refused and the wall opens")
        XCTAssertEqual(app.staticTexts["paywall.title"].label, "Clear without limits.")
        XCTAssertTrue(element(app, containing: "Premium features").exists, "The features locked on free come first (JUN-154)")
        XCTAssertTrue(element(app, containing: "Unlimited swipes").exists)
        XCTAssertTrue(element(app, containing: "No pile limit").exists)
        XCTAssertEqual(unlock.label, "Unlock for $9.99, one-time purchase", "The one-time plan is chosen to start")
        XCTAssertTrue(app.buttons["paywall.plan.once"].label.contains("Best value. Costs less than 2 months of Monthly."), "Once is tagged as the better deal (JUN-155)")
        XCTAssertFalse(app.buttons["paywall.plan.monthly"].label.contains("Best value"), "Only Once carries the tag")
        let restoreFrame = app.buttons["paywall.restore"].frame
        XCTAssertEqual(app.staticTexts["paywall.billingNote"].label, "One-time purchase. No renewals.")
        // Choosing the other plan changes the button and how it says it's billed.
        app.buttons["paywall.plan.monthly"].tap()
        XCTAssertEqual(unlock.label, "Subscribe for $6.99 a month, renews monthly until cancelled")
        XCTAssertTrue(app.staticTexts["paywall.billingNote"].label.contains("$6.99 per month, renewing automatically"), "The subscription's terms sit under the button")
        _ = stays(for: 0.8) { unlock.exists }
        XCTAssertEqual(app.buttons["paywall.restore"].frame, restoreFrame, "Switching plans doesn't move the footer (JUN-154)")
        attachScreenshot(app, "swipe wall, monthly")
        app.buttons["paywall.plan.once"].tap()
        XCTAssertEqual(unlock.label, "Unlock for $9.99, one-time purchase")
        attachScreenshot(app, "swipe wall")

        app.buttons["paywall.close"].tap()
        XCTAssertTrue(unlock.waitForNonExistence(timeout: 3))
        XCTAssertEqual(cardMarker(app).label, second, "Nothing was committed; the deck stays")
        XCTAssertFalse(element(app, containing: "+10 in").exists, "No countdown in the feed")

        tapCenter(onScreen(app, "Delete"))
        XCTAssertTrue(unlock.waitForExistence(timeout: 5), "The next swipe asks again")
    }

    @MainActor
    func testUnlockFromTheWallLetsTheCardThrough() throws {
        let app = launch("-startAt", "outOfSwipes", "-unlocked", "NO")
        let unlock = app.buttons["paywall.unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 5))
        unlock.tap()
        XCTAssertTrue(unlock.waitForNonExistence(timeout: 8), "The sheet closes")
        let before = topCard(app)
        tapAndWait(onScreen(app, "Keep"))
        XCTAssertTrue(waitForTopCard(app, not: before), "The card goes straight through")
    }

    @MainActor
    func testFailedRestoreShowsInlineMessage() throws {
        let app = launch("-startAt", "outOfSwipes", "-unlocked", "NO", "-restoreFails", "YES")
        let restore = app.buttons["paywall.restore"]
        XCTAssertTrue(restore.waitForExistence(timeout: 5))
        restore.tap()
        XCTAssertTrue(app.staticTexts["paywall.message"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["paywall.unlock"].exists, "Still on the wall, no alert")
        attachScreenshot(app, "restore failed")
    }

    @MainActor
    func testWallShowsLegalLinks() throws {
        let app = launch("-startAt", "outOfSwipes", "-unlocked", "NO")
        XCTAssertTrue(app.buttons["paywall.unlock"].waitForExistence(timeout: 5))
        let terms = app.buttons["legal.terms"]
        XCTAssertTrue(terms.exists, "Terms sits under the unlock")
        XCTAssertEqual(terms.label, "Terms of use")
        XCTAssertEqual(app.buttons["legal.privacy"].label, "Privacy policy")
    }

    /// At accessibility sizes the cards stack, and Once's tag grows: the room kept for it holds, so it
    /// covers neither the plan's name nor the benefit above (JUN-155). Checked by the screenshot.
    @MainActor
    func testPlanCardsKeepRoomForTheTagAtLargeText() throws {
        let app = launch("-startAt", "outOfSwipes", "-unlocked", "NO",
                         "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL")
        let once = app.buttons["paywall.plan.once"]
        XCTAssertTrue(once.waitForExistence(timeout: 5))
        XCTAssertTrue(once.label.contains("Best value"))
        // Scroll the top of Once's card, where the tag sits, to about a third of the way down.
        // The scroll area is short at this size, so it takes a few short drags.
        let target = app.frame.height * 0.2
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        for _ in 0..<6 where abs(once.frame.minY - target) > 40 {
            let step = max(-app.frame.height * 0.3, min(app.frame.height * 0.3, target - once.frame.minY))
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: step)))
            _ = stays(for: 0.5) { once.exists }
        }
        _ = stays(for: 0.8) { once.exists }
        attachScreenshot(app, "plans at large text")
    }
}
