import XCTest

/// UI tests for routines and alerts. See the ownership table in docs/design.md.
extension BlotUITests {
    @MainActor func testProactiveUpdatesSettings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "--tour"]
        app.launch()

        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        details.tap()

        app.buttons["Channel options"].tap()
        let link = app.buttons["proactive-updates-link"]
        XCTAssertTrue(link.waitForExistence(timeout: 8))
        link.tap()

        let inBlotOnly = app.buttons["alerts-in-blot-only"]
        let whenNeedsMe = app.buttons["alerts-when-needs-me"]
        let whenChanges = app.buttons["alerts-when-changes"]
        XCTAssertTrue(inBlotOnly.waitForExistence(timeout: 8))
        XCTAssertTrue(whenNeedsMe.exists)
        XCTAssertTrue(whenChanges.exists)

        whenNeedsMe.tap()
        XCTAssertTrue(whenNeedsMe.isSelected)

        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "ProactiveUpdatesSettings"
        shot.lifetime = .keepAlways
        add(shot)
    }
}
