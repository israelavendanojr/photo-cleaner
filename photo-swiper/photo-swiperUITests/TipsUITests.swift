import XCTest

/// First-time tips never block (JUN-168): with a tip up, the first swipe and the first button tap still go
/// through, and the tip goes. Every other UI test runs with `-tips NO`.
final class TipsUITests: BristleUITestCase {

    /// The similar-shots tip, on the first card.
    @MainActor
    private func launchWithTip() -> (XCUIApplication, String) {
        let app = launch("-startAt", "similar", "-tips", "YES", "-resetTips", "YES")
        let first = topCard(app)
        XCTAssertTrue(app.descendants(matching: .any)["tip.bubble"].waitForExistence(timeout: 6), "The similar shots tip shows")
        attachScreenshot(app, "similar shots tip")
        return (app, first)
    }

    @MainActor
    func testASwipeGoesThroughWithATipUp() throws {
        let (app, first) = launchWithTip()
        XCTAssertTrue(emptyPile(app).exists)

        drag(app, to: CGVector(dx: 0.02, dy: 0.5))

        XCTAssertTrue(waitForTopCard(app, not: first), "The swipe decided the card")
        XCTAssertFalse(emptyPile(app).exists, "It went to the pile")
    }

    @MainActor
    func testAButtonTapGoesThroughWithATipUp() throws {
        let (app, first) = launchWithTip()

        app.buttons["Keep"].tap()

        XCTAssertTrue(waitForTopCard(app, not: first), "Keep decided the card")
        XCTAssertTrue(app.descendants(matching: .any)["tip.bubble"].waitForNonExistence(timeout: 3), "And the tip went")
    }
}
