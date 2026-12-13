import XCTest

/// Settings: opening it, its switches, the appearance, restoring purchases, the legal rows, and the Developer mode switch.
final class SettingsUITests: BristleUITestCase {

    @MainActor
    func testReplayTutorialShowsThePracticeDeck() throws {
        let app = launch()
        openSettings(app)
        let replay = app.buttons["settings.replayTutorial"]
        XCTAssertTrue(replay.waitForExistence(timeout: 3))
        replay.tap()
        let instruction = app.staticTexts["onboarding.practice.instruction"]
        XCTAssertTrue(instruction.waitForExistence(timeout: 4), "The practice deck opens")
        XCTAssertEqual(instruction.label, "Swipe left to delete")
        attachScreenshot(app, "replay tutorial")
        app.buttons["tutorial.close"].tap()
        XCTAssertTrue(instruction.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["settings.title"].exists, "Back in Settings")
    }

    /// JUN-198: "Start a fresh pass" asks first, and Cancel leaves the deck where it was.
    @MainActor
    func testFreshPassAsksFirstAndCancelChangesNothing() throws {
        let app = launch()
        let first = topCard(app)
        openSettings(app)
        let row = app.buttons["settings.freshPass"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        row.tap()
        let alert = app.alerts["Start a fresh pass?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "It asks before forgetting anything")
        XCTAssertTrue(alert.buttons["Start fresh"].firstMatch.exists)
        attachScreenshot(app, "fresh pass alert")
        alert.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["settings.title"].exists, "Still in Settings")
        closeSettings(app)
        app.buttons["Feed"].tap()
        XCTAssertTrue(waitForTopCard(app, is: first), "Cancel kept the deck")
    }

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

    /// JUN-153: Dark until chosen; picking Light applies and sticks when Settings opens again.
    @MainActor
    func testAppearanceLightSticks() throws {
        let app = launch()
        openSettings(app)
        let row = app.buttons["settings.appearance"]
        scrollTo(row, in: app)
        XCTAssertTrue(row.label.contains("Dark"), "Dark by default, was \(row.label)")
        row.tap()
        let byID = app.buttons["settings.appearance.light"]
        let light = byID.waitForExistence(timeout: 2) ? byID : app.buttons["Light"]
        XCTAssertTrue(light.waitForExistence(timeout: 3), "The menu offers Light")
        light.tap()
        XCTAssertTrue(waitForLabel(row, containing: "Light", timeout: 3), "The row shows Light")
        attachScreenshot(app, "settings in light")

        closeSettings(app)
        openSettings(app)
        let reopened = app.buttons["settings.appearance"]
        scrollTo(reopened, in: app)
        XCTAssertTrue(reopened.label.contains("Light"), "The choice sticks, was \(reopened.label)")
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
    func testDeveloperModeSwitchesOffAndSevenTapsBringItBack() throws {
        let app = launch()
        openAdmin(app)
        // The tuning panel lives on the Admin tab now.
        let binSize = app.textFields["settings.tuning.freeBinMB"]
        scrollTo(binSize, in: app)
        XCTAssertEqual(binSize.value as? String, "10000", "The free bin defaults to 10 GB")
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
}
