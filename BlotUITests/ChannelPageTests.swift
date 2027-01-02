import XCTest

extension BlotUITests {
    @MainActor func testEmptyRemindersStartsDraft() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["details"].waitForExistence(timeout: 12))
        app.buttons["details"].tap()
        app.buttons["Reminders"].tap()
        let add = app.buttons["new-reminder"]
        XCTAssertTrue(add.waitForExistence(timeout: 8))
        add.tap()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertEqual(draft.value as? String, "Remind me ")
    }

    @MainActor func testEmptyChannelOpensDescriptionEditor() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["details"].waitForExistence(timeout: 12))
        app.buttons["details"].tap()
        let helper = app.buttons["describe-channel"]
        XCTAssertTrue(helper.waitForExistence(timeout: 8))
        helper.tap()
        XCTAssertTrue(app.staticTexts["About this channel"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Save"].exists)
        XCTAssertFalse(helper.exists)
    }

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
        let role = app.descendants(matching: .any).matching(identifier: "new-channel-role").firstMatch
        XCTAssertTrue(role.waitForExistence(timeout: 5))
        role.tap()
        role.typeText("Track each sighting.")
        let name = app.textFields["new-channel-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Field notes")
        app.buttons["Create"].tap()
        let saved = app.staticTexts["channel-role"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.label, "Track each sighting.")
        app.buttons["details"].tap()
        XCTAssertTrue(app.staticTexts["About this channel"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["describe-channel"].exists)
        XCTAssertTrue(
            app.staticTexts["Used in replies · This channel"]
                .waitForExistence(timeout: 8))
        let scope = app.staticTexts["A role grants no access, starts no work and schedules nothing."]
        XCTAssertFalse(scope.exists)
        app.buttons["Details"].firstMatch.tap()
        XCTAssertTrue(scope.waitForExistence(timeout: 8))
        app.buttons["Role options"].tap()
        let useInReplies = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Use in replies")
        ).firstMatch
        XCTAssertTrue(useInReplies.waitForExistence(timeout: 8))
        useInReplies.tap()
        XCTAssertTrue(app.staticTexts["Private · This channel"].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(saved.waitForExistence(timeout: 12))
        XCTAssertEqual(saved.label, "Track each sighting.")
        app.buttons["details"].tap()
        XCTAssertTrue(app.staticTexts["Private · This channel"].waitForExistence(timeout: 8))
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
        let save = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ OR identifier == %@", "Set draft aside", "set-aside")
        ).firstMatch
        XCTAssertTrue(app.navigationBars["Add"].waitForExistence(timeout: 8))
        if !save.exists || !save.isHittable { app.swipeUp() }
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8))
        XCTAssertNotEqual(composer.value as? String, "First thought")
        app.terminate()
        app.launch()
        XCTAssertTrue(composer.waitForExistence(timeout: 12))
        XCTAssertNotEqual(composer.value as? String, "First thought")
        composer.tap()
        composer.typeText("Second thought")
        for text in ["First thought", "Second thought"] {
            app.buttons["details"].tap()
            let row = app.descendants(matching: .any).matching(identifier: "saved-draft-result").firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8))
            row.tap()
            let open = app.buttons["Save current draft and open this one"]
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
        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        details.tap()
        let prepare = app.buttons["prepare"]
        capture("07-finance", after: prepare)
        prepare.tap()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertTrue((draft.value as? String)?.contains("studio lease") == true)
        app.buttons["channels"].tap()
        let design = app.buttons["channel-Design"]
        for _ in 0..<4 where !design.isHittable { app.swipeUp(velocity: .slow) }
        capture("13-channels", after: design)
        if !design.isHittable || design.frame.maxY > app.frame.maxY - 100 { app.swipeUp() }
        design.tap()
        let role = app.staticTexts["channel-role"]
        capture("08-design", after: role)
        XCTAssertTrue(app.buttons["details"].label.contains("Design"))
        XCTAssertEqual(role.label, "Keep our visual direction consistent across the app.")
        XCTAssertFalse((draft.value as? String)?.contains("studio lease") == true)
        details.tap()
        let complete = app.buttons["Complete"]
        XCTAssertTrue(complete.waitForExistence(timeout: 8))
        complete.tap()
        XCTAssertTrue(complete.waitForNonExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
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
        for _ in 0..<4 where !finance.isHittable { app.swipeUp() }
        XCTAssertTrue(finance.waitForExistence(timeout: 8))
        finance.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertTrue((draft.value as? String)?.contains("studio lease") == true)
        XCTAssertTrue(details.waitForExistence(timeout: 8))
        details.tap()
        let history = app.buttons["All results"].firstMatch
        for _ in 0..<5 where !(history.exists && history.isHittable) { app.swipeUp() }
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        history.tap()
        let answer = app.descendants(matching: .any).matching(identifier: "saved-answer").firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 8))
        answer.tap()
        capture("10-version", after: app.descendants(matching: .any)["result-answer"].firstMatch)
    }

    @MainActor func testEmptyChannelMemoryShowsNoRecentExchanges() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        details.tap()
        let options = app.buttons["Channel options"]
        for _ in 0..<5 where !options.isHittable { app.swipeUp(velocity: .slow) }
        options.tap()
        let memory = app.buttons["Memory"]
        for _ in 0..<4 where !memory.isHittable { app.swipeUp(velocity: .slow) }
        memory.tap()
        let sharing = app.switches["Share answers with other channels"]
        XCTAssertTrue(sharing.waitForExistence(timeout: 8))
        XCTAssertEqual(sharing.value as? String, "0")
        let boundary = app.staticTexts["Only answers you select and send are shared."]
        for _ in 0..<4 where !boundary.isHittable { app.swipeUp(velocity: .slow) }
        keep("PR3-memory", after: boundary)
        let context = app.buttons["recent-context-review"]
        for _ in 0..<4 where !context.isHittable { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(context.exists)
        context.tap()
        let count = app.staticTexts["recent-context-selection"]
        XCTAssertTrue(count.waitForExistence(timeout: 8))
        XCTAssertEqual(count.label, "No recent exchanges available.")
    }
}
