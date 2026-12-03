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
        // Reminders only show while the simulator hasn't been asked about notifications yet.
        let skipReminders = app.buttons["onboarding.notifications.skip"]
        if skipReminders.waitForExistence(timeout: 4) {
            XCTAssertTrue(waitForHittable(skipReminders))
            XCTAssertTrue(element(app, containing: "We'll nudge you.").exists)
            // The access page fades out over this one, and the example banner lands after the entrance.
            XCTAssertTrue(allow.waitForNonExistence(timeout: 4))
            _ = stays(for: 1.5) { skipReminders.exists }
            attachScreenshot(app, "reminders")
            skipReminders.tap()
            // The paywall enters like the pages before it: the reminders page fades as its parts fade up.
            for frame in 1...3 { attachScreenshot(app, "upsell entering \(frame)") }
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
        let screenshots = app.buttons["onboarding.space.screenshots"]
        let other = app.buttons["onboarding.reason.other"]
        let otherText = app.textFields["onboarding.reason.otherText"]
        let access = app.buttons["onboarding.access.continue"]
        let libraryContinue = app.buttons["onboarding.library.continue"]
        let skipReminders = app.buttons["onboarding.notifications.skip"]
        let close = app.buttons["onboarding.upsell.close"]
        let progress = app.descendants(matching: .any)["onboarding.progress"]

        welcome.tap()
        XCTAssertTrue(screenshots.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 2 of 7")
        // Unanswered, so a swipe can't go on past it.
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { screenshots.isHittable }, "Pick something first")
        screenshots.tap()
        app.buttons["onboarding.space.continue"].tap()

        XCTAssertTrue(other.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 3 of 7")
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { other.isHittable }, "Answer first")
        // Other opens a line to type in, and Continue.
        other.tap()
        XCTAssertTrue(otherText.waitForExistence(timeout: 2))
        otherText.tap()
        otherText.typeText("Moving house")
        attachScreenshot(app, "reason other")
        app.buttons["onboarding.reason.continue"].tap()

        XCTAssertTrue(access.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 4 of 7")
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { access.isHittable }, "Access needs the button")

        access.tap()
        XCTAssertTrue(libraryContinue.waitForExistence(timeout: 6))
        XCTAssertEqual(progress.label, "Step 5 of 7")
        XCTAssertEqual(app.staticTexts["onboarding.library.title"].label, "Let's see what we can clear.")
        XCTAssertTrue(waitForHittable(libraryContinue))
        libraryContinue.tap()
        XCTAssertTrue(skipReminders.waitForExistence(timeout: 4), "The mock hasn't been asked about notifications")
        skipReminders.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 4))
        XCTAssertEqual(progress.label, "Step 7 of 7")
        XCTAssertTrue(waitForHittable(close))
        attachScreenshot(app, "upsell")
        // Nothing after the offer to swipe to.
        swipe(app, forward: true)
        XCTAssertTrue(stays(for: 1) { close.isHittable })

        // Back by the button, then by swiping from mid-screen.
        app.buttons["onboarding.back"].tap()
        XCTAssertTrue(skipReminders.waitForExistence(timeout: 3))
        XCTAssertEqual(progress.label, "Step 6 of 7")
        swipe(app, forward: false)
        XCTAssertTrue(libraryContinue.waitForExistence(timeout: 3))
        swipe(app, forward: false)
        XCTAssertTrue(access.waitForExistence(timeout: 3))
        XCTAssertTrue(waitForHittable(access), "Seen again, the primer just continues")
        attachScreenshot(app, "photo access again")
        swipe(app, forward: false)
        XCTAssertTrue(otherText.waitForExistence(timeout: 3), "Other comes back open")
        XCTAssertEqual(otherText.value as? String, "Moving house")
        swipe(app, forward: false)
        XCTAssertTrue(screenshots.waitForExistence(timeout: 3))
        swipe(app, forward: false)
        XCTAssertTrue(welcome.waitForExistence(timeout: 3))

        // Forward again by swiping, through the pages already reached, without a second prompt.
        for page in [screenshots, other, access, libraryContinue, skipReminders, close] {
            swipe(app, forward: true)
            XCTAssertTrue(page.waitForExistence(timeout: 3))
        }
        close.tap()
        XCTAssertTrue(waitForTopCard(app, not: "none", timeout: 8), "Finishing again opens the feed")
    }
}
