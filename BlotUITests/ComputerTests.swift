import XCTest

extension BlotUITests {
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
        draft.tap()
        draft.typeText("Find the opening hours")
        app.buttons["Connections and context"].tap()
        app.buttons["use-computer"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "computer-test-server").firstMatch
                .waitForExistence(timeout: 5))
        keep("computer-setup")
        app.swipeUp()
        let key = app.secureTextFields["computer-key"]
        if key.waitForExistence(timeout: 3) {
            key.tap()
            key.typeText("sk-test-server-not-a-real-key-0000")
            app.buttons["computer-connect"].tap()
        }
        let start = app.buttons["computer-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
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
        app.buttons["computer-allow-once"].tap()
        XCTAssertTrue(app.staticTexts["Ready"].waitForExistence(timeout: 40))
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "computer-answer").firstMatch.label
                .hasPrefix("Test server answer."))
        keep("computer-ready")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Ready"].waitForExistence(timeout: 12))
        XCTAssertEqual(app.staticTexts["computer-source"].label, "Test server on this Mac · not OpenAI")
    }
}
