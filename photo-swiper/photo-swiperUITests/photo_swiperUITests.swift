//
//  photo_swiperUITests.swift
//  photo-swiperUITests
//
//  Created by Israel Avendano Jr. on 10/7/26.
//

import XCTest

/// Drives the real swipe gesture and buttons against the mock deck. The deck has no position to
/// read, so tests follow the top card through the debug `feed.currentCard` marker instead.
final class photo_swiperUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
        // Drags and taps use portrait coordinates; a simulator left rotated breaks them.
        // XCTest runs setUp on the main thread.
        MainActor.assumeIsolated { XCUIDevice.shared.orientation = .portrait }
    }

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

    @MainActor
    func testOnboardingLeadsToFeed() throws {
        let app = launch("-startAt", "onboarding")
        XCTAssertTrue(element(app, containing: "Lighten your library.").waitForExistence(timeout: 5))
        attachScreenshot(app, "welcome")

        app.buttons["onboarding.welcome.continue"].tap()
        let allow = app.buttons["onboarding.access.continue"]
        XCTAssertTrue(allow.waitForExistence(timeout: 3))
        XCTAssertEqual(allow.label, "Continue", "App Review rejects pre-permission buttons that say Allow")
        XCTAssertTrue(element(app, containing: "One permission").exists)
        XCTAssertTrue(waitForHittable(allow))
        attachScreenshot(app, "photo access")

        allow.tap()
        // Reminders only show while the simulator hasn't been asked about notifications yet.
        let skipReminders = app.buttons["onboarding.notifications.skip"]
        if skipReminders.waitForExistence(timeout: 4) {
            XCTAssertTrue(waitForHittable(skipReminders))
            attachScreenshot(app, "reminders")
            skipReminders.tap()
        }
        // Mocks start locked, so the offer always shows.
        let continueFree = app.buttons["onboarding.upsell.close"]
        XCTAssertTrue(continueFree.waitForExistence(timeout: 4), "The unlock offer comes last")
        XCTAssertFalse(allow.exists)
        XCTAssertTrue(waitForHittable(continueFree))
        attachScreenshot(app, "upsell")
        continueFree.tap()
        XCTAssertTrue(waitForTopCard(app, not: "none", timeout: 8), "Continuing for free opens the feed")
    }

    @MainActor
    func testOnboardingSwipesBothWaysThroughPagesAlreadySeen() throws {
        let app = launch("-startAt", "onboarding")
        let welcome = app.buttons["onboarding.welcome.continue"]
        let access = app.buttons["onboarding.access.continue"]
        let skipReminders = app.buttons["onboarding.notifications.skip"]
        let close = app.buttons["onboarding.upsell.close"]
        let progress = app.descendants(matching: .any)["onboarding.progress"]

        welcome.tap()
        XCTAssertTrue(access.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 2 of 4")
        // Not yet allowed, so a swipe can't go on past it.
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { access.isHittable }, "Access needs the button")

        access.tap()
        XCTAssertTrue(skipReminders.waitForExistence(timeout: 4), "The mock hasn't been asked about notifications")
        skipReminders.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 4))
        XCTAssertEqual(progress.label, "Step 4 of 4")
        XCTAssertTrue(waitForHittable(close))
        attachScreenshot(app, "upsell")
        // Nothing after the offer to swipe to.
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { close.isHittable })

        // Back by the button, then by swiping from mid-screen.
        app.buttons["onboarding.back"].tap()
        XCTAssertTrue(skipReminders.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 3 of 4")
        swipe(app, forward: false)
        XCTAssertTrue(access.waitForExistence(timeout: 3))
        XCTAssertTrue(waitForHittable(access), "Seen again, the primer just continues")
        attachScreenshot(app, "photo access again")
        swipe(app, forward: false)
        XCTAssertTrue(welcome.waitForExistence(timeout: 3))

        // Forward again by swiping, through the pages already reached, without a second prompt.
        swipe(app, forward: true)
        XCTAssertTrue(access.waitForExistence(timeout: 3))
        swipe(app, forward: true)
        XCTAssertTrue(skipReminders.waitForExistence(timeout: 3))
        swipe(app, forward: true)
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        close.tap()
        XCTAssertTrue(waitForTopCard(app, not: "none", timeout: 8), "Finishing again opens the feed")
    }

    /// A sideways swipe across the middle of the screen: forward is right to left.
    @MainActor
    private func swipe(_ app: XCUIApplication, forward: Bool) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: forward ? 0.8 : 0.2, dy: 0.45))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: forward ? 0.2 : 0.8, dy: 0.45))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0)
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

    // MARK: Card labels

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
        let app = launch("-startAt", "video", "-unlocked", "NO")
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
        let app = launch("-startAt", "pending", "-showPile", "YES", "-unlocked", "NO")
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

    // MARK: The endless deck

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

    // MARK: The swipe wall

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
        XCTAssertTrue(element(app, containing: "Unlimited swipes").exists)
        XCTAssertTrue(element(app, containing: "No pile limit").exists)
        XCTAssertEqual(unlock.label, "Unlock for $9.99, one-time purchase", "The one-time plan is chosen to start")
        XCTAssertEqual(app.staticTexts["paywall.billingNote"].label, "One-time purchase. No renewals.")
        // Choosing the other plan changes the button and how it says it's billed.
        app.buttons["paywall.plan.monthly"].tap()
        XCTAssertEqual(unlock.label, "Subscribe for $4.99 a month, renews monthly until cancelled")
        XCTAssertTrue(app.staticTexts["paywall.billingNote"].label.contains("$4.99 per month, renewing automatically"), "The subscription's terms sit under the button")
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

    // MARK: Feed filter (JUN-87)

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
        XCTAssertTrue(app.buttons["feed.filter.option.video"].exists, "Large videos is offered")
        attachScreenshot(app, "filter menu open")

        app.buttons["feed.filter.option.allVideos"].tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 3), "Choosing closes it")
        XCTAssertTrue(waitForLabel(pill, containing: "videos", timeout: 3), "The pill names the focus")
        XCTAssertTrue(waitForTopCard(app, not: photoOnTop, timeout: 5), "The photo on top gives way to a video (JUN-78)")
        attachScreenshot(app, "focused on videos")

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

    // MARK: Feed sort (JUN-125)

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

    // MARK: Top Categories (JUN-88)

    @MainActor
    private func topCategoryRows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "library.row."))
    }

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

    // MARK: Settings

    @MainActor
    func testGearOpensSettings() throws {
        let app = launch()
        openSettings(app)
        XCTAssertTrue(app.descendants(matching: .any)["settings.version"].exists, "About shows the version")
        attachScreenshot(app, "settings")
        app.buttons["settings.done"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.title"].waitForNonExistence(timeout: 3))
    }

    @MainActor
    func testSkipFavoritesMovedToSettings() throws {
        let app = launch()
        app.buttons["Library"].tap()
        XCTAssertTrue(app.buttons["library.settings"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.switches.matching(NSPredicate(format: "label CONTAINS %@", "Skip favorites")).firstMatch.exists,
                       "No longer on the Library tab")

        openSettings(app)
        let toggle = app.switches["settings.skipFavorites"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        XCTAssertEqual(toggle.value as? String, "1", "On by default")
        flip(toggle)
        XCTAssertTrue(waitForValue(toggle, "0"))

        app.buttons["settings.done"].tap()
        openSettings(app)
        XCTAssertEqual(app.switches["settings.skipFavorites"].value as? String, "0", "The choice sticks")
    }

    @MainActor
    func testSettingsRestoreRuns() throws {
        let app = launch("-unlocked", "NO")
        openSettings(app)
        XCTAssertTrue(app.buttons["settings.unlock"].exists, "Locked shows the unlock row")
        let restore = app.buttons["settings.restore"]
        XCTAssertTrue(restore.exists)
        restore.tap()
        XCTAssertTrue(waitForLabel(restore, containing: "Restoring", timeout: 2), "Shows progress")
        XCTAssertTrue(app.descendants(matching: .any)["settings.unlocked"].waitForExistence(timeout: 5),
                      "The debug store restores, and the row thanks the user")
        XCTAssertTrue(restore.label.contains("Purchase restored"), restore.label)
        XCTAssertFalse(app.buttons["settings.unlock"].exists)
    }

    @MainActor
    func testSettingsRestoreWithNothingToRestore() throws {
        let app = launch("-unlocked", "NO", "-restoreFails", "YES")
        openSettings(app)
        let restore = app.buttons["settings.restore"]
        restore.tap()
        XCTAssertTrue(waitForLabel(restore, containing: "Nothing to restore", timeout: 5))
        XCTAssertTrue(app.buttons["settings.unlock"].exists, "Still locked")
    }

    @MainActor
    func testLegalRowsAndStubsInDebug() throws {
        let app = launch()
        openSettings(app)
        for id in ["settings.terms", "settings.privacy", "settings.support"] {
            XCTAssertTrue(app.buttons[id].exists, "\(id) is set and tappable")
        }
        // No App Store ID until the App Store Connect record exists.
        let rate = app.descendants(matching: .any)["settings.rate"]
        XCTAssertTrue(rate.exists, "Rate shows in debug builds")
        XCTAssertTrue(rate.label.contains("Not set yet"), "Rate reads \(rate.label)")
        XCTAssertFalse(app.buttons["settings.rate"].exists, "Rate isn't tappable while unset")
    }

    @MainActor
    func testDebugResetSwipes() throws {
        let app = launch("-swipesLeft", "0", "-unlocked", "NO")
        openAdmin(app)
        let left = app.descendants(matching: .any)["settings.debug.swipesLeft"]
        scrollTo(left, in: app)
        XCTAssertEqual(left.label, "Swipes left, 0")
        app.buttons["settings.debug.resetSwipes"].tap()
        XCTAssertEqual(left.label, "Swipes left, 20", "Back to the cap")
        app.buttons["settings.debug.zeroSwipes"].tap()
        XCTAssertEqual(left.label, "Swipes left, 0")
    }

    @MainActor
    func testDeveloperModeSwitchesOffAndSevenTapsBringItBack() throws {
        let app = launch()
        openAdmin(app)
        // The tuning panel lives on the Admin tab now.
        let binSize = app.textFields["settings.tuning.freeBinMB"]
        scrollTo(binSize, in: app)
        XCTAssertEqual(binSize.value as? String, "1000", "The free bin defaults to 1 GB")
        XCTAssertTrue(element(app, containing: "swipes/day").exists, "The derived per-day line shows")
        XCTAssertTrue(app.descendants(matching: .any)["settings.tuning.countdown"].exists)

        openSettings(app)
        let devMode = app.switches["settings.debug.devMode"]
        scrollTo(devMode, in: app)
        XCTAssertEqual(devMode.value as? String, "1", "Debug builds start in Developer mode")
        XCTAssertFalse(app.buttons["settings.debug.resetSwipes"].exists, "Settings keeps only the switch")

        flip(devMode)
        XCTAssertTrue(devMode.waitForNonExistence(timeout: 3), "Off leaves only the version taps to turn it back on")
        // The Settings sheet covers the tab bar, so the tab is checked once it's closed.
        closeSettings(app)
        let adminTab = app.buttons["Admin"]
        XCTAssertTrue(app.buttons["Library"].waitForExistence(timeout: 3))
        XCTAssertFalse(adminTab.exists, "Off hides the Admin tab")

        openSettings(app)
        let version = app.descendants(matching: .any)["settings.version"]
        for _ in 0..<6 where !(version.exists && version.isHittable) { app.swipeUp() }
        XCTAssertTrue(version.isHittable)
        for _ in 0..<7 { version.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["settings.devModeToast"].waitForExistence(timeout: 2))
        XCTAssertTrue(devMode.waitForExistence(timeout: 3), "Seven taps turn it back on")
        XCTAssertEqual(devMode.value as? String, "1")
        closeSettings(app)
        XCTAssertTrue(adminTab.waitForExistence(timeout: 3), "And the Admin tab is back")
    }

    // MARK: Admin Tools

    @MainActor
    func testMockCardsQueueInOrderAndOpenFeedShowsThem() throws {
        let app = launch()
        let before = topCard(app)
        openAdmin(app)
        let similar = app.buttons["settings.admin.mock.similar"]
        scrollTo(similar, in: app)
        similar.tap()
        XCTAssertTrue(similar.isHittable, "Adding a card stays on the Admin tab")
        app.buttons["settings.admin.mock.photo"].tap()
        let queued = app.descendants(matching: .any)["settings.admin.mock.queued"]
        XCTAssertTrue(waitForLabel(queued, containing: "2", timeout: 2), "Read \(queued.label)")

        let open = app.buttons["settings.admin.mock.openFeed"]
        scrollTo(open, in: app)
        open.tap()
        XCTAssertTrue(waitForTopCard(app, containing: "admin-"), "The feed opens with the first mock card on top")
        XCTAssertTrue(similarHero(app).waitForExistence(timeout: 3), "The first one added comes first")
        attachScreenshot(app, "mock similar card")

        swipe(app, forward: false)
        XCTAssertTrue(waitForTopCard(app, containing: "admin-"), "Then the second mock card")
        XCTAssertFalse(similarHero(app).exists, "It's the photo")
        swipe(app, forward: false)
        XCTAssertTrue(waitForTopCard(app, is: before), "The card that was on top is next")
    }

    @MainActor
    func testRaisingThePostDeleteUpsellShowsItOverAdmin() throws {
        // A pick saved from an earlier run would change what's raised.
        let app = launch("-unlocked", "NO", "-admin.upsellScreen", "postDelete")
        openAdmin(app)
        let raise = app.buttons["settings.admin.raiseUpsell"]
        scrollTo(raise, in: app)
        XCTAssertTrue(raise.label.contains("Post-delete sheet"), "The default pick, read \(raise.label)")
        raise.tap()

        let title = app.descendants(matching: .any)["paywall.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 3), "The offer comes up over the Admin tab")
        // The paywall's own close button; a drag on the sheet can scroll its content instead.
        let notNow = app.buttons["paywall.close"]
        if notNow.exists { notNow.tap() } else { app.swipeDown(velocity: .fast) }
        XCTAssertTrue(title.waitForNonExistence(timeout: 3))
        XCTAssertTrue(raise.isHittable, "Dismissed, it's back on the Admin tab")
    }

    /// Feature availability has a Free and a Paid setting per feature, and Top Categories has its two tunables (JUN-87).
    @MainActor
    func testAdminShowsPerPlanFeatureAccessAndTopCategories() throws {
        let app = launch()
        openAdmin(app)
        let free = app.descendants(matching: .any)["settings.features.feedFilters.free"]
        scrollTo(free, in: app)
        XCTAssertTrue(app.descendants(matching: .any)["settings.features.feedFilters.paid"].exists, "One setting per plan")
        let sortFree = app.descendants(matching: .any)["settings.features.feedSort.free"]
        scrollTo(sortFree, in: app)
        XCTAssertTrue(sortFree.exists, "The feed sort is listed on its own (JUN-125)")
        attachScreenshot(app, "admin feature availability")

        let count = app.descendants(matching: .any)["settings.topCategories.count"]
        scrollTo(count, in: app)
        XCTAssertTrue(app.descendants(matching: .any)["settings.topCategories.freeRows"].exists)
        attachScreenshot(app, "admin top categories")
    }

    /// "Save as defaults" offers the share sheet and the clipboard, last in Admin Tools (JUN-128).
    @MainActor
    func testAdminOffersSaveAsDefaults() throws {
        let app = launch()
        openAdmin(app)
        let share = app.descendants(matching: .any)["settings.saveDefaults.share"]
        scrollTo(share, in: app)
        XCTAssertTrue(share.isHittable, "Share ShippedDefaults.json is on screen")
        let copy = app.descendants(matching: .any)["settings.saveDefaults.copy"]
        scrollTo(copy, in: app)
        XCTAssertTrue(copy.isHittable, "Copy to clipboard is on screen")
        copy.tap()
        let copied = expectation(for: NSPredicate(format: "label CONTAINS 'Copied'"), evaluatedWith: copy)
        wait(for: [copied], timeout: 3)
        attachScreenshot(app, "admin save as defaults")
    }

    // MARK: Progress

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

    @MainActor
    func testDebugPlayConfetti() throws {
        let app = launch()
        openAdmin(app)
        let play = app.buttons["settings.debug.playConfetti"]
        scrollTo(play, in: app)
        // The scroll can still be settling: tap only once the button holds still under the finger.
        XCTAssertTrue(waitForHittable(play))
        tapCenter(play)
        XCTAssertTrue(app.descendants(matching: .any)["library.confetti"].waitForExistence(timeout: 5), "Confetti plays")
    }

    // MARK: Helpers

    /// Library tab, then the gear.
    @MainActor
    private func openSettings(_ app: XCUIApplication) {
        let library = app.buttons["Library"]
        if library.waitForExistence(timeout: 5), library.isHittable { library.tap() }
        let gear = app.buttons["library.settings"]
        XCTAssertTrue(gear.waitForExistence(timeout: 5))
        gear.tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings.title"].waitForExistence(timeout: 3), "Settings opens")
    }

    @MainActor
    private func closeSettings(_ app: XCUIApplication) {
        let done = app.buttons["settings.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 3), "Settings closes")
    }

    /// The Admin tab, shown in Developer mode (on by default in debug builds).
    @MainActor
    private func openAdmin(_ app: XCUIApplication) {
        let admin = app.buttons["Admin"]
        XCTAssertTrue(admin.waitForExistence(timeout: 5), "The Admin tab shows")
        admin.tap()
        XCTAssertTrue(app.descendants(matching: .any)["admin.title"].waitForExistence(timeout: 3), "Admin Tools opens")
    }

    /// Taps a SwiftUI switch on its knob; a tap on the label doesn't always flip it.
    @MainActor
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    @MainActor
    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 3) -> Bool {
        let predicate = NSPredicate(format: "value == %@", value)
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout) == .completed
    }

    /// Polls every 0.1s; `XCTNSPredicateExpectation` checks about once a second, which can miss
    /// a short-lived label like "Restoring…".
    @MainActor
    private func waitForLabel(_ element: XCUIElement, containing text: String, timeout: TimeInterval) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            if element.exists, element.label.contains(text) { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.1))
        } while Date.now < deadline
        return false
    }

    /// Waits for an element to be on screen and tappable, for example once a cover has finished sliding up.
    @MainActor
    private func waitForHittable(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            if element.exists, element.isHittable { return true }
            RunLoop.current.run(until: .now.addingTimeInterval(0.1))
        } while Date.now < deadline
        return false
    }

    /// Checks that something stays true for `seconds`, for a gesture that must change nothing. Fails as soon
    /// as it stops being true, so a regression shows straight away rather than after a fixed sleep.
    @MainActor
    private func stays(for seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(seconds)
        repeat {
            if !condition() { return false }
            RunLoop.current.run(until: .now.addingTimeInterval(0.1))
        } while Date.now < deadline
        return condition()
    }

    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(element.exists)
    }

    /// The debug marker naming the top card by id, "none" while the deck waits on more.
    /// The debug marker saying whether the one-by-one review is on the best pick.
    @MainActor
    private func bestPickMarker(_ app: XCUIApplication) -> XCUIElement {
        let marker = app.descendants(matching: .any)["review.bestPick"]
        XCTAssertTrue(marker.waitForExistence(timeout: 3), "The review shows")
        return marker
    }

    @MainActor
    private func similarHero(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["similar.hero"]
    }

    @MainActor
    private func cardMarker(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["feed.currentCard"]
    }

    /// Waits for the feed, then names its top card.
    @MainActor
    private func topCard(_ app: XCUIApplication) -> String {
        let marker = cardMarker(app)
        XCTAssertTrue(marker.waitForExistence(timeout: 5), "The feed shows")
        XCTAssertTrue(waitForTopCard(app, not: "none", timeout: 5))
        return marker.label
    }

    @MainActor
    private func waitForTopCard(_ app: XCUIApplication, is id: String, timeout: TimeInterval = 3) -> Bool {
        waitForMarker(app, NSPredicate(format: "label == %@", id), timeout: timeout)
    }

    @MainActor
    private func waitForTopCard(_ app: XCUIApplication, not id: String, timeout: TimeInterval = 3) -> Bool {
        waitForMarker(app, NSPredicate(format: "exists == true AND label != %@", id), timeout: timeout)
    }

    @MainActor
    private func waitForTopCard(_ app: XCUIApplication, containing text: String, timeout: TimeInterval = 5) -> Bool {
        waitForMarker(app, NSPredicate(format: "label CONTAINS %@", text), timeout: timeout)
    }

    @MainActor
    private func waitForMarker(_ app: XCUIApplication, _ predicate: NSPredicate, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: cardMarker(app))
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// The full-screen batch review leaves the feed's buttons in the tree underneath it.
    /// Prefer an enabled match (the feed's Undo is disabled behind the review); tapping its
    /// center skips the scroll-to-visible step that fails on covered elements.
    /// Deletes everything in the open pile and waits for it to close.
    @MainActor
    private func deleteAllInPile(_ app: XCUIApplication) {
        let bin = app.buttons["binButton"]
        XCTAssertTrue(bin.waitForExistence(timeout: 5))
        XCTAssertTrue(bin.isHittable, "The Delete button is clear of the home indicator")
        bin.tap()
        // The mock pile carries a pending video edit, so the alert offers "Clear"; "Delete" without one.
        let confirm = app.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Clear", "Delete"])).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(element(app, containing: "they stay in Recently Deleted").waitForExistence(timeout: 5))
        XCTAssertTrue(bin.waitForNonExistence(timeout: 4))
    }

    @MainActor
    private func onScreen(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
        // A full-screen cover leaves the feed's buttons in the tree underneath, in no fixed order.
        return matches.last { $0.isEnabled && $0.isHittable } ?? matches.last { $0.isEnabled } ?? matches.last ?? app.buttons[label]
    }

    @MainActor
    private func tapAndWait(_ button: XCUIElement) {
        tapCenter(button)
        // Let the fly-out finish before the next card accepts input.
        usleep(550_000)
    }

    /// Through the upper part of the screen, clear of the video timeline.
    @MainActor
    private func swipeDown(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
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

    @MainActor
    private func launch(_ arguments: String...) -> XCUIApplication {
        let app = XCUIApplication()
        // Always the mock library, so tests never hit the photo permission prompt. The swipe
        // hint's nudge would move the card under a drag, so it counts as already seen. The unlock
        // offer after a delete shows once a day, so each launch starts with it due. Developer mode is
        // saved, so it's turned back on in case an earlier test left it off.
        let defaults = [
            "-mockLibrary", "YES", "-hasSeenSwipeHint", "YES", "-resetUpsell", "YES", "-resetTunables", "YES",
            "-resetDevMode", "YES",
        ]
        app.launchArguments = defaults + arguments
        app.launch()
        return app
    }

    @MainActor
    private func element(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// The "to clear" counter at zero. A plain substring match would also hit "7.0 MB to clear".
    @MainActor
    private func emptyPile(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "0 MB ")).firstMatch
    }

    @MainActor
    private func drag(_ app: XCUIApplication, to target: CGVector, hold: TimeInterval = 0.05) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: hold, thenDragTo: app.coordinate(withNormalizedOffset: target))
    }

    /// Moves slowly and holds at the end before lifting, so every step of the drag registers.
    @MainActor
    private func slowDrag(_ app: XCUIApplication, to target: CGVector) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: target), withVelocity: .slow, thenHoldForDuration: 1)
    }
}
