import XCTest

extension BlotUITests {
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
    }

    @MainActor func testAuthenticationSessionLoopbackDenial() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["--check-loopback-denial", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("Save this draft")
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
        XCTAssertTrue(app.buttons["signin"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["signin"].isHittable)
        XCTAssertEqual(draft.value as? String, "Save this draft")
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
