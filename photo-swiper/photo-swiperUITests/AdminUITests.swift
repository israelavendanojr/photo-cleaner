import XCTest

/// The Admin tab's tools (Developer mode): swipe resets, mock cards, raising upsells, feature access and
/// confetti.
final class AdminUITests: BristleUITestCase {

    @MainActor
    func testDebugResetSwipes() throws {
        let app = launch("-swipesLeft", "0", "-unlocked", "NO")
        openAdmin(app)
        let left = app.descendants(matching: .any)["settings.debug.swipesLeft"]
        scrollTo(left, in: app)
        XCTAssertEqual(left.label, "Swipes left, 0")
        app.buttons["settings.debug.resetSwipes"].tap()
        XCTAssertEqual(left.label, "Swipes left, 100", "Back to the shipped cap")
        app.buttons["settings.debug.zeroSwipes"].tap()
        XCTAssertEqual(left.label, "Swipes left, 0")
    }

    @MainActor
    func testMockCardsQueueInOrderAndOpenFeedShowsThem() throws {
        let app = launch()
        let before = topCard(app)
        openAdmin(app)
        let similar = app.buttons["settings.admin.mock.similar"]
        scrollTo(similar, in: app)
        similar.tap()
        XCTAssertTrue(similar.isHittable, "Adding a card stays on the Admin tab")
        // The next row can sit just under the fold (Admin Tools grew with Onboarding photos, JUN-158).
        let photo = app.buttons["settings.admin.mock.photo"]
        scrollTo(photo, in: app)
        photo.tap()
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

    /// Tips can be raised one at a time from Admin Tools, and the raise can be cancelled (JUN-191).
    @MainActor
    func testAdminRaisesAChosenTip() throws {
        let app = launch()
        openAdmin(app)
        let picker = app.descendants(matching: .any)["settings.tips.raisePicker"]
        scrollTo(picker, in: app)
        XCTAssertTrue(picker.exists, "The tip picker is listed")
        let raise = app.descendants(matching: .any)["settings.tips.raise"]
        scrollTo(raise, in: app)
        raise.tap()
        let cancel = app.descendants(matching: .any)["settings.tips.raiseCancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "What's waiting can be cancelled")
        attachScreenshot(app, "admin raised tip")
        // Right under Raise, so it's already on screen: scrolling again could leave the tap only stopping the scroll.
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: cancel)
        wait(for: [gone], timeout: 10)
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
}
