import XCTest

final class BlotUITests: XCTestCase {
    @MainActor func testDraftSurvivesConsentCancellationAndRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("Review the launch")
        app.buttons["signin"].tap()
        let cancel = app.alerts.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertEqual(draft.value as? String, "Review the launch")
        app.buttons["channels"].tap()
        let general = app.buttons["channel-General"]
        XCTAssertTrue(general.waitForExistence(timeout: 5))
        general.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        XCTAssertEqual(draft.value as? String, "Review the launch")
    }

    @MainActor func testScreenshotTour() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--dark-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        func capture(_ name: String, after element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 12))
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = "BlotTour-" + name
            image.lifetime = .keepAlways
            add(image)
        }

        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("Only look at iOS")
        capture("01-draft", after: app.buttons["assignment"])
        app.buttons["assignment"].tap()
        let reply = app.buttons["reply-Checkout review"]
        if !reply.isHittable { app.swipeUp() }
        reply.tap()
        capture("02-routing", after: app.buttons["Clear reply"])
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["Only look at iOS"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Clear reply"].exists)
        app.buttons["channels"].tap()
        let studio = app.buttons["channel-Studio"]
        capture("03-channels", after: studio)
        studio.tap()
        let keep = app.buttons["Use current findings"]
        XCTAssertTrue(keep.waitForExistence(timeout: 8))
        if !keep.isHittable { app.swipeUp() }
        capture("04-result", after: keep)
        keep.tap()
        XCTAssertFalse(keep.exists)
        XCTAssertFalse(app.buttons["Open PR"].exists)
        let reminder = app.buttons["reminder"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 5))
        if !reminder.isHittable { app.swipeUp() }
        reminder.tap()
        XCTAssertTrue(app.staticTexts["preview-only"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Set reminder"].exists)
        app.buttons["Close"].tap()
        app.buttons["channels"].tap()
        let travel = app.buttons["channel-Travel"]
        XCTAssertTrue(travel.waitForExistence(timeout: 5))
        travel.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 5))
        XCTAssertEqual(draft.value as? String, "Book the early train")
        XCTAssertFalse(app.buttons["assignment"].exists)
    }
}
