import XCTest

extension BlotUITests {
    @MainActor func testHostedProviderFixtureCards() throws {
        guard let port = ProcessInfo.processInfo.environment["BLOT_COMPUTER_TEST_SERVER"], UInt16(port) != nil
        else { throw XCTSkip("Start scripts/agents-test-server.py and pass its port.") }
        continueAfterFailure = false
        for (flag, name) in [("claude", "Claude"), ("grok", "Grok")] {
            for (kind, source) in [("run", "computer-source"), ("schedule", "job-source")] {
                let app = XCUIApplication()
                app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
                app.launchArguments = [
                    "--computer-test-server", port, "--hosted-provider-cards", "--hosted-provider-" + flag,
                    "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                ]
                if kind == "schedule" { app.launchArguments.append("--hosted-provider-schedule") }
                app.launch()
                let label = app.staticTexts[source]
                XCTAssertTrue(label.waitForExistence(timeout: 15))
                XCTAssertEqual(label.label, "Test server on this Mac · not " + name)
                XCTAssertTrue(label.isHittable)
                let screenshot = XCTAttachment(screenshot: app.screenshot())
                screenshot.name = "hosted-provider-" + flag + "-" + kind
                screenshot.lifetime = .keepAlways
                add(screenshot)
                app.terminate()
            }
        }
    }

    /// Runs only against `scripts/agents-test-server.py`, which is not OpenAI.
    /// Set `TEST_RUNNER_BLOT_COMPUTER_TEST_SERVER` to its port.
    @MainActor func testComputerTaskAgainstLocalTestServer() throws {
        guard let port = ProcessInfo.processInfo.environment["BLOT_COMPUTER_TEST_SERVER"], UInt16(port) != nil
        else { throw XCTSkip("Start scripts/agents-test-server.py and pass its port.") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--computer-test-server", port, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        app.buttons["Connections and context"].tap()
        app.buttons["use-computer"].tap()
        let prompt = app.descendants(matching: .any).matching(identifier: "computer-prompt").firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "computer-test-server").firstMatch
                .waitForExistence(timeout: 5))
        prompt.tap()
        prompt.typeText("Find the opening hours")
        app.swipeUp()
        keep("computer-setup")
        let key = app.secureTextFields["computer-key"]
        if app.buttons["computer-setup"].waitForExistence(timeout: 3) {
            let details = app.descendants(matching: .any).matching(
                NSPredicate(format: "label == %@", "How it works and what is shared")
            ).firstMatch
            app.revealInReview(details)
            let permissions = app.staticTexts["api.agents.read\napi.agents.write\napi.responses.write"]
            XCTAssertFalse(permissions.exists)
            app.buttons["computer-setup"].tap()
            XCTAssertTrue(permissions.waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["computer-copy-permissions"].label, "Copy the three permissions")
            keep("computer-permissions")
            app.buttons["computer-next-limit"].tap()
            XCTAssertTrue(app.buttons["computer-next-paste"].waitForExistence(timeout: 5))
            app.buttons["computer-next-paste"].tap()
            XCTAssertTrue(key.waitForExistence(timeout: 5))
            key.tap()
            key.typeText("sk-test-server-not-a-real-key-0000")
            app.buttons["computer-connect"].tap()
        }
        let start = app.buttons["computer-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["computer-account"].exists)
        keep("computer-connected")
        start.tap()
        let source = app.staticTexts["computer-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertEqual(source.label, "Test server on this Mac · not OpenAI")
        let alerts = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if alerts.waitForExistence(timeout: 5) { alerts.tap() }
        let origin = app.descendants(matching: .any).matching(identifier: "computer-origin").firstMatch
        XCTAssertTrue(origin.waitForExistence(timeout: 15))
        XCTAssertEqual(origin.label, "https://example.com")
        XCTAssertTrue(app.staticTexts["Needs you"].exists)
        keep("computer-needs-you")
        let limits = app.staticTexts.matching(
            NSPredicate(format: "label BEGINSWITH %@", "Access lasts for this task")
        ).firstMatch
        app.revealInReview(limits)
        XCTAssertGreaterThanOrEqual(Self.textContrast(limits), 4.5)
        XCTAssertEqual(app.buttons["computer-allow-task"].label, "Allow for this task")
        XCTAssertEqual(app.buttons["computer-deny"].label, "Deny")
        app.buttons["computer-allow-task"].tap()
        XCTAssertTrue(app.staticTexts["Ready"].waitForExistence(timeout: 40))
        XCTAssertTrue(app.staticTexts["Answer"].exists)
        XCTAssertFalse(app.staticTexts["Answer · from the web"].exists)
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "computer-answer").firstMatch.label
                .hasPrefix("Test server answer."))
        keep("computer-ready")
        XCTAssertGreaterThanOrEqual(Self.textContrast(source), 4.5)
        XCTAssertGreaterThanOrEqual(Self.textContrast(app.staticTexts["Answer"]), 4.5)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Ready"].waitForExistence(timeout: 12))
        XCTAssertEqual(app.staticTexts["computer-source"].label, "Test server on this Mac · not OpenAI")
        app.buttons["computer-stop"].tap()
        XCTAssertTrue(app.staticTexts["Delete this task from OpenAI?"].waitForExistence(timeout: 5))
        let confirm = app.buttons.matching(
            NSPredicate(format: "label == %@ AND identifier != %@", "Delete from OpenAI", "computer-stop")
        ).firstMatch
        confirm.tap()
        XCTAssertTrue(
            app.staticTexts["Deleted from OpenAI. The answer stays on this iPhone."].waitForExistence(
                timeout: 15))
        XCTAssertTrue(app.buttons["Remove card"].exists)
    }

    /// Runs only against `scripts/agents-test-server.py`, which is not OpenAI.
    /// Nothing there runs on a clock. Only Run now creates a run.
    @MainActor func testScheduledJobAgainstLocalTestServer() throws {
        guard let port = ProcessInfo.processInfo.environment["BLOT_COMPUTER_TEST_SERVER"], UInt16(port) != nil
        else { throw XCTSkip("Start scripts/agents-test-server.py and pass its port.") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--computer-test-server", port, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("Find the opening hours")
        app.buttons["Connections and context"].tap()
        app.buttons["use-computer"].tap()
        let key = app.secureTextFields["computer-key"]
        if app.buttons["computer-setup"].waitForExistence(timeout: 3) {
            app.buttons["computer-setup"].tap()
            app.buttons["computer-next-limit"].tap()
            app.buttons["computer-next-paste"].tap()
            XCTAssertTrue(key.waitForExistence(timeout: 5))
            key.tap()
            key.typeText("sk-test-server-not-a-real-key-0000")
            app.buttons["computer-connect"].tap()
        }
        let begin = app.buttons["computer-start"]
        XCTAssertTrue(begin.waitForExistence(timeout: 10))
        begin.tap()
        let alerts = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if alerts.waitForExistence(timeout: 5) { alerts.tap() }
        // No job is offered before the first success.
        XCTAssertTrue(app.buttons["computer-allow-task"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["computer-repeat"].exists)
        app.buttons["computer-allow-task"].tap()
        let offer = app.buttons["computer-repeat"]
        XCTAssertTrue(offer.waitForExistence(timeout: 40))
        app.buttons["Connections and context"].tap()
        app.buttons["repeat-computer"].tap()
        let prompt = app.descendants(matching: .any).matching(identifier: "schedule-prompt").firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        prompt.tap()
        prompt.typeText(" tomorrow")
        XCTAssertFalse(app.buttons["schedule-start"].exists)
        app.buttons["schedule-review"].tap()
        XCTAssertTrue(app.buttons["computer-start"].waitForExistence(timeout: 8))
        app.navigationBars.buttons["Not now"].tap()
        offer.tap()
        let start = app.buttons["schedule-start"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5))
        keep("schedule-sheet")
        app.swipeUp()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        let channelAlerts = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@ OR value == %@", "In Blot only", "In Blot only"))
        XCTAssertTrue(channelAlerts.firstMatch.exists)
        keep("schedule-alerts")
        start.tap()
        let state = app.staticTexts["job-state"]
        XCTAssertTrue(state.waitForExistence(timeout: 10))
        XCTAssertFalse(alerts.exists)
        app.swipeUp()
        keep("job-scheduled")
        // The server’s first manual run reports no change: a receipt and no new card.
        app.buttons["job-run-now"].tap()
        let fact = app.staticTexts["job-fact"]
        let quiet = NSPredicate(format: "label == %@", "No changes reported.")
        expectation(for: quiet, evaluatedWith: fact)
        waitForExpectations(timeout: 30)
        XCTAssertEqual(state.label, "Ready")
        keep("job-unchanged")
        app.buttons["job-more"].tap()
        app.buttons["Delete job…"].tap()
        app.swipeUp()
        app.buttons["job-delete"].tap()
        XCTAssertTrue(state.waitForNonExistence(timeout: 10))
    }
}
