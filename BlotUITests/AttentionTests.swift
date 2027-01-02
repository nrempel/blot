import XCTest

extension BlotUITests {
    @MainActor func testLostAccessOffersReconnectOrSkip() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        app.buttons["assignment-menu"].tap()
        app.buttons["reply-Checkout review"].tap()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        draft.tap()
        draft.typeText("Only look at iOS")
        app.buttons["send"].tap()
        app.buttons["channels"].tap()
        let decision = app.buttons["attention-item"].firstMatch
        XCTAssertTrue(decision.label.contains("Analytics access expired"))
        decision.tap()
        let reconnect = app.buttons["reconnect-access"]
        XCTAssertTrue(reconnect.waitForExistence(timeout: 8))
        if !reconnect.isHittable { app.swipeUp() }
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "LostAccess"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertFalse(app.buttons["Close request"].exists)
        reconnect.tap()
        XCTAssertTrue(app.staticTexts["Demo only. There is nothing to reconnect in the tour."].exists)
        let skip = app.buttons["skip-part"]
        if !skip.isHittable || skip.frame.maxY > app.frame.height * 0.7 { app.swipeUp() }
        skip.tap()
        XCTAssertTrue(reconnect.waitForNonExistence(timeout: 5))
    }

    @MainActor func testOpeningWorkerResultLeavesOnlyTheDecision() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--review-updates", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let channels = app.buttons["channels"]
        channels.tap()
        let rows = app.buttons.matching(identifier: "attention-item")
        XCTAssertTrue(app.staticTexts["Since you left"].waitForExistence(timeout: 8))
        XCTAssertEqual(rows.count, 2)
        rows.element(boundBy: 1).tap()
        XCTAssertTrue(
            app.staticTexts["The latest checkout adds a confirmation step."].waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
        channels.tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.firstMatch.label.contains("Trial figures are missing"))
        XCTAssertFalse(app.staticTexts["Since you left"].exists)
    }

    @MainActor func testReturnToGroupedUpdates() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--review-updates", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()

        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        XCTAssertEqual(channels.value as? String, "1 need you")
        channels.tap()
        let rows = app.buttons.matching(identifier: "attention-item")
        let decision = rows.matching(NSPredicate(format: "label CONTAINS %@", "Trial figures are missing"))
            .firstMatch
        XCTAssertTrue(decision.waitForExistence(timeout: 8))
        XCTAssertTrue(decision.label.contains("Studio"))
        XCTAssertTrue(app.staticTexts["Needs you"].exists)
        XCTAssertTrue(app.staticTexts["Since you left"].exists)
        XCTAssertEqual(rows.count, 2)
        XCTAssertFalse(app.switches["needs-you"].exists)
        for heading in ["Working", "Scheduled", "Catch Up"] {
            XCTAssertFalse(app.staticTexts[heading].exists)
        }

        let markSeen = app.buttons["Mark all seen"]
        for _ in 0..<4 where !markSeen.isHittable { app.swipeUp() }
        XCTAssertTrue(markSeen.isHittable)
        markSeen.tap()
        XCTAssertTrue(markSeen.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Since you left"].exists)
        XCTAssertEqual(rows.count, 1)

        let studio = app.buttons["channel-Studio"]
        for _ in 0..<5 where !studio.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(studio.isHittable)
        XCTAssertTrue(studio.label.contains("Needs review · 1"))
        XCTAssertFalse(studio.label.contains("Trial figures are missing"))
        for _ in 0..<4 where !decision.isHittable { app.swipeDown() }
        keep("PR4-needs-you", after: decision)
        decision.tap()
        let close = app.buttons["Close request"]
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()

        // Reading the worker thread leaves its decision pending in Channels.
        XCTAssertTrue(channels.waitForExistence(timeout: 8))
        channels.tap()
        XCTAssertTrue(decision.waitForExistence(timeout: 8))
        XCTAssertEqual(rows.count, 1)
    }

    @MainActor func testReturnReviewAtLargestTextSize() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--review-updates", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()

        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        channels.tap()
        let studio = app.buttons["channel-Studio"]
        for _ in 0..<5 where !studio.isHittable { app.swipeUp() }
        XCTAssertTrue(studio.isHittable)
        studio.tap()

        let pill = app.buttons["attention-pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 8))
        XCTAssertEqual(pill.label, "1 needs you")
        pill.tap()
        XCTAssertTrue(pill.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.navigationBars["Channels"].exists)
        XCTAssertFalse(app.buttons["review-channel-updates"].exists)

        channels.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        search.tap()
        search.typeText("Trial figures")
        let decision = app.buttons["attention-item"].firstMatch
        XCTAssertTrue(decision.waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons.matching(identifier: "attention-item").count, 1)
        XCTAssertTrue(decision.label.contains("Trial figures are missing"))
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            search.typeText("\n")
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        }
        app.revealInReview(decision)
        XCTAssertTrue(decision.isHittable)
        decision.tap()
        XCTAssertTrue(app.buttons["Close request"].waitForExistence(timeout: 8))
    }
}
