import XCTest

extension BlotUITests {
    @MainActor func testPrivateRoleSurvivesChannelCreation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        channels.tap()
        app.buttons["New channel"].tap()
        let name = app.textFields["new-channel-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Field notes")
        let role = app.descendants(matching: .any).matching(identifier: "new-channel-role").firstMatch
        role.tap()
        role.typeText("Track each sighting.")
        app.buttons["Create"].tap()
        let saved = app.staticTexts["channel-role"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.label, "Track each sighting.")
        app.terminate()
        app.launch()
        XCTAssertTrue(saved.waitForExistence(timeout: 12))
        XCTAssertEqual(saved.label, "Track each sighting.")
        XCTAssertTrue(app.staticTexts["Private role · Off for replies"].exists)
        XCTAssertTrue(app.buttons["signin"].exists)
    }

    @MainActor func testSwitchUnsentDraftsAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let composer = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 12))
        composer.tap()
        composer.typeText("First thought")
        app.buttons["Connections and context"].tap()
        let save = app.buttons["set-aside"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(composer.waitForExistence(timeout: 12))
        XCTAssertNotEqual(composer.value as? String, "First thought")
        composer.tap()
        composer.typeText("Second thought")
        for text in ["First thought", "Second thought"] {
            app.buttons["Connections and context"].tap()
            let saved = app.buttons["saved-drafts"]
            XCTAssertTrue(saved.waitForExistence(timeout: 8))
            saved.tap()
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8))
            row.tap()
            let open = app.buttons["Set current draft aside and open"]
            XCTAssertTrue(open.waitForExistence(timeout: 8))
            open.tap()
            XCTAssertTrue(open.waitForNonExistence(timeout: 8))
            XCTAssertEqual(composer.value as? String, text)
            XCTAssertTrue(app.buttons["signin"].exists)
        }
    }

    @MainActor func testDomainBrief() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--brief-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let due = app.buttons["due"]
        XCTAssertTrue(due.waitForExistence(timeout: 12))
        due.tap()
        let prepare = app.buttons["prepare"]
        capture("07-finance", after: prepare)
        prepare.tap()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertTrue((draft.value as? String)?.contains("studio lease") == true)
        app.buttons["channels"].tap()
        let design = app.buttons["channel-Design"]
        capture("13-channels", after: design)
        if !design.isHittable || design.frame.maxY > app.frame.maxY - 100 { app.swipeUp() }
        design.tap()
        let role = app.staticTexts["channel-role"]
        capture("08-design", after: role)
        XCTAssertTrue(app.buttons["details"].label.contains("Design"))
        XCTAssertEqual(role.label, "Keep our visual direction consistent across the app.")
        XCTAssertFalse((draft.value as? String)?.contains("studio lease") == true)
        due.tap()
        let complete = app.buttons["Complete"]
        XCTAssertTrue(complete.waitForExistence(timeout: 8))
        complete.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(due.waitForNonExistence(timeout: 8))
        app.buttons["channels"].tap()
        let attentionRows = app.buttons.matching(identifier: "attention-item")
        let blocked = attentionRows.firstMatch
        capture("09-attention", after: blocked)
        XCTAssertEqual(attentionRows.count, 1)
        XCTAssertTrue(app.staticTexts["Needs you"].exists)
        XCTAssertTrue(blocked.label.contains("Trial figures are missing. Keep the partial findings?"))
        XCTAssertTrue(blocked.label.contains("Studio"))
        blocked.tap()
        XCTAssertTrue(app.buttons["Close request"].waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["channels"].tap()
        let finance = app.buttons["channel-Finance"]
        XCTAssertTrue(finance.waitForExistence(timeout: 8))
        for _ in 0..<4 where !finance.isHittable { app.swipeUp() }
        finance.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertTrue((draft.value as? String)?.contains("studio lease") == true)
        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 8))
        details.tap()
        let history = app.descendants(matching: .any).matching(identifier: "work-history").firstMatch
        if !history.waitForExistence(timeout: 4) || !history.isHittable { app.swipeUp() }
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        history.tap()
        let answer = app.descendants(matching: .any).matching(identifier: "saved-answer").firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 8))
        answer.tap()
        capture("10-version", after: app.staticTexts["Text to save or share"])
    }
}
