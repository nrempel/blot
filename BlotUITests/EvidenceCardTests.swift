import XCTest

extension BlotUITests {
    @MainActor func testScreenshotTour() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--dark-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("General question")
        XCTAssertTrue(app.buttons["assignment"].waitForExistence(timeout: 5))
        app.buttons["assignment"].tap()
        let reply = app.buttons["reply-Checkout review"]
        if !reply.isHittable { app.swipeUp() }
        reply.tap()
        XCTAssertTrue(app.buttons["Clear reply"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["send"].isEnabled)
        draft.tap()
        draft.typeText("Only look at iOS")
        app.buttons["send"].tap()
        XCTAssertEqual(draft.value as? String, "General question")
        XCTAssertTrue(app.staticTexts["Only look at iOS"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Clear reply"].exists)
        let thread = app.descendants(matching: .any).matching(identifier: "thread-Checkout review").firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 8))
        if !thread.isHittable { app.swipeDown() }
        thread.tap()
        let replyDraft = app.descendants(matching: .any).matching(identifier: "thread-draft").firstMatch
        capture("01-thread", after: replyDraft)
        replyDraft.tap()
        replyDraft.typeText("What changed?")
        capture("02-reply", after: app.buttons["thread-send"])
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertEqual(draft.value as? String, "General question")
        app.buttons["channels"].tap()
        let studio = app.buttons["channel-Studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 5))
        studio.tap()
        let keep = app.buttons["Use current findings"]
        XCTAssertTrue(keep.waitForExistence(timeout: 8))
        if !keep.isHittable { app.swipeUp() }
        XCTAssertTrue(keep.waitForExistence(timeout: 5))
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

    @MainActor func testCombinedAnswers() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--comparison-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let review = app.buttons["attached-answers"]
        XCTAssertTrue(review.waitForExistence(timeout: 12))
        review.tap()
        let remove = app.buttons["remove-answer-1"]
        capture("12-compare", after: remove)
        remove.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(review.waitForExistence(timeout: 8))
        XCTAssertTrue(review.label.contains("Friends"))
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertEqual(draft.value as? String, "Where do these plans overlap?")
        XCTAssertFalse(app.buttons["assignment"].exists)

        // Verify routing without another launch or capture. The draft and the
        // remaining answer reference must survive a visit to another channel.
        app.buttons["channels"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 8))
        if !search.isHittable { app.swipeDown() }
        search.tap()
        search.typeText("shorebirds")
        let match = app.buttons["sidebar-answer"]
        XCTAssertTrue(match.waitForExistence(timeout: 8))
        XCTAssertTrue(match.label.contains("Field notes"))
        match.tap()
        let reply = app.descendants(matching: .any).matching(identifier: "thread-draft").firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["channels"].waitForExistence(timeout: 8))
        app.buttons["channels"].tap()
        let general = app.buttons["channel-General"]
        XCTAssertTrue(general.waitForExistence(timeout: 8))
        general.tap()
        XCTAssertTrue(review.waitForExistence(timeout: 8))
        XCTAssertTrue(review.label.contains("Friends"))
        XCTAssertEqual(draft.value as? String, "Where do these plans overlap?")
    }

    @MainActor func testInvestigationReturnTour() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--investigation-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        XCTAssertEqual(draft.value as? String, "Book the morning train.")
        XCTAssertFalse(app.buttons["open-channel-update"].exists)
        app.buttons["channels"].tap()
        let studio = app.buttons["channel-Studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 8))
        studio.tap()
        let overview = app.buttons["open-channel-update"]
        XCTAssertTrue(overview.waitForExistence(timeout: 8))
        XCTAssertTrue(overview.label.contains("Since you left"))
        let returned = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        returned.name = "Investigation-since-you-left"
        returned.lifetime = .keepAlways
        add(returned)
        overview.tap()
        XCTAssertTrue(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Checkout now asks"))
                .firstMatch.waitForExistence(timeout: 8))
        let evidence = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "example/studio"))
            .firstMatch
        if !evidence.isHittable { app.swipeUp() }
        XCTAssertTrue(evidence.waitForExistence(timeout: 8))
        evidence.tap()
        XCTAssertTrue(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Public GitHub (no account)"))
                .firstMatch.waitForExistence(timeout: 5))
        let sources = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        sources.name = "Investigation-partial-evidence"
        sources.lifetime = .keepAlways
        add(sources)
    }
}
