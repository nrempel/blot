import XCTest

/// UI tests for routines and alerts. See the ownership table in docs/design.md.
extension BlotUITests {
    @MainActor func testSavedRequestEditsFromMenuAndRunsFromRow() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["details"].waitForExistence(timeout: 12))
        app.buttons["details"].tap()
        app.buttons["channel-more-menu"].tap()
        app.buttons["More"].tap()
        app.buttons["manage-shortcuts"].tap()
        XCTAssertTrue(app.navigationBars["Saved requests"].waitForExistence(timeout: 8))
        app.buttons["New saved request"].tap()
        let name = app.textFields["routine-name"]
        name.tap()
        name.typeText("My week")
        let request = app.descendants(matching: .any).matching(identifier: "routine-instructions").firstMatch
        request.tap()
        request.typeText("What is on this week?")
        app.buttons["Save"].tap()
        app.buttons["Edit My week"].tap()
        XCTAssertTrue(app.navigationBars["Saved request"].waitForExistence(timeout: 8))
        app.buttons["Cancel"].tap()
        app.navigationBars["Saved requests"].buttons.firstMatch.tap()
        let chip = app.buttons["My week"]
        XCTAssertTrue(chip.waitForExistence(timeout: 8))
        chip.tap()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertEqual(draft.value as? String, "What is on this week?")
    }

    @MainActor func testProactiveUpdatesSettings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--tour"]
        app.launch()

        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        details.tap()

        let alerts = app.buttons["channel-alerts-menu"]
        alerts.tap()
        let link = app.buttons["proactive-updates-link"]
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        link.tap()

        let inBlotOnly = app.buttons["alerts-in-blot-only"]
        let whenNeedsMe = app.buttons["alerts-when-needs-me"]
        let whenChanges = app.buttons["alerts-when-changes"]
        XCTAssertTrue(inBlotOnly.waitForExistence(timeout: 8))
        XCTAssertTrue(whenNeedsMe.exists)
        XCTAssertTrue(whenChanges.exists)
        XCTAssertTrue(whenNeedsMe.isHittable)
        whenNeedsMe.tap()
        XCTAssertTrue(whenNeedsMe.wait(for: \.isSelected, toEqual: true, timeout: 8))

        let quiet = app.switches["Quiet hours"]
        app.revealInReview(quiet)
        quiet.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(quiet.value as? String, "1")

        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(alerts.waitForExistence(timeout: 8))
        XCTAssertEqual(alerts.value as? String, "When it needs me")
        XCTAssertFalse(app.buttons["channel-connections"].exists)
        XCTAssertFalse(app.buttons["sync-settings"].exists)
        alerts.tap()
        link.tap()
        XCTAssertTrue(whenNeedsMe.waitForExistence(timeout: 8))
        XCTAssertTrue(whenNeedsMe.isSelected)
        app.revealInReview(quiet)
        XCTAssertEqual(quiet.value as? String, "1")

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "ProactiveUpdatesSettings"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
