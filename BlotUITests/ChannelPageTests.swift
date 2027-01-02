import XCTest

extension XCTestCase {
    @MainActor func openChannelContext(in app: XCUIApplication) {
        let actions = app.buttons["channel-more-menu"]
        XCTAssertTrue(actions.waitForExistence(timeout: 8))
        actions.tap()
        app.buttons["More"].tap()
        app.buttons["Context & memory"].tap()
        XCTAssertTrue(app.navigationBars["Context & memory"].waitForExistence(timeout: 8))
    }
}

extension BlotUITests {
    @MainActor func testChannelStarterOnlyFillsDraft() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        details.tap()
        let starter = app.buttons["Help me plan my week"]
        for _ in 0..<4 where !starter.isHittable { app.swipeUp() }
        keep("channel-empty", after: starter)
        XCTAssertFalse(app.buttons["All reminders"].exists)
        XCTAssertFalse(app.buttons["All recent"].exists)
        starter.tap()
        let draft = app.descendants(matching: .any)["draft"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertEqual(draft.value as? String, "Help me plan my week")
    }

    @MainActor func testChannelFactCanBeAddedAndForgotten() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        details.tap()
        let add = app.textFields["channel-add-fact"]
        for _ in 0..<5 where !add.isHittable { app.swipeUp() }
        XCTAssertTrue(add.isHittable)
        add.tap()
        add.typeText("I like taking the train")
        app.buttons["Add"].tap()
        let fact = app.buttons["I like taking the train"]
        XCTAssertTrue(fact.waitForExistence(timeout: 8))
        fact.swipeLeft()
        app.buttons["Forget"].tap()
        XCTAssertTrue(fact.waitForNonExistence(timeout: 8))
    }

    @MainActor func testSmallChannelCanSearchRecentAnswers() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--brief-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        details.tap()
        let history = app.buttons["All recent"]
        app.revealInReview(history)
        history.tap()
        XCTAssertTrue(app.navigationBars["All recent"].waitForExistence(timeout: 8))
        let search = app.searchFields["Search answers and files"]
        if !search.exists { app.swipeDown() }
        XCTAssertTrue(search.waitForExistence(timeout: 8))
    }

    @MainActor func testCustomChannelCreatesOnReturn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        channels.tap()
        app.buttons["New channel"].tap()
        let create = app.buttons["Create"]
        let role = app.textFields["new-channel-role"]
        XCTAssertTrue(role.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(create.isEnabled)
        XCTAssertFalse(app.textFields["new-channel-name"].exists)
        role.tap()
        role.typeText("Plan a trip to Japan")
        XCTAssertTrue(create.isEnabled)
        let icon = app.buttons["new-channel-icon"]
        let name = app.textFields["new-channel-name"]
        XCTAssertEqual(name.placeholderValue, "Trip to Japan")
        XCTAssertEqual(icon.value as? String, "Trip")
        keep("new-channel-typed", after: icon)
        icon.tap()
        let camera = app.buttons["channel-icon-camera.fill"]
        app.revealInReview(camera)
        camera.tap()
        XCTAssertEqual(icon.value as? String, "Photos")
        role.tap()
        role.typeText("\n")
        XCTAssertTrue(app.staticTexts["channel-role"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["details"].label.contains("Trip to Japan"))
        app.buttons["details"].tap()
        XCTAssertEqual(app.buttons["edit-channel-icon"].value as? String, "Photos")
    }

    @MainActor func testOneTapChannelPresetAndIconEdit() {
        verifyChannelPreset()
    }

    @MainActor func testOneTapChannelPresetAtAX5() {
        verifyChannelPreset(ax5: true)
    }

    @MainActor private func verifyChannelPreset(ax5: Bool = false) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if ax5 {
            app.launchArguments += [
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
            ]
        }
        app.launch()
        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        for name in ["Trip", "Trip 2"] {
            channels.tap()
            app.buttons["New channel"].tap()
            let role = app.textFields["new-channel-role"]
            XCTAssertTrue(role.waitForExistence(timeout: 5))
            let keyboard = app.keyboards.firstMatch
            XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
            let choice = app.buttons["channel-preset-airplane"]
            XCTAssertTrue(choice.isHittable)
            XCTAssertLessThanOrEqual(choice.frame.maxY, keyboard.frame.minY)
            if name == "Trip" {
                keep("new-channel-\(ax5 ? "ax5" : "default")", after: choice)
            }
            choice.tap()
            let purpose = app.staticTexts["channel-role"]
            XCTAssertTrue(purpose.waitForExistence(timeout: 8))
            XCTAssertEqual(purpose.label, "Bookings, packing, and plans")
            XCTAssertTrue(app.buttons["details"].label.contains(name))
        }
        app.buttons["details"].tap()
        let icon = app.buttons["edit-channel-icon"]
        XCTAssertTrue(icon.waitForExistence(timeout: 8))
        XCTAssertEqual(icon.value as? String, "Trip")
        icon.tap()
        let home = app.buttons["channel-icon-house.fill"]
        app.revealInReview(home)
        home.tap()
        XCTAssertEqual(icon.value as? String, "Home")
        app.terminate()
        app.launch()
        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        details.tap()
        XCTAssertTrue(icon.waitForExistence(timeout: 8))
        XCTAssertEqual(icon.value as? String, "Home")
    }

    @MainActor func testEmptyRemindersStartsDraft() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.buttons["details"].waitForExistence(timeout: 12))
        app.buttons["details"].tap()
        app.buttons["channel-more-menu"].tap()
        app.buttons["More"].tap()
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
        let purpose = app.descendants(matching: .any)["channel-purpose"].firstMatch
        XCTAssertTrue(purpose.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        purpose.tap()
        purpose.typeText("Keep track of my reading")
        app.buttons["Save"].tap()
        XCTAssertTrue(helper.waitForExistence(timeout: 8))
        XCTAssertEqual(helper.label, "Keep track of my reading")
        helper.tap()
        app.buttons["Cancel"].tap()
        XCTAssertTrue(helper.waitForExistence(timeout: 8))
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
        XCTAssertTrue(app.buttons["describe-channel"].waitForExistence(timeout: 8))
        openChannelContext(in: app)
        XCTAssertTrue(
            app.staticTexts["Sent to OpenAI with your messages in this channel."]
                .waitForExistence(timeout: 8))
        app.buttons["Role options"].tap()
        let useInReplies = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Use in replies")
        ).firstMatch
        XCTAssertTrue(useInReplies.waitForExistence(timeout: 8))
        useInReplies.tap()
        XCTAssertTrue(app.staticTexts["Private · Not sent with your messages."].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(saved.waitForExistence(timeout: 12))
        XCTAssertEqual(saved.label, "Track each sighting.")
        app.buttons["details"].tap()
        openChannelContext(in: app)
        XCTAssertTrue(app.staticTexts["Private · Not sent with your messages."].waitForExistence(timeout: 8))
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
        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        details.tap()
        openChannelContext(in: app)
        let prepare = app.buttons["prepare"]
        for _ in 0..<5 where !prepare.isHittable { app.swipeUp() }
        capture("07-finance", after: prepare)
        prepare.tap()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertTrue((draft.value as? String)?.contains("studio lease") == true)
        app.buttons["channels"].tap()
        let design = app.buttons["channel-Design"]
        app.revealInReview(design)
        capture("13-channels", after: design)
        if !design.isHittable || design.frame.maxY > app.frame.maxY - 100 { app.swipeUp() }
        design.tap()
        let role = app.staticTexts["channel-role"]
        capture("08-design", after: role)
        XCTAssertTrue(app.buttons["details"].label.contains("Design"))
        XCTAssertEqual(role.label, "Keep our visual direction consistent across the app.")
        XCTAssertFalse((draft.value as? String)?.contains("studio lease") == true)
        details.tap()
        let complete = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Complete "))
            .firstMatch
        for _ in 0..<4 where !complete.isHittable { app.swipeUp() }
        XCTAssertTrue(complete.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Snooze Review the first-run experience"].exists)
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
        app.revealInReview(finance)
        XCTAssertTrue(finance.waitForExistence(timeout: 8))
        for _ in 0..<4 where !finance.isHittable { app.swipeUp() }
        finance.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertTrue((draft.value as? String)?.contains("studio lease") == true)
        XCTAssertTrue(details.waitForExistence(timeout: 8))
        details.tap()
        let answer = app.descendants(matching: .any).matching(identifier: "saved-answer").firstMatch
        for _ in 0..<5 where !answer.isHittable { app.swipeUp() }
        XCTAssertTrue(answer.waitForExistence(timeout: 8))
        answer.tap()
        capture("10-version", after: app.descendants(matching: .any)["result-answer"].firstMatch)
    }
}
