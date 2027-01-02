import XCTest

extension BlotUITests {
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
        let proceed = app.alerts.buttons["Continue"]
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
