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
        XCTAssertEqual(name.value as? String, "My week")
        XCTAssertEqual(request.value as? String, "What is on this week?")
        app.buttons["Cancel"].tap()
        keep("PR3-routines", after: app.buttons["Edit My week"])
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

    @MainActor func testSavedRequestPrefillsPlainDraftButNotPreparedFollowUp() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let details = app.buttons["details"]
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        let composerText = "Review the studio lease"
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText(composerText)

        func openNewRequest() {
            details.tap()
            let routines = app.buttons["routines"]
            app.revealInReview(routines)
            routines.tap()
            let new = app.buttons["New saved request"]
            XCTAssertTrue(new.waitForExistence(timeout: 8))
            new.tap()
        }

        let request = app.descendants(matching: .any).matching(identifier: "routine-instructions").firstMatch
        openNewRequest()
        XCTAssertTrue(request.waitForExistence(timeout: 8))
        XCTAssertEqual(request.value as? String, composerText)
        app.buttons["Cancel"].tap()
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        app.navigationBars.firstMatch.buttons.firstMatch.tap()

        app.buttons["Connections and context"].tap()
        let followUp = app.buttons["draft-follow-up"]
        app.revealInReview(followUp)
        followUp.tap()
        let brief = app.descendants(matching: .any).matching(identifier: "brief-text").firstMatch
        XCTAssertTrue(brief.waitForExistence(timeout: 8))
        app.buttons["Save"].tap()

        XCTAssertTrue(details.waitForExistence(timeout: 8))
        details.tap()
        let prepare = app.buttons["prepare"]
        app.revealInReview(prepare)
        prepare.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertTrue((draft.value as? String)?.contains(composerText) == true)
        XCTAssertNotEqual(draft.value as? String, composerText)

        openNewRequest()
        XCTAssertTrue(request.waitForExistence(timeout: 8))
        XCTAssertEqual(request.value as? String, "")
        let name = app.textFields["routine-name"]
        name.tap()
        name.typeText("Studio lease")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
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

        let quiet = app.switches["Quiet hours"]
        quiet.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(quiet.value as? String, "1")
        whenNeedsMe.tap()
        XCTAssertTrue(whenNeedsMe.isSelected)

        // One Alerts row carries the saved value; the other three rows are pages.
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        XCTAssertTrue(link.label.contains("When it needs me") || link.value as? String == "When it needs me")
        XCTAssertTrue(app.buttons["channel-connections"].label.contains("Connections"))
        for name in ["Memory", "Manage"] { XCTAssertTrue(app.buttons[name].exists) }
        XCTAssertFalse(app.buttons["sync-settings"].exists)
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
