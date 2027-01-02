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
        app.buttons["routines"].tap()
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
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'My week'")).firstMatch.tap()
        // With no account, the request waits in the composer rather than being sent.
        let notice = app.alerts.firstMatch
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        XCTAssertTrue(
            notice.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Nothing was sent.'")).firstMatch
                .exists)
        notice.buttons["OK"].tap()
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

        app.buttons["Channel options"].tap()
        let link = app.buttons["proactive-updates-link"]
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        link.tap()

        let inBlotOnly = app.buttons["alerts-in-blot-only"]
        let whenNeedsMe = app.buttons["alerts-when-needs-me"]
        let whenChanges = app.buttons["alerts-when-changes"]
        XCTAssertTrue(inBlotOnly.waitForExistence(timeout: 8))
        XCTAssertTrue(whenNeedsMe.exists)
        XCTAssertTrue(whenChanges.exists)
        XCTAssertTrue(inBlotOnly.isSelected)
        XCTAssertEqual(app.staticTexts["alerts-consequence"].label, "No notifications for channel updates.")

        let quiet = app.switches["Quiet hours"]
        for _ in 0..<3 where !quiet.isHittable { app.swipeUp(velocity: .slow) }
        quiet.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(quiet.value as? String, "1")
        XCTAssertTrue(app.staticTexts["quiet-hours-window"].exists)
        for _ in 0..<3 where !whenNeedsMe.isHittable { app.swipeDown(velocity: .slow) }
        whenNeedsMe.tap()
        XCTAssertTrue(whenNeedsMe.isSelected)
        XCTAssertEqual(
            app.staticTexts["alerts-consequence"].label,
            "Alerts for decisions and checks that need attention.")

        // One Alerts row carries the saved value; the other three rows are pages.
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        XCTAssertTrue(link.label.contains("When it needs me") || link.value as? String == "When it needs me")
        for _ in 0..<4 where !app.buttons["channel-connections"].exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.buttons["channel-connections"].label.contains("Connections"))
        for name in ["Memory", "Manage"] { XCTAssertTrue(app.buttons[name].exists) }
        XCTAssertFalse(app.buttons["sync-settings"].exists)
        for _ in 0..<4 where !link.isHittable { app.swipeDown(velocity: .slow) }
        link.tap()
        XCTAssertTrue(whenNeedsMe.waitForExistence(timeout: 8))
        XCTAssertTrue(whenNeedsMe.isSelected)
        XCTAssertEqual(quiet.value as? String, "1")

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "ProactiveUpdatesSettings"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
