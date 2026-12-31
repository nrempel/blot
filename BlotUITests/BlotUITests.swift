import XCTest

final class BlotUITests: XCTestCase {
    @MainActor
    func testScreenshotTour() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        func capture(_ name: String, after element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 12))
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = "BlotTour-" + name
            image.lifetime = .keepAlways
            add(image)
        }

        let studio = app.buttons["studio"]
        capture("01-channels", after: studio)
        studio.tap()
        let details = app.buttons["Review changes"]
        capture("02-conversation", after: details)
        details.tap()
        capture("03-evidence", after: app.staticTexts["8 tests passed"])
        let hold = app.buttons["Hold off"]
        if !hold.isHittable { app.swipeUp() }
        hold.tap()
        capture("04-decision", after: app.staticTexts["On hold. No pull request opened."])
    }
}
