import XCTest

extension BlotUITests {
    @MainActor func testSafariLoopbackDenial() {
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
        let denied = app.alerts.staticTexts["ChatGPT plan access wasn’t granted. Your draft is saved."]
        XCTAssertTrue(denied.waitForExistence(timeout: 25))
        app.alerts.buttons["OK"].tap()
        assertSignedOutGate(app)
    }
}
