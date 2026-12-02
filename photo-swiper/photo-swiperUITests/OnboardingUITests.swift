import XCTest

/// First launch: the onboarding pages, their order, and swiping between pages already seen.
final class OnboardingUITests: BristleUITestCase {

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
}
