import XCTest

extension BlotUITests {
    @MainActor func testSafariLoopbackDenial() {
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
        let proceed = app.alerts.buttons["Continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 8))
        proceed.tap()
        let denied = app.alerts.staticTexts["ChatGPT plan access wasn’t granted. Your draft is saved."]
        XCTAssertTrue(denied.waitForExistence(timeout: 25))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["signin"].waitForExistence(timeout: 8))
        XCTAssertEqual(draft.value as? String, "Save this draft")
    }
}
