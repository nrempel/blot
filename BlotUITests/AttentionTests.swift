import XCTest

extension BlotUITests {
    @MainActor func testReturnToGroupedUpdates() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--review-updates", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let summary = app.buttons["review-channel-updates"]
        XCTAssertTrue(summary.waitForExistence(timeout: 12))
        app.buttons["minimize-updates"].tap()
        let expand = app.buttons["expand-updates"]
        XCTAssertTrue(expand.waitForExistence(timeout: 5))
        XCTAssertFalse(summary.exists)
        expand.tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        summary.tap()
        let decision = app.buttons["return-update-Needs you"].firstMatch
        XCTAssertTrue(decision.waitForExistence(timeout: 5))
        XCTAssertTrue(decision.label.contains("Funnel comparison"))
        app.buttons["Done"].tap()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        summary.tap()
        XCTAssertTrue(decision.waitForExistence(timeout: 5))
        decision.tap()
        let draft = app.descendants(matching: .any).matching(identifier: "thread-draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Dismiss summary"].waitForExistence(timeout: 5))
        XCTAssertFalse(summary.exists)

        // Reading the update leaves its decision pending in Channels.
        app.buttons["channels"].tap()
        let shortcut = app.buttons["open-update-Studio"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 8))
        XCTAssertTrue(shortcut.label.contains("Funnel comparison"))
        shortcut.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Close request"].waitForExistence(timeout: 5))
    }

    @MainActor func testReturnReviewAtLargestTextSize() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--review-updates", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        let summary = app.buttons["review-channel-updates"]
        XCTAssertTrue(summary.waitForExistence(timeout: 12))
        summary.tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        let decision = app.buttons["return-update-Needs you"].firstMatch
        XCTAssertTrue(decision.waitForExistence(timeout: 5))
        for _ in 0..<4 where !decision.isHittable { app.swipeUp() }
        XCTAssertTrue(decision.isHittable)
        XCTAssertTrue(decision.label.contains("Funnel comparison"))
        decision.tap()
        let draft = app.descendants(matching: .any).matching(identifier: "thread-draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
    }
}
