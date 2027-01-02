import XCTest

@MainActor final class ReleaseLaunchTests: XCTestCase {
    func testSignedOutLaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        XCTAssertTrue(app.buttons["signin"].waitForExistence(timeout: 12))
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testPopulatedWorkspaceLaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--brief-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        XCTAssertTrue(app.buttons["due"].waitForExistence(timeout: 12))
        XCTAssertEqual(app.state, .runningForeground)
    }
}
