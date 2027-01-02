import XCTest

final class FakeResponsesUITests: XCTestCase {
    private func fixture(_ scenario: String, action: String) async throws {
        let base = try XCTUnwrap(ProcessInfo.processInfo.environment["BLOT_FAKE_RESPONSES_URL"])
        let url = try XCTUnwrap(URL(string: base + "/s/" + scenario + "/" + action))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
    }

    @MainActor private func status(_ text: String, in app: XCUIApplication) -> XCUIElement {
        labelled(text, in: app.buttons.matching(identifier: "assignment"))
    }

    @MainActor private func launch(_ scenario: String, extra: [String] = []) throws -> XCUIApplication {
        continueAfterFailure = false
        let baseURL = try XCTUnwrap(
            ProcessInfo.processInfo.environment["BLOT_FAKE_RESPONSES_URL"],
            "No fake Responses server configured. Run scripts/e2e.sh from the repository.")
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments =
            [
                "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                "--fake-responses", baseURL + "/s/" + scenario,
            ] + extra
        app.launch()
        assertBadge(in: app.staticTexts)
        XCTAssertTrue(app.buttons["send"].waitForExistence(timeout: 12), "Test model did not load")
        return app
    }

    @MainActor private func assertBadge(in texts: XCUIElementQuery) {
        let badge = texts["test-server-badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 12))
        XCTAssertEqual(badge.label, "Test server")
    }

    @MainActor private func draft(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "draft").firstMatch
    }

    @MainActor private func type(_ text: String, in field: XCUIElement) {
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText(text)
    }

    @MainActor private func tap(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<3 {
            if element.exists, element.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists && element.isHittable, "Could not reach \(element)")
        element.tap()
    }

    @MainActor private func send(_ text: String, in app: XCUIApplication) {
        type(text, in: draft(app))
        let send = app.buttons["send"]
        XCTAssertTrue(send.isEnabled)
        send.tap()
    }

    @MainActor private func workingStop(in app: XCUIApplication) -> XCUIElement {
        let stop = app.buttons["working-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        if stop.frame.midY >= draft(app).frame.minY {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(stop.isHittable)
        return stop
    }

    @MainActor private func labelled(
        _ text: String, in elements: XCUIElementQuery, contains: Bool = true
    ) -> XCUIElement {
        elements.matching(NSPredicate(format: contains ? "label CONTAINS %@" : "label == %@", text))
            .firstMatch
    }

    @MainActor private func capture(_ scenario: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "E2E-" + scenario
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor private func startPair(_ app: XCUIApplication) {
        app.buttons["Connections and context"].tap()
        app.buttons["More"].tap()
        app.buttons["Draft actions…"].tap()
        let independent = app.buttons["Add independent review"]
        XCTAssertTrue(independent.waitForExistence(timeout: 8))
        independent.tap()
        XCTAssertTrue(app.buttons["Answer + independent review · 2 requests"].waitForExistence(timeout: 8))
        send("Compare the launch plan", in: app)
    }

    @MainActor private func assertOverlappingWorkers(_ app: XCUIApplication) {
        XCTAssertTrue(labelled("Main worker started.", in: app.staticTexts).waitForExistence(timeout: 8))
        let assignment = status(", Working,", in: app)
        XCTAssertTrue(assignment.waitForExistence(timeout: 12))
        if assignment.value as? String != "Expanded" { tap(assignment, in: app) }
        XCTAssertTrue(labelled("Review worker started.", in: app.staticTexts).waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["Stop Main answer"].exists)
        XCTAssertTrue(app.buttons["Stop Independent review"].exists)
    }

    /// Without a ChatGPT sign-in, a row opens its own page and asks for that first.
    @MainActor func testConnectorRowsAskForChatGPTFirst() throws {
        let app = try launch("streamed-answer", extra: ["--google-test-server", "--microsoft-test-server"])
        app.buttons["details"].firstMatch.tap()
        tap(app.buttons["Channel options"], in: app)
        tap(app.buttons["channel-connections"], in: app)
        for (name, title) in [("google", "Google Calendar"), ("microsoft", "Microsoft 365")] {
            let row = app.buttons["connector-" + name]
            for _ in 0..<8 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(row.label.contains("Connect"))
            row.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 8))
            XCTAssertTrue(app.staticTexts["Sign in with ChatGPT first"].waitForExistence(timeout: 8))
            app.navigationBars[title].buttons.firstMatch.tap()
        }
    }

    @MainActor func testStreamedAnswer() async throws {
        let app = try launch("streamed-answer")
        send("Show a streamed answer", in: app)
        let partial = labelled("A streamed", in: app.staticTexts)
        let complete = app.staticTexts["A streamed answer from the test server."]
        XCTAssertTrue(partial.waitForExistence(timeout: 8))
        XCTAssertFalse(complete.exists, "Expected to see the answer before it completed")
        try await fixture("streamed-answer", action: "__release/finish")
        XCTAssertTrue(complete.waitForExistence(timeout: 35))
        capture("streamed-answer", in: app)
        app.buttons["details"].tap()
        assertBadge(in: app.collectionViews.staticTexts)
        capture("streamed-answer-settings", in: app)
    }

    @MainActor private func assertAboveComposer(_ button: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(button.waitForExistence(timeout: 12))
        XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 4))
        XCTAssertLessThanOrEqual(button.frame.maxY, draft(app).frame.minY)
    }

    @MainActor private func revealLatest(in app: XCUIApplication) {
        if app.keyboards.firstMatch.exists {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            start.press(
                forDuration: 0.05,
                thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96)))
        }
        let jump = app.buttons["jump-latest"]
        if jump.exists && jump.isHittable { jump.tap() }
    }

    @MainActor func testCalendarConsentAtLargestTextSize() async throws {
        try await fixture("device-coverage", action: "__reset")
        let app = try launch(
            "device-coverage",
            extra: [
                "--device-data-tour", "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityXXXL",
            ])
        send("Check my calendar and reminders for September 22, 2026.", in: app)
        let choose = app.buttons["device-data-choose"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 12))
        capture("calendar-largest", in: app)
        assertAboveComposer(choose, in: app)
        let badge = app.staticTexts["test-server-badge"]
        XCTAssertTrue(badge.isHittable)
        XCTAssertGreaterThanOrEqual(choose.frame.minY, badge.frame.maxY)
    }

    @MainActor func testCombinedDeviceReads() async throws {
        try await fixture("device-coverage", action: "__reset")
        let app = try launch("device-coverage", extra: ["--device-data-tour"])
        func allow(_ id: String) {
            let choose = app.buttons["device-data-choose"].firstMatch
            assertAboveComposer(choose, in: app)
            capture("device-choose-" + id, in: app)
            let scope = labelled("Off until you allow it for this channel", in: app.staticTexts)
            XCTAssertGreaterThanOrEqual(BlotUITests.textContrast(scope), 4.5)
            choose.tap()
            let row = app.switches["device-data-" + id].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8))
            let control = row.switches.firstMatch
            tap(control.exists ? control : row, in: app)
            app.buttons["device-data-allow"].firstMatch.tap()
            let confirm = app.buttons["Retry this task"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 8))
            tap(confirm, in: app)
        }
        let question = "Check my calendar and reminders for September 22, 2026."
        send(question, in: app)
        allow("field")
        let partial = status("Needs you, Calendar checked · Reminders not checked", in: app)
        XCTAssertTrue(partial.waitForExistence(timeout: 12))
        let retry = app.buttons["check-reminders"]
        assertAboveComposer(retry, in: app)
        XCTAssertEqual(retry.label, "Check Reminders")
        XCTAssertFalse(app.buttons["check-calendar"].exists)
        XCTAssertFalse(labelled("Track for ", in: app.buttons).exists)
        capture("device-partial", in: app)
        retry.tap()
        allow("errands")
        let complete = status("Ready, Calendar checked · Reminders checked", in: app)
        XCTAssertTrue(complete.waitForExistence(timeout: 12))
        let calendar = labelled("Harbour shorebird survey", in: app.staticTexts)
        let reminders = app.staticTexts["Return library books."]
        let transcript = app.scrollViews["conversation-transcript"]
        let earlier = app.staticTexts["Calendar · Earlier"]
        XCTAssertTrue(earlier.exists)
        XCTAssertTrue(calendar.exists)
        XCTAssertTrue(app.staticTexts["Reminders · Now checked"].exists)
        XCTAssertTrue(reminders.exists)
        XCTAssertFalse(app.buttons["Earlier answer"].exists)
        XCTAssertFalse(retry.exists)
        capture("device-retry", in: app)
        draft(app).tap()
        if app.keyboards.firstMatch.keys.firstMatch.waitForExistence(timeout: 2) {
            let jump = app.buttons["jump-latest"]
            if jump.exists && jump.isHittable { jump.tap() }
            let space =
                draft(app).frame.minY - max(transcript.frame.minY, app.navigationBars.firstMatch.frame.maxY)
            if calendar.frame.union(reminders.frame).height <= space {
                XCTAssertTrue(calendar.isHittable && reminders.isHittable)
                XCTAssertLessThanOrEqual(reminders.frame.maxY, draft(app).frame.minY)
            }
            capture("device-retry-keyboard", in: app)
        }
        if !earlier.isHittable {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
            XCTAssertTrue(earlier.isHittable)
            capture("device-retry-earlier", in: app)
        }
        send("Show my calendar and reminders for September 22, 2026.", in: app)
        revealLatest(in: app)
        let answer = app.staticTexts["Harbour shorebird survey and Return library books."]
        for _ in 0..<4 where !answer.exists { transcript.swipeDown(velocity: .slow) }
        XCTAssertTrue(answer.waitForExistence(timeout: 12))
        capture("device-both", in: app)
    }

    @MainActor func testAnswerMenu() async throws {
        try await fixture("streamed-answer", action: "__reset")
        let app = try launch("streamed-answer")
        send("Show a streamed answer", in: app)
        try await fixture("streamed-answer", action: "__release/finish")
        let menu = app.buttons["answer-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 12))
        let open = app.buttons["open-answer"]
        XCTAssertTrue(open.isHittable)
        capture("answer-standalone", in: app)
        menu.tap()
        let more = app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Read aloud"].exists)
        XCTAssertTrue(app.buttons["Remember this"].exists)
        XCTAssertFalse(app.buttons["move-conversation"].exists)
        capture("answer-actions", in: app)
        more.tap()
        XCTAssertTrue(app.buttons["move-conversation"].waitForExistence(timeout: 5))
        for command in ["keep-updated", "Make a follow-up", "Edit a copy", "Delete"] {
            XCTAssertTrue(app.buttons[command].exists, command)
        }
        XCTAssertEqual(
            app.buttons.matching(NSPredicate(format: "label == %@", "Open on its own page")).count, 1)
        capture("more-actions", in: app)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.13)).tap()
        open.tap()
        XCTAssertTrue(app.buttons["How this was made"].waitForExistence(timeout: 8))
        try await fixture("streamed-answer", action: "__reset")
    }

    @MainActor func testClockToolRoundTrip() throws {
        let app = try launch("clock-tool")
        send("Check the clock", in: app)
        XCTAssertTrue(
            app.staticTexts["The device clock returned a UTC reading."].waitForExistence(timeout: 12))
        let assignment = app.buttons["assignment"]
        XCTAssertTrue(assignment.waitForExistence(timeout: 8))
        if assignment.value as? String != "Expanded" { tap(assignment, in: app) }
        tap(app.buttons["thread-Check the clock"], in: app)
        tap(app.buttons["How this was made"], in: app)
        XCTAssertTrue(app.staticTexts["Read device clock"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Follow-up response received"].exists)
        capture("clock-tool", in: app)
    }

    @MainActor func testIndependentReviewActionAboveComposer() async throws {
        try await fixture("two-workers", action: "__reset")
        let app = try launch("two-workers")
        startPair(app)
        XCTAssertTrue(labelled("Main worker started.", in: app.staticTexts).waitForExistence(timeout: 8))
        try await fixture("two-workers", action: "__release/finish")
        assertAboveComposer(app.buttons["weigh-answers"], in: app)
        capture("review-action", in: app)
    }

    @MainActor func testTwoConcurrentWorkers() async throws {
        try await fixture("two-workers", action: "__reset")
        let app = try launch("two-workers")
        startPair(app)
        assertOverlappingWorkers(app)
        capture("two-workers", in: app)
        try await fixture("two-workers", action: "__release/finish")
        XCTAssertTrue(
            app.staticTexts["Main worker started. Main worker finished."].waitForExistence(timeout: 20))
        XCTAssertTrue(labelled("Review worker finished.", in: app.staticTexts).waitForExistence(timeout: 10))
        XCTAssertTrue(status(", Ready,", in: app).exists)
    }

    @MainActor func testSteersOnlyOneWorker() async throws {
        let app = try launch("steer-worker")
        startPair(app)
        assertOverlappingWorkers(app)
        tap(app.buttons["assignment-menu"], in: app)
        let reply = app.buttons["Reply to Main answer"]
        XCTAssertTrue(reply.waitForExistence(timeout: 30))
        reply.tap()
        let target = app.descendants(matching: .any).matching(identifier: "composer-target").firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 8))
        XCTAssertEqual(target.label, "Reply to Main answer")
        capture("steer-worker-target", in: app)
        send("Focus on timing", in: app)
        XCTAssertTrue(target.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Main worker revised the timing check."].waitForExistence(timeout: 12))
        try await fixture("steer-worker", action: "__release/finish")
        XCTAssertTrue(
            labelled("Independent review finished.", in: app.staticTexts).waitForExistence(timeout: 35))
        XCTAssertTrue(status(", Ready,", in: app).exists)
        XCTAssertFalse(labelled("Original main answer.", in: app.staticTexts).exists)
        capture("steer-worker", in: app)
    }

    @MainActor func testRecentContextWhileWriting() async throws {
        try await fixture("second-message", action: "__reset")
        let app = try launch("second-message")
        send("Describe the tide table", in: app)
        XCTAssertTrue(labelled("First answer started.", in: app.staticTexts).waitForExistence(timeout: 8))
        app.buttons["details"].firstMatch.tap()
        tap(app.buttons["Channel options"], in: app)
        tap(app.buttons["Memory"], in: app)
        let context = app.buttons["Review recent context"]
        XCTAssertTrue(context.waitForExistence(timeout: 5))
        capture("channel-memory", in: app)
        context.tap()
        XCTAssertTrue(app.navigationBars["Recent context"].waitForExistence(timeout: 5))
        let exchange = app.switches["Describe the tide table"].firstMatch
        tap(app.buttons["Review exchange"], in: app)
        let partial = labelled("First answer started.", in: app.staticTexts)
        if !partial.exists || !partial.isHittable { app.swipeUp() }
        XCTAssertTrue(partial.exists)
        capture("recent-context", in: app)
        if !exchange.exists || !exchange.isHittable { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(exchange.exists)
        let control = exchange.switches.firstMatch
        tap(control.exists ? control : exchange, in: app)
        XCTAssertEqual(exchange.value as? String, "0")
        try await fixture("second-message", action: "__release/finish")
    }

    @MainActor func testSecondMessageSendsWhileAnswerIsWritten() async throws {
        try await fixture("second-message", action: "__reset")
        let app = try launch("second-message")
        send("Describe the tide table", in: app)
        XCTAssertTrue(labelled("First answer started.", in: app.staticTexts).waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["composer-stop"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["working-stop"].exists)

        type("Also keep it to one line", in: draft(app))
        XCTAssertEqual(draft(app).value as? String, "Also keep it to one line")
        let key = app.buttons["send"]
        XCTAssertTrue(key.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["composer-stop"].exists)
        _ = workingStop(in: app)
        capture("second-message-draft", in: app)
        key.tap()
        let answer = labelled("Second answer used both messages.", in: app.staticTexts)
        XCTAssertTrue(answer.waitForExistence(timeout: 12))
        XCTAssertEqual(draft(app).value as? String, "")
        XCTAssertTrue(app.buttons["working-stop"].exists)
        XCTAssertFalse(status(", Stopped,", in: app).exists)
        capture("second-message", in: app)
        // Finish the first stream only after the second answer has arrived.
        try await fixture("second-message", action: "__release/finish")
        let first = labelled("First answer was not stopped.", in: app.staticTexts)
        XCTAssertTrue(first.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["working-stop"].waitForNonExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(answer.waitForExistence(timeout: 12))
        XCTAssertTrue(labelled("First answer started.", in: app.staticTexts).exists)
        XCTAssertTrue(first.exists)
        for prompt in ["Describe the tide table", "Also keep it to one line"] {
            let sent = app.staticTexts.matching(NSPredicate(format: "label == %@", prompt))
            XCTAssertEqual(sent.count, 1, prompt)
        }
        XCTAssertFalse(status(", Stopped,", in: app).exists)
        XCTAssertFalse(app.buttons["working-stop"].exists)
        XCTAssertEqual(draft(app).value as? String, "")
        capture("second-message-restored", in: app)
    }

    @MainActor func testStartersInGeneralAndANewChannel() throws {
        try verifyStarters()
    }

    @MainActor func testStartersInGeneralAndANewChannelAtAX5() throws {
        try verifyStarters(ax5: true)
    }

    @MainActor private func verifyStarters(ax5: Bool = false) throws {
        let launchArguments =
            ax5 ? ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] : []
        let app = try launch("streamed-answer", extra: launchArguments)
        for title in ["Plan a trip", "Sort out this week", "Read a letter or bill for me"] {
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 8), title)
        }
        XCTAssertFalse(app.buttons["Options"].exists)
        XCTAssertEqual(
            app.navigationBars.buttons.matching(NSPredicate(format: "label == 'Channels'")).count, 1)
        let suffix = ax5 ? "-ax5" : ""
        let sort = app.buttons["Sort out this week"]
        revealStarter(sort, in: app)
        capture("general-starters" + suffix, in: app)
        sort.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(draft(app).value as? String, "Help me sort out this week. ")
        XCTAssertFalse(app.buttons["Plan a trip"].exists)
        XCTAssertFalse(status(", Working,", in: app).exists)
        draft(app).typeText("Start with Monday")
        XCTAssertEqual(draft(app).value as? String, "Help me sort out this week. Start with Monday")
        capture("general-starter-draft" + suffix, in: app)
        app.buttons["channels"].tap()
        app.buttons["New channel"].tap()
        let role = app.descendants(matching: .any).matching(identifier: "new-channel-role").firstMatch
        type("Keep track of the house.", in: role)
        let name = app.textFields["new-channel-name"]
        app.revealInReview(name)
        name.tap()
        name.typeText("Home")
        app.buttons["Create"].tap()
        XCTAssertFalse(labelled("Nothing scheduled", in: app.staticTexts).exists)
        XCTAssertEqual(app.staticTexts["channel-role"].label, "Keep track of the house.")
        for title in ["What’s due this week?", "Remind me about…", "Help me plan…"] {
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 8), title)
        }
        let reminder = app.buttons["Remind me about…"]
        revealStarter(reminder, in: app)
        capture("channel-starters" + suffix, in: app)
        reminder.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(draft(app).value as? String, "Remind me about ")
        XCTAssertFalse(app.buttons["Help me plan…"].exists)
        XCTAssertFalse(status(", Working,", in: app).exists)
        draft(app).typeText("the boiler")
        XCTAssertEqual(draft(app).value as? String, "Remind me about the boiler")
        capture("channel-starter-draft" + suffix, in: app)
    }

    @MainActor private func revealStarter(_ starter: XCUIElement, in app: XCUIApplication) {
        let transcript = app.scrollViews["conversation-transcript"]
        let composer = draft(app)
        func isVisible() -> Bool {
            starter.isHittable && starter.frame.minY >= transcript.frame.minY
                && starter.frame.maxY < composer.frame.minY - 16
        }
        for _ in 0..<6 where !isVisible() {
            let visibleHeight = min(transcript.frame.maxY, composer.frame.minY - 16) - transcript.frame.minY
            let top = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
            let upper = top.withOffset(CGVector(dx: 0, dy: visibleHeight * 0.25))
            let lower = top.withOffset(CGVector(dx: 0, dy: visibleHeight * 0.75))
            let scrollBack = starter.frame.minY < transcript.frame.minY
            let start = scrollBack ? upper : lower
            let end = scrollBack ? lower : upper
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(isVisible(), "Could not reveal \(starter)")
    }

    @MainActor func testCancelPreservesDraftOnRelaunch() async throws {
        try await fixture("cancel-draft", action: "__reset")
        let app = try launch("cancel-draft")
        send("Prepare the table", in: app)
        XCTAssertTrue(labelled("Ready to start.", in: app.staticTexts).waitForExistence(timeout: 8))
        send("Start a slow response", in: app)
        XCTAssertTrue(labelled("Slow worker started.", in: app.staticTexts).waitForExistence(timeout: 8))
        type("Keep this unsent draft", in: draft(app))
        workingStop(in: app).tap()
        XCTAssertEqual(draft(app).value as? String, "Keep this unsent draft")
        // A stop the person asked for is one calm line, not a failure.
        XCTAssertTrue(
            status("Start a slow response, Stopped, just now", in: app).waitForExistence(timeout: 8))
        XCTAssertFalse(labelled("Couldn't check", in: app.staticTexts).exists)
        XCTAssertFalse(labelled("Usage may still count", in: app.staticTexts).exists)
        capture("stopped-answer", in: app)
        app.terminate()
        app.launch()
        assertBadge(in: app.staticTexts)
        let restored = draft(app)
        XCTAssertTrue(restored.waitForExistence(timeout: 8))
        XCTAssertEqual(restored.value as? String, "Keep this unsent draft")
        XCTAssertFalse(labelled("This worker was not stopped.", in: app.staticTexts).exists)
        capture("cancel-draft", in: app)
        tap(status("Start a slow response, Stopped,", in: app), in: app)
        let details = app.buttons["How this was made"]
        if details.exists, details.frame.maxY >= restored.frame.minY { app.swipeUp() }
        tap(details, in: app)
        let usage = labelled("Usage may still count", in: app.staticTexts)
        XCTAssertTrue(usage.waitForExistence(timeout: 8))
        if usage.exists, usage.frame.maxY >= restored.frame.minY { app.swipeUp() }
        capture("stopped-receipt", in: app)
    }

    @MainActor func testKillReconcilesWorkingTaskAndPreservesDraft() async throws {
        try await fixture("cancel-draft", action: "__reset")
        let app = try launch("cancel-draft")
        send("Start a slow response", in: app)
        let partial = labelled("Slow worker started.", in: app.staticTexts)
        XCTAssertTrue(partial.waitForExistence(timeout: 12))
        type("Keep this follow-up draft", in: draft(app))
        XCTAssertEqual(draft(app).value as? String, "Keep this follow-up draft")
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(status(", Working,", in: app).exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(
            status("Interrupted on this iPhone. No automatic retry.", in: app)
                .waitForExistence(timeout: 20))
        XCTAssertTrue(partial.exists)
        XCTAssertEqual(draft(app).value as? String, "Keep this follow-up draft")
        capture("kill-relaunch", in: app)
    }

    @MainActor func testUsageLimitPausesAndResumesWithoutReplay() throws {
        let app = try launch("usage-limit")
        send("Check plan allowance", in: app)
        let limit = app.staticTexts["Test server usage limit reached"]
        XCTAssertTrue(limit.waitForExistence(timeout: 12))
        XCTAssertTrue(status(", Paused,", in: app).exists)
        XCTAssertFalse(app.buttons["send"].exists)
        capture("usage-limit", in: app)
        app.buttons["Resume requests…"].tap()
        let resume = app.alerts.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        resume.tap()
        XCTAssertTrue(limit.waitForNonExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["Plan allowance recovered."].exists)
        send("Check plan allowance again", in: app)
        XCTAssertTrue(app.staticTexts["Plan allowance recovered."].waitForExistence(timeout: 12))
        capture("usage-limit-recovered", in: app)
    }

    @MainActor func testRevocationSignsOutTestConnection() throws {
        let app = try launch("revocation")
        send("Check revoked access", in: app)
        XCTAssertTrue(app.buttons["Reconnect test server"].waitForExistence(timeout: 12))
        XCTAssertTrue(
            status(", Needs you, Test server access was revoked.", in: app)
                .waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["send"].exists)
        capture("revocation", in: app)
        app.buttons["details"].tap()
        assertBadge(in: app.collectionViews.staticTexts)
        XCTAssertTrue(app.staticTexts["Signed out"].waitForExistence(timeout: 8))
    }

    @MainActor func testReviewsInterruptedStreamBeforeRetry() throws {
        let app = try launch("review-retry")
        send("Check retry behavior", in: app)
        XCTAssertTrue(app.staticTexts["Partial answer before disconnect."].waitForExistence(timeout: 12))
        XCTAssertTrue(status(", Paused, Connection", in: app).waitForExistence(timeout: 45))
        let retry = app.buttons["Review retry"].firstMatch
        XCTAssertTrue(retry.waitForExistence(timeout: 15))
        assertAboveComposer(retry, in: app)
        capture("retry-action", in: app)
        retry.tap()
        XCTAssertTrue(app.navigationBars["Review retry"].waitForExistence(timeout: 8))
        let confirm = app.buttons["Retry this task"]
        XCTAssertTrue(confirm.exists)
        capture("review-retry", in: app)
        app.revealInReview(app.buttons["Read partial answer"])
        app.revealInReview(labelled("OpenAI receives the reviewed messages", in: app.staticTexts))
        capture("retry-bottom", in: app)
        confirm.tap()
        XCTAssertTrue(app.staticTexts["The reviewed retry completed."].waitForExistence(timeout: 12))
    }

    @MainActor func testStopsRedirectAfterDisconnectWithoutStaleOutput() async throws {
        let app = try launch("offline-stop")
        send("Check the report", in: app)
        XCTAssertTrue(
            labelled("Original partial finding.", in: app.staticTexts).waitForExistence(timeout: 15))
        tap(app.buttons["assignment-menu"], in: app)
        tap(app.buttons["reply-Check the report"], in: app)
        send("Focus on the totals", in: app)
        XCTAssertTrue(app.staticTexts["Redirected partial finding."].waitForExistence(timeout: 15))
        try await fixture("offline-stop", action: "__release/disconnect")
        let paused = status(", Paused, Connection", in: app)
        XCTAssertTrue(paused.waitForExistence(timeout: 45))
        tap(app.buttons["working-stop"], in: app)
        XCTAssertTrue(status(", Stopped,", in: app).waitForExistence(timeout: 15))
        try await fixture("offline-stop", action: "__release/finish")
        send("Check connection recovery", in: app)
        XCTAssertTrue(app.staticTexts["Connection recovered."].waitForExistence(timeout: 15))
        XCTAssertTrue(status("Check the report, Stopped,", in: app).exists)
        XCTAssertFalse(labelled("Stale original output.", in: app.staticTexts).exists)
        capture("offline-stop", in: app)
    }
}
