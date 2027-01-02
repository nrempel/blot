import XCTest

extension BlotUITests {
    @MainActor func testSettingsAfterReturningFromAChannel() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        for channel in ["Studio", "General"] {
            app.buttons["channels"].tap()
            app.buttons["channel-" + channel].tap()
            app.buttons["channels"].tap()
            app.buttons["settings"].tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
            let connections = app.staticTexts["Connections"]
            XCTAssertTrue(connections.waitForExistence(timeout: 5))
            XCTAssertTrue(connections.isHittable)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "SettingsAfterReturn"
            shot.lifetime = .keepAlways
            add(shot)
            connections.tap()
            XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 8))
            app.navigationBars["Connections"].buttons.firstMatch.tap()
            app.navigationBars["Settings"].buttons.firstMatch.tap()
            app.buttons["channel-General"].tap()
        }
    }

    @MainActor func testSettingsFitsAndSeparatesConnections() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--tour", "--plan-limit-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        channels.tap()
        let settings = app.buttons["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["ChatGPT account"].isHittable)
        XCTAssertTrue(app.buttons["plan-model"].exists)
        XCTAssertTrue(app.staticTexts["Using ChatGPT plan · Manage usage"].isHittable)
        XCTAssertTrue(app.staticTexts["Privacy"].isHittable)
        XCTAssertTrue(app.staticTexts["About"].isHittable)
        app.staticTexts["ChatGPT account"].tap()
        XCTAssertTrue(
            app.staticTexts["Real ChatGPT accounts aren’t available in the fictional tour."]
                .waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Sign out"].exists)
        app.navigationBars["ChatGPT accounts"].buttons["Settings"].tap()
        app.staticTexts["Connections"].tap()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["connect-github"].exists)
        XCTAssertFalse(app.buttons["your-servers"].exists)
        XCTAssertTrue(
            app.staticTexts["Real server connections aren’t available in the fictional tour."].exists)
        XCTAssertTrue(app.staticTexts["OpenAI API key (optional)"].exists)
        XCTAssertFalse(app.buttons["Add API key"].exists)
    }

    @MainActor func testSettingsAddsAndRemovesAPIKey() throws {
        guard let port = ProcessInfo.processInfo.environment["BLOT_COMPUTER_TEST_SERVER"], UInt16(port) != nil
        else { throw XCTSkip("Start scripts/agents-test-server.py and pass its port.") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--computer-test-server", port, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        channels.tap()
        let settings = app.buttons["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        app.staticTexts["Connections"].tap()
        let addKey = app.buttons["Add API key"]
        XCTAssertTrue(addKey.waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Saved on this iPhone"].exists)
        XCTAssertFalse(app.buttons["Remove key"].exists)
        addKey.tap()

        let key = app.secureTextFields["computer-key"]
        XCTAssertTrue(key.waitForExistence(timeout: 8))
        key.tap()
        key.typeText("invalid")
        app.buttons["computer-connect"].tap()
        XCTAssertTrue(
            app.staticTexts[
                "That doesn’t look like an OpenAI API key. Keys start with sk-. Never paste a ChatGPT password or token."
            ].waitForExistence(timeout: 5))
        key.tap()
        key.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "invalid".count))
        key.typeText("sk-test-server-not-a-real-key-0000")
        app.buttons["computer-connect"].tap()

        let saved = app.staticTexts["Saved on this iPhone"]
        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Use a computer"].exists)
        XCTAssertFalse(addKey.exists)
        let remove = app.buttons["Remove key"]
        remove.tap()
        let confirm = app.buttons["computer-delete-confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        app.buttons["Keep key"].tap()
        XCTAssertTrue(saved.exists)
        remove.tap()
        confirm.tap()
        XCTAssertTrue(addKey.waitForExistence(timeout: 8))
        XCTAssertFalse(saved.exists)
    }

    @MainActor func testAuthenticationSessionLoopbackDenial() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--signed-out", "--check-loopback-denial", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        assertSignedOutGate(app)
        app.buttons["signin"].tap()
        let proceed = app.buttons["consent-continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 8))
        proceed.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let authentication = springboard.alerts.containing(
            NSPredicate(format: "label CONTAINS[c] %@", "to sign in")
        ).firstMatch
        XCTAssertTrue(authentication.waitForExistence(timeout: 8))
        tapAuthenticationButton("Continue", in: authentication, through: app)
        let denied = app.alerts.staticTexts["ChatGPT plan access wasn’t granted. Your draft is saved."]
        XCTAssertTrue(denied.waitForExistence(timeout: 25))
        app.alerts.buttons["OK"].tap()
        assertSignedOutGate(app)
        XCTAssertTrue(app.buttons["signin"].isHittable)
    }

    @MainActor func tapAuthenticationButton(
        _ label: String, in alert: XCUIElement, through app: XCUIApplication
    ) {
        let button = alert.buttons[label]
        XCTAssertTrue(button.exists)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(
            CGVector(dx: button.frame.midX - app.frame.minX, dy: button.frame.midY - app.frame.minY)
        )
        .tap()
    }
}
