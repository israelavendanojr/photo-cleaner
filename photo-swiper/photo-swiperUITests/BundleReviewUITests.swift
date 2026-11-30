import XCTest

/// Similar shots and screenshot batches: their cards, the one-by-one review, drafts, and full screen from
/// inside a review.
final class BundleReviewUITests: BristleUITestCase {

    @MainActor
    func testSimilarToggleThenDeleteButton() throws {
        let app = launch("-startAt", "similar")
        // The corner mark is its own button; the rest of the thumbnail opens the review.
        let shot = app.buttons["Shot 2"]
        XCTAssertTrue(shot.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Open shot 2"].exists)
        XCTAssertEqual(shot.value as? String, "Marked to clear")
        let similar = topCard(app)

        tapCenter(shot)
        XCTAssertEqual(shot.value as? String, "Keeping")
        XCTAssertFalse(element(app, containing: "of 6").exists, "Toggling doesn't open the review")

        app.buttons["Delete"].tap()

        XCTAssertTrue(waitForTopCard(app, not: similar))
        XCTAssertFalse(emptyPile(app).exists)
    }

    @MainActor
    func testSimilarHeroOpensReviewOnTheBestPick() throws {
        let app = launch("-startAt", "similar")
        let hero = similarHero(app)
        XCTAssertTrue(hero.waitForExistence(timeout: 5))
        attachScreenshot(app, "similar card")

        tapCenter(hero)

        XCTAssertTrue(element(app, containing: "Similar shots").waitForExistence(timeout: 3))
        XCTAssertTrue(element(app, containing: "1 of 6").exists)
        XCTAssertEqual(bestPickMarker(app).label, "best pick", "It opens on the best pick")
        XCTAssertFalse(element(app, containing: "Best pick.").exists, "No reason is read out")
        attachScreenshot(app, "similar review on best pick")
    }

    @MainActor
    func testSimilarThumbnailOpensReviewOnThatShot() throws {
        let app = launch("-startAt", "similar")
        let open = app.buttons["Open shot 3"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))

        tapCenter(open)

        XCTAssertTrue(element(app, containing: "1 of 6").waitForExistence(timeout: 3))
        XCTAssertTrue(waitForLabel(bestPickMarker(app), containing: "other", timeout: 3), "It opens on shot 3, not the best pick")
        // Shots 3 to 6, then it wraps to the best pick and shot 2.
        for _ in 0..<4 { tapAndWait(onScreen(app, "Keep")) }
        XCTAssertTrue(element(app, containing: "5 of 6").waitForExistence(timeout: 3))
        XCTAssertEqual(bestPickMarker(app).label, "best pick", "It wraps around to the best pick")
    }

    @MainActor
    func testFinishingSimilarReviewClearsOnlyDeletedShots() throws {
        let app = launch("-startAt", "similar")
        let position = topCard(app)
        let hero = similarHero(app)
        XCTAssertTrue(hero.waitForExistence(timeout: 5))
        tapCenter(hero)
        XCTAssertTrue(element(app, containing: "1 of 6").waitForExistence(timeout: 3))

        tapAndWait(onScreen(app, "Keep"))
        tapAndWait(onScreen(app, "Delete"))
        XCTAssertTrue(element(app, containing: "3 of 6").waitForExistence(timeout: 3))
        for _ in 0..<4 { tapAndWait(onScreen(app, "Keep")) }

        XCTAssertTrue(element(app, containing: "of 6").waitForNonExistence(timeout: 5), "The review closes")
        XCTAssertTrue(waitForTopCard(app, not: position), "The similar card leaves the feed")
        XCTAssertTrue(element(app, containing: "MB to clear").exists)
        XCTAssertFalse(emptyPile(app).exists, "The deleted shot joins the pile")
        attachScreenshot(app, "after similar review")

        tapCenter(onScreen(app, "Undo"))
        XCTAssertTrue(waitForTopCard(app, is: position))
        XCTAssertTrue(emptyPile(app).waitForExistence(timeout: 3), "Undo restores the whole set")
    }

    @MainActor
    func testClosingSimilarReviewEarlyKeepsADraft() throws {
        let app = launch("-startAt", "similar")
        let position = topCard(app)
        let hero = similarHero(app)
        XCTAssertTrue(hero.waitForExistence(timeout: 5))
        tapCenter(hero)
        XCTAssertTrue(element(app, containing: "1 of 6").waitForExistence(timeout: 3))

        tapAndWait(onScreen(app, "Delete"))
        tapAndWait(onScreen(app, "Keep"))
        XCTAssertTrue(element(app, containing: "3 of 6").waitForExistence(timeout: 3))
        tapCenter(onScreen(app, "Close"))

        XCTAssertTrue(element(app, containing: "of 6").waitForNonExistence(timeout: 3), "The review closes")
        XCTAssertTrue(waitForTopCard(app, is: position), "Closing early decides nothing")
        XCTAssertTrue(emptyPile(app).exists)
        XCTAssertEqual(hero.value as? String, "Marked to clear", "The card shows the draft's delete")
        XCTAssertEqual(app.buttons["Shot 2"].value as? String, "Keeping", "The card shows the draft's keep")
        XCTAssertEqual(app.buttons["Shot 3"].value as? String, "Marked to clear", "Unreached shots keep their mark")
        attachScreenshot(app, "card with draft")

        tapCenter(hero)
        XCTAssertTrue(element(app, containing: "3 of 6").waitForExistence(timeout: 3), "Reopening resumes")
    }

    @MainActor
    func testSimilarReviewPhotoOpensFullScreen() throws {
        let app = launch("-startAt", "similar")
        let hero = similarHero(app)
        XCTAssertTrue(hero.waitForExistence(timeout: 5))
        tapCenter(hero)
        XCTAssertTrue(waitForHittable(element(app, containing: "1 of 6")), "The review is up")

        let preview = app.descendants(matching: .any)["photoPreview"]
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 3), "Shots open full screen like the feed")
        attachScreenshot(app, "similar shot full screen")
        swipeDown(app)
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3), "Swiping down closes the preview")
        XCTAssertTrue(waitForHittable(element(app, containing: "1 of 6")), "Looking doesn't move the review")

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        drag(app, to: CGVector(dx: 0.02, dy: 0.5))
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3), "A decision closes the preview")
        XCTAssertTrue(element(app, containing: "2 of 6").waitForExistence(timeout: 3), "A full-screen swipe decides the shot")
        // The feed's counter is still at zero under the review; the review's own one counts the delete.
        let reviewCounter = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label ENDSWITH %@ AND NOT label BEGINSWITH %@", "MB to clear", "0 MB "))
        XCTAssertTrue(reviewCounter.firstMatch.waitForExistence(timeout: 2), "Delete in full screen counts toward clearing")
    }

    @MainActor
    func testBatchOneByOneClearsOnlyDeletedItems() throws {
        let app = launch("-startAt", "batch")
        let position = topCard(app)
        attachScreenshot(app, "batch card")

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(element(app, containing: "1 of 14").waitForExistence(timeout: 3))
        attachScreenshot(app, "drill-in")

        drag(app, to: CGVector(dx: 0.02, dy: 0.5))
        XCTAssertTrue(element(app, containing: "2 of 14").waitForExistence(timeout: 3))
        tapCenter(onScreen(app, "Undo"))
        XCTAssertTrue(element(app, containing: "1 of 14").waitForExistence(timeout: 3))

        for _ in 0..<3 { tapAndWait(onScreen(app, "Delete")) }
        attachScreenshot(app, "after three deletes")
        for _ in 0..<11 { tapAndWait(onScreen(app, "Keep")) }

        XCTAssertTrue(element(app, containing: "of 14").waitForNonExistence(timeout: 5), "The review closes")
        XCTAssertTrue(waitForTopCard(app, not: position), "The batch card is decided")
        XCTAssertFalse(emptyPile(app).exists, "Deleted items join the pile")
        attachScreenshot(app, "back in feed")

        tapCenter(onScreen(app, "Undo"))
        XCTAssertTrue(waitForTopCard(app, is: position))
        XCTAssertTrue(emptyPile(app).waitForExistence(timeout: 3), "Undo restores the whole batch")
    }

    @MainActor
    func testClosingBatchReviewEarlyChangesNothing() throws {
        let app = launch("-startAt", "batch")
        let position = topCard(app)

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(element(app, containing: "1 of 14").waitForExistence(timeout: 3))
        tapAndWait(onScreen(app, "Delete"))
        XCTAssertTrue(element(app, containing: "2 of 14").waitForExistence(timeout: 3))
        tapCenter(onScreen(app, "Close"))

        XCTAssertTrue(element(app, containing: "of 14").waitForNonExistence(timeout: 3), "The review closes")
        XCTAssertTrue(waitForTopCard(app, is: position))
        XCTAssertTrue(emptyPile(app).exists)
    }

    @MainActor
    func testBatchReviewPhotoOpensFullScreen() throws {
        let app = launch("-startAt", "batch")
        _ = topCard(app)

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(waitForHittable(element(app, containing: "1 of 14")), "The review is up")

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let preview = app.descendants(matching: .any)["photoPreview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 3), "Batch items open full screen like the feed")
        attachScreenshot(app, "batch item full screen")

        swipeDown(app)
        XCTAssertTrue(preview.waitForNonExistence(timeout: 3), "Swiping down closes the preview")
        XCTAssertTrue(element(app, containing: "1 of 14").exists, "Looking doesn't move the review")
        XCTAssertTrue(emptyPile(app).exists, "Looking decides nothing")
    }
}
