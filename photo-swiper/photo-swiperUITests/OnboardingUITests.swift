import XCTest

/// First launch: the onboarding pages, their order, and swiping between pages already seen.
final class OnboardingUITests: BristleUITestCase {

    @MainActor
    func testOnboardingLeadsToFeed() throws {
        let app = launch("-startAt", "onboarding")
        XCTAssertTrue(element(app, containing: "Lighten your library.").waitForExistence(timeout: 5))
        attachScreenshot(app, "welcome")

        app.buttons["onboarding.welcome.continue"].tap()
        // What's taking up space: Continue waits for a pick.
        let screenshots = app.buttons["onboarding.space.screenshots"]
        XCTAssertTrue(screenshots.waitForExistence(timeout: 3))
        let spaceContinue = app.buttons["onboarding.space.continue"]
        XCTAssertFalse(spaceContinue.isEnabled, "Nothing picked yet")
        XCTAssertTrue(waitForHittable(screenshots))
        // All of the above picks the four specific answers, unchecks when one is unpicked, and clears
        // them when tapped with all four picked (JUN-166).
        let all = app.buttons["onboarding.space.all"]
        let blurry = app.buttons["onboarding.space.blurry"]
        all.tap()
        XCTAssertTrue(all.isSelected)
        for answer in ["screenshots", "videos", "duplicates", "blurry"] {
            XCTAssertTrue(app.buttons["onboarding.space.\(answer)"].isSelected, "\(answer) picked by All of the above")
        }
        XCTAssertFalse(app.buttons["onboarding.space.notSure"].isSelected)
        XCTAssertTrue(spaceContinue.isEnabled)
        blurry.tap()
        XCTAssertFalse(all.isSelected, "Unpicking one of the four unchecks it")
        all.tap()
        XCTAssertTrue(blurry.isSelected, "With some picked, it picks the rest")
        attachScreenshot(app, "space question, all of the above")
        all.tap()
        XCTAssertFalse(all.isSelected)
        XCTAssertFalse(screenshots.isSelected, "With all four picked, it clears them")
        XCTAssertFalse(spaceContinue.isEnabled)
        screenshots.tap()
        app.buttons["onboarding.space.videos"].tap()
        XCTAssertTrue(screenshots.isSelected)
        attachScreenshot(app, "space question")
        spaceContinue.tap()
        // What brings you here: a tap picks, and Continue moves on.
        let storage = app.buttons["onboarding.reason.iPhoneStorage"]
        XCTAssertTrue(storage.waitForExistence(timeout: 3))
        let reasonContinue = app.buttons["onboarding.reason.continue"]
        XCTAssertFalse(reasonContinue.isEnabled, "Nothing picked yet")
        XCTAssertTrue(waitForHittable(storage))
        storage.tap()
        XCTAssertTrue(storage.isSelected)
        XCTAssertTrue(stays(for: 1) { storage.isHittable }, "A pick alone doesn't move on")
        attachScreenshot(app, "reason question")
        reasonContinue.tap()
        // Leave your Favorites out: on to start, and Continue moves on (JUN-188).
        let skipFavorites = app.switches["onboarding.favorites.skip"]
        XCTAssertTrue(skipFavorites.waitForExistence(timeout: 3))
        XCTAssertEqual(skipFavorites.value as? String, "1", "Favorites are skipped by default")
        let favoritesContinue = app.buttons["onboarding.favorites.continue"]
        XCTAssertTrue(waitForHittable(favoritesContinue))
        attachScreenshot(app, "favorites question")
        favoritesContinue.tap()

        let allow = app.buttons["onboarding.access.continue"]
        XCTAssertTrue(allow.waitForExistence(timeout: 3))
        XCTAssertEqual(allow.label, "Continue", "App Review rejects pre-permission buttons that say Allow")
        XCTAssertTrue(element(app, containing: "One permission").exists)
        XCTAssertTrue(element(app, containing: "To find your screenshots and videos").exists, "The caption names the picks")
        XCTAssertTrue(waitForHittable(allow))
        attachScreenshot(app, "photo access")

        allow.tap()
        let libraryContinue = app.buttons["onboarding.library.continue"]
        XCTAssertTrue(libraryContinue.waitForExistence(timeout: 6), "Your library follows photo access")
        XCTAssertEqual(app.staticTexts["onboarding.library.title"].label, "Let's get your storage back.")
        // The four main categories whatever was picked, counting up as the mock's scan finds things.
        let screenshotsRow = app.descendants(matching: .any)["onboarding.library.row.screenshots"]
        XCTAssertTrue(screenshotsRow.waitForExistence(timeout: 3))
        for row in ["videos", "duplicates", "blurry"] {
            XCTAssertTrue(app.descendants(matching: .any)["onboarding.library.row.\(row)"].exists, "\(row) row")
        }
        XCTAssertTrue(stays(for: 6) { !screenshotsRow.label.contains(where: \.isNumber) } == false,
                      "A count appears while the page is up")
        XCTAssertTrue(waitForHittable(libraryContinue))
        attachScreenshot(app, "your library")
        libraryContinue.tap()
        // Reminders come before practice, and only show while the simulator hasn't been asked about
        // notifications yet.
        let skipReminders = app.buttons["onboarding.notifications.skip"]
        if skipReminders.waitForExistence(timeout: 4) {
            XCTAssertTrue(waitForHittable(skipReminders))
            XCTAssertTrue(element(app, containing: "We'll nudge you.").exists)
            // The access page fades out over this one, and the example banner lands after the entrance.
            XCTAssertTrue(allow.waitForNonExistence(timeout: 4))
            _ = stays(for: 1.5) { skipReminders.exists }
            attachScreenshot(app, "reminders")
            skipReminders.tap()
        }
        completePractice(app, screenshots: true)
        // The paywall enters like the pages before it: the practice page fades as its parts fade up.
        for frame in 1...3 { attachScreenshot(app, "upsell entering \(frame)") }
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
        let screenshots = app.buttons["onboarding.space.screenshots"]
        let other = app.buttons["onboarding.reason.other"]
        let otherText = app.textFields["onboarding.reason.otherText"]
        let skipFavorites = app.switches["onboarding.favorites.skip"]
        let access = app.buttons["onboarding.access.continue"]
        let libraryContinue = app.buttons["onboarding.library.continue"]
        let skipReminders = app.buttons["onboarding.notifications.skip"]
        let close = app.buttons["onboarding.upsell.close"]
        let progress = app.descendants(matching: .any)["onboarding.progress"]

        welcome.tap()
        XCTAssertTrue(screenshots.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 2 of 9")
        // Unanswered, so a swipe can't go on past it.
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { screenshots.isHittable }, "Pick something first")
        screenshots.tap()
        app.buttons["onboarding.space.continue"].tap()

        XCTAssertTrue(other.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 3 of 9")
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { other.isHittable }, "Answer first")
        // Other opens a line to type in, and Continue.
        other.tap()
        XCTAssertTrue(otherText.waitForExistence(timeout: 2))
        otherText.tap()
        otherText.typeText("Moving house")
        attachScreenshot(app, "reason other")
        app.buttons["onboarding.reason.continue"].tap()

        // The Favorites question always has an answer, but a swipe still goes no further than seen.
        XCTAssertTrue(skipFavorites.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 4 of 9")
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { skipFavorites.isHittable }, "Access hasn't been reached yet")
        app.buttons["onboarding.favorites.continue"].tap()

        XCTAssertTrue(access.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 5 of 9")
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { access.isHittable }, "Access needs the button")

        access.tap()
        XCTAssertTrue(libraryContinue.waitForExistence(timeout: 6))
        XCTAssertEqual(progress.label, "Step 6 of 9")
        XCTAssertEqual(app.staticTexts["onboarding.library.title"].label, "Let's see what we can clear.")
        XCTAssertTrue(waitForHittable(libraryContinue))
        libraryContinue.tap()
        XCTAssertTrue(skipReminders.waitForExistence(timeout: 4), "The mock hasn't been asked about notifications")
        XCTAssertEqual(progress.label, "Step 7 of 9")
        skipReminders.tap()
        let practiceContinue = app.buttons["onboarding.practice.continue"]
        completePractice(app)
        XCTAssertTrue(close.waitForExistence(timeout: 4))
        XCTAssertEqual(progress.label, "Step 9 of 9")
        XCTAssertTrue(waitForHittable(close))
        attachScreenshot(app, "upsell")
        // Nothing after the offer to swipe to.
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { close.isHittable })

        // Back by the button: practice, already done, shows its closing line and Continue, and a page
        // swipe doesn't leave it. Then by the button again, and by swiping from mid-screen.
        app.buttons["onboarding.back"].tap()
        XCTAssertTrue(practiceContinue.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 8 of 9")
        swipe(app, forward: false)
        XCTAssertTrue(stays(for: 1) { practiceContinue.isHittable }, "The swipe is the card's here")
        app.buttons["onboarding.back"].tap()
        XCTAssertTrue(skipReminders.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 7 of 9")
        swipe(app, forward: false)
        XCTAssertTrue(libraryContinue.waitForExistence(timeout: 3))
        swipe(app, forward: false)
        XCTAssertTrue(access.waitForExistence(timeout: 3))
        XCTAssertTrue(waitForHittable(access), "Seen again, the primer just continues")
        attachScreenshot(app, "photo access again")
        swipe(app, forward: false)
        XCTAssertTrue(skipFavorites.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 4 of 9")
        swipe(app, forward: false)
        XCTAssertTrue(otherText.waitForExistence(timeout: 3), "Other comes back open")
        XCTAssertEqual(otherText.value as? String, "Moving house")
        swipe(app, forward: false)
        XCTAssertTrue(screenshots.waitForExistence(timeout: 3))
        swipe(app, forward: false)
        XCTAssertTrue(welcome.waitForExistence(timeout: 3))

        // Forward again by swiping, through the pages already reached, without a second prompt. Practice
        // only moves on by its Continue.
        for page in [screenshots, other, skipFavorites, access, libraryContinue, skipReminders, practiceContinue] {
            swipe(app, forward: true)
            XCTAssertTrue(page.waitForExistence(timeout: 3))
        }
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { practiceContinue.isHittable })
        practiceContinue.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 3))
        close.tap()
        XCTAssertTrue(waitForTopCard(app, not: "none", timeout: 8), "Finishing again opens the feed")
    }

    /// Goes through onboarding's practice deck (JUN-164): a wrong button springs back, then each card the way
    /// it asks, by swipe and by button, then Undo, and Continue.
    @MainActor
    private func completePractice(_ app: XCUIApplication, screenshots: Bool = false) {
        let instruction = app.staticTexts["onboarding.practice.instruction"]
        let card = app.descendants(matching: .any)["onboarding.practice.card"]
        XCTAssertTrue(instruction.waitForExistence(timeout: 4), "Practice follows Your library and reminders")
        XCTAssertEqual(instruction.label, "Swipe left to delete")
        if screenshots { attachScreenshot(app, "practice") }
        XCTAssertTrue(card.waitForExistence(timeout: 3))

        // Keep isn't what's asked for: nothing moves on.
        app.buttons["Keep"].tap()
        XCTAssertTrue(stays(for: 1) { instruction.label == "Swipe left to delete" }, "A wrong way springs back")

        card.swipeLeft()
        XCTAssertTrue(wait(for: instruction, label: "Swipe right to keep"))
        app.buttons["Keep"].tap()
        XCTAssertTrue(wait(for: instruction, label: "Swipe up to decide later"))
        card.swipeUp()
        XCTAssertTrue(wait(for: instruction, label: "Changed your mind? Tap Undo"))
        if screenshots { attachScreenshot(app, "practice undo") }
        app.buttons["onboarding.practice.undo"].tap()
        XCTAssertTrue(wait(for: instruction, label: "Deleted photos wait in your bin. Nothing's gone until you clear it."))
        let practiceContinue = app.buttons["onboarding.practice.continue"]
        XCTAssertTrue(waitForHittable(practiceContinue))
        if screenshots { attachScreenshot(app, "practice done") }
        practiceContinue.tap()
    }

    /// Waits for `element`'s label to read `label`.
    @MainActor
    private func wait(for element: XCUIElement, label: String, timeout: TimeInterval = 4) -> Bool {
        let predicate = NSPredicate(format: "label == %@", label)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }
}
