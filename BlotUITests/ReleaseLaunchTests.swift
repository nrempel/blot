import XCTest

@MainActor final class ReleaseLaunchTests: XCTestCase {
    func testSignedOutLaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        XCTAssertTrue(app.buttons["Continue with ChatGPT"].waitForExistence(timeout: 12))
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testPopulatedWorkspaceLaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--brief-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let channel = app.buttons["details"]
        XCTAssertTrue(channel.waitForExistence(timeout: 12))
        XCTAssertTrue(channel.label.contains("Finance · Tour"), "Unexpected channel: \(channel.label)")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
