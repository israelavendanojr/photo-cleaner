import XCTest

/// The Share button on a video card (JUN-8): tapping it prepares the file, then opens iOS's share sheet,
/// and closing the sheet leaves the card where it was, undecided.
final class ShareUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
        MainActor.assumeIsolated { XCUIDevice.shared.orientation = .portrait }
    }

    @MainActor
    func testSharingAVideoOpensTheShareSheetAndDecidesNothing() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-mockLibrary", "YES", "-hasSeenSwipeHint", "YES", "-resetTunables", "YES", "-startAt", "video"]
        app.launch()
        let position = topCard(app)
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Video, ")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        attachScreenshot(app, "card")

        // The button is bottom-trailing on the card. VoiceOver reaches it as the card's "Share" action,
        // so it isn't an element of its own.
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.89, dy: 0.92)).tap()
        attachScreenshot(app, "preparing")

        // The system sheet loads its share targets before it shows, which on a busy simulator has taken over
        // 8 s, so this waits longer than most.
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 20), "The share sheet opens once the file is ready")
        attachScreenshot(app, "sheet")
        // The sheet attaches late while it loads its targets; that mustn't be taken for a refusal, which
        // deletes the file under the open sheet and shows this toast.
        let refused = app.staticTexts["Couldn't open the share sheet. Try again."]
        XCTAssertFalse(refused.waitForExistence(timeout: 2), "An opened sheet isn't reported as refused")

        closeShareSheet(app, sheet)
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "The sheet closes")
        XCTAssertEqual(cardMarker(app).label, position, "Sharing doesn't move the deck")
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "0 MB to clear")).firstMatch.exists,
                      "Nothing went to the pile")
    }

    // MARK: Helpers

    /// Closes iOS's share sheet the way its version allows: its Close button where it has one (iOS 18),
    /// otherwise by dragging it down from its top edge, as iOS 26 and later's half sheet has no button and a
    /// tap above it can land in the status bar.
    @MainActor
    private func closeShareSheet(_ app: XCUIApplication, _ sheet: XCUIElement) {
        let close = app.buttons.matching(NSPredicate(format: "label == %@ OR identifier == %@", "Close", "Close")).firstMatch
        if close.waitForExistence(timeout: 2), close.isHittable {
            close.tap()
            return
        }
        let top = sheet.frame.minY
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: sheet.frame.midX, dy: top + 12))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: app.frame.height - top)))
        if !sheet.waitForNonExistence(timeout: 2) {
            // Above the sheet, clear of the status bar.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
        }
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
    private func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
