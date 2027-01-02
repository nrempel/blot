import XCTest

extension BlotUITests {
    @MainActor func testPlanRecoveryAtLargestTextSize() {
        continueAfterFailure = false
        for (fixture, reason, action, confirmation) in [
            ("--plan-limit-tour", "Usage limit reached", "Resume", "Resume plan requests?"),
            (
                "--plan-access-tour", "This workspace isn’t eligible for ChatGPT plan use",
                "Check access…", "Check access?"
            ),
        ] {
            let app = XCUIApplication()
            app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
            app.launchArguments = [
                "--tour", fixture, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
            ]
            app.launch()
            let title = app.staticTexts[reason]
            let button = app.buttons[action]
            let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 12))
            XCTAssertFalse(app.staticTexts["plan-retry-wait"].exists)
            // Accessibility labels stay complete even when a single row truncates both views.
            XCTAssertLessThanOrEqual(title.frame.maxY, button.frame.minY)
            XCTAssertLessThanOrEqual(button.frame.maxY, draft.frame.minY)
            for control in [title, button, draft] {
                XCTAssertTrue(app.frame.contains(control.frame))
                XCTAssertTrue(control.isHittable)
            }
            button.tap()
            let alert = app.alerts[confirmation]
            XCTAssertTrue(alert.waitForExistence(timeout: 5))
            if fixture == "--plan-access-tour" {
                for label in ["Choose account", "Check"] {
                    XCTAssertTrue(alert.buttons[label].isHittable, label)
                }
            }
            let cancel = alert.buttons["Cancel"]
            XCTAssertTrue(cancel.exists)
            // On SE, XCTest can hit the button's top edge while its label is still offscreen.
            let viewport = alert.frame.intersection(app.frame)
            if fixture != "--plan-access-tour", !viewport.contains(cancel.frame) {
                alert.scrollViews.containing(.button, identifier: "Cancel").firstMatch.swipeUp()
            }
            XCTAssertTrue(viewport.contains(cancel.frame))
            XCTAssertTrue(cancel.isHittable)
            cancel.tap()
            XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
            XCTAssertTrue(button.isHittable)
            app.terminate()
        }
    }

    @MainActor func testEmptyComposerAtLargestTextSize() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--synthetic-stream-recovery", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()

        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        let add = app.buttons["composer-add"]
        let voice = app.buttons["header-voice-mode"]
        let send = app.buttons["send"]
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        let welcome = app.alerts["You’re using your ChatGPT plan"]
        if welcome.waitForExistence(timeout: 3) {
            welcome.buttons["Got it"].tap()
            XCTAssertTrue(welcome.waitForNonExistence(timeout: 5))
        }
        XCTAssertEqual(draft.placeholderValue, "Message Blot")
        XCTAssertTrue(draft.isHittable)
        XCTAssertFalse(send.isEnabled)
        let dictate = app.buttons["dictate"]
        let controls = dictate.exists ? [add, dictate, send] : [add, send]
        XCTAssertTrue(voice.isHittable)
        XCTAssertLessThanOrEqual(voice.frame.maxY, draft.frame.minY)
        for control in controls {
            XCTAssertTrue(control.isHittable)
            XCTAssertTrue(app.frame.contains(control.frame))
            XCTAssertLessThanOrEqual(draft.frame.maxY, control.frame.minY)
        }
        XCTAssertGreaterThanOrEqual(draft.frame.width, send.frame.maxX - add.frame.minX - 16)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "ComposerEmpty-LargestText"
        screenshot.lifetime = .keepAlways
        self.add(screenshot)

        add.tap()
        XCTAssertTrue(app.navigationBars["Add"].waitForExistence(timeout: 5))
        app.revealInReview(app.buttons["Attach from Files"])
    }

    @MainActor func testPlanLimitWaitsForProviderReset() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--plan-limit-tour", "--plan-retry-after-tour"]
        app.launch()
        let reset = app.staticTexts["plan-retry-wait"]
        XCTAssertTrue(reset.waitForExistence(timeout: 12))
        XCTAssertTrue(reset.label.hasPrefix("Try again after "))
        XCTAssertFalse(app.buttons["resume-plan"].isEnabled)
        XCTAssertTrue(app.descendants(matching: .any)["Manage usage"].firstMatch.isHittable)
        keep("Usage limit — provider reset", after: reset)
    }

    /// Developer sources stay under More until the draft names one.
    @MainActor func testAddSheetLeadsWithPersonalSources() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--synthetic-stream-recovery", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        app.buttons["composer-add"].tap()
        let paste = app.buttons["paste-link"]
        keep("Add-empty", after: app.buttons["Photo library"])
        for _ in 0..<4 where !paste.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(paste.exists)
        XCTAssertFalse(app.buttons["Keep going when I close Blot"].exists)
        let github = app.buttons["Public GitHub"]
        let more = app.staticTexts["More"]
        let docs = app.buttons["OpenAI Docs"]
        for _ in 0..<6 where !(docs.exists && docs.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(docs.isHittable)
        XCTAssertFalse(app.buttons["Keep going when I close Blot"].exists)
        XCTAssertTrue(more.exists)
        XCTAssertGreaterThan(github.frame.minY, more.frame.minY)
        keep("Add-empty-more", after: github)
        app.buttons["Done"].tap()

        draft.tap()
        draft.typeText("What changed in https://github.com/example/project")
        app.buttons["composer-add"].tap()
        XCTAssertTrue(app.buttons["Photo library"].waitForExistence(timeout: 8))
        let earlier = app.buttons["Earlier answer"]
        for _ in 0..<8 where !(github.exists && earlier.exists) { app.swipeUp(velocity: .slow) }
        XCTAssertLessThan(github.frame.minY, earlier.frame.minY)
        XCTAssertFalse(more.exists && more.frame.minY < github.frame.minY)
        keep("Add-link", after: github)
    }

    @MainActor func testDraftSurvivesChannelSwitchAndRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--synthetic-stream-recovery", "--verify-web-search",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("Review the launch")
        XCTAssertTrue(app.buttons["send"].isEnabled)
        XCTAssertEqual(draft.value as? String, "Review the launch")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let add = app.buttons["composer-add"]
        add.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        let search = app.buttons["Search the web…"]
        for _ in 0..<4 where !(search.exists && search.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(search.isHittable)
        search.tap()
        let cancel = app.buttons["consent-cancel"]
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
        add.tap()
        XCTAssertTrue(app.buttons["Attach from Files"].waitForExistence(timeout: 8))
        let move = app.buttons["New channel from draft"]
        for _ in 0..<3 where !move.isHittable { app.swipeUp() }
        XCTAssertTrue(move.isHittable)
        move.tap()
        let name = app.textFields["new-channel-name"]
        capture("11-create", after: name)
        let keyboard = app.keyboards.firstMatch
        if !keyboard.waitForExistence(timeout: 3) {
            name.tap()
            XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
        }
        name.typeText("Launch")
        app.buttons["Create"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 8))
        XCTAssertTrue(app.buttons["details"].label.contains("Launch"))
        XCTAssertEqual(draft.value as? String, "Review the launch")
        XCTAssertTrue(app.buttons["send"].exists)
        app.buttons["channels"].tap()
        XCTAssertTrue(general.waitForExistence(timeout: 8))
        general.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertNotEqual(draft.value as? String, "Review the launch")
    }

    @MainActor func testSignedOutGateSurvivesConsentCancellationAndRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["--signed-out", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        assertSignedOutGate(app)
        app.buttons["signin"].tap()
        let cancel = app.buttons["consent-cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["consent-continue"].exists)
        cancel.tap()
        assertSignedOutGate(app)
        app.terminate()
        app.launch()
        assertSignedOutGate(app)
    }

    @MainActor func testSignedOutGateAndConsentAtLargestTextSize() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--signed-out", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        assertSignedOutGate(app)
        let signIn = app.buttons["signin"]
        keep("SignIn-LargestText")
        XCTAssertTrue(app.frame.contains(signIn.frame))
        // The old compact capsule cut into the outer letters even though its AX label was complete.
        XCTAssertGreaterThanOrEqual(signIn.frame.width, app.frame.width - 2 * 24)
        signIn.tap()

        let proceed = app.buttons["consent-continue"]
        let cancel = app.buttons["consent-cancel"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["What is sent"].exists)
        let billing = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Browser tasks are extra")
        ).firstMatch
        // Drag within the list, above the fixed actions. At maximum size the note spans screens.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        for _ in 0..<20 {
            if billing.exists && billing.frame.maxY <= proceed.frame.minY { break }
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(billing.exists)
        XCTAssertGreaterThan(billing.frame.maxY, app.navigationBars.firstMatch.frame.maxY)
        XCTAssertLessThanOrEqual(billing.frame.maxY, proceed.frame.minY)
        XCTAssertTrue(proceed.isHittable)
        XCTAssertTrue(cancel.isHittable)
        keep("SignIn-Billing-LargestText")
        cancel.tap()
        assertSignedOutGate(app)
    }

    @MainActor func testLocalStopWithoutAnActiveTaskPreservesDraft() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--synthetic-stream-recovery", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("Stop")
        let stop = app.buttons["send"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertEqual(stop.label, "Stop task")
        stop.tap()
        XCTAssertTrue(
            app.alerts.staticTexts["Nothing is running in this channel."].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        XCTAssertEqual(draft.value as? String, "Stop")
        XCTAssertFalse(app.buttons["assignment"].exists)
    }

    @MainActor private func checkComposerStop(
        screenshot name: String, options: [String] = [], checkScrolling: Bool = false
    ) {
        let app = XCUIApplication()
        app.launchArguments =
            ["--tour", "--stream-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            + options
        app.launch()

        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("Tides?")
        let send = app.buttons["send"]
        send.tap()

        let stop = app.buttons["composer-stop"]
        let writing = app.buttons["assignment"]
        XCTAssertTrue(stop.waitForExistence(timeout: 8))
        XCTAssertEqual(stop.label, "Stop answer")
        XCTAssertFalse(send.exists)
        let transcript = app.scrollViews["conversation-transcript"]
        let jump = app.buttons["jump-latest"]
        func scrollUp() {
            let start = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
            let end = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.30))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        if checkScrolling {
            XCTAssertTrue(writing.waitForExistence(timeout: 8))
            scrollUp()
            XCTAssertTrue(jump.waitForExistence(timeout: 5))
            XCTAssertTrue(stop.isHittable)
            jump.tap()
            XCTAssertTrue(jump.waitForNonExistence(timeout: 5))
        }

        draft.tap()
        draft.typeText("Friday?")
        XCTAssertFalse(stop.exists)
        XCTAssertTrue(send.isHittable)
        let rowStop = app.buttons["working-stop"]
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.exists)
        XCTAssertTrue(rowStop.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertLessThanOrEqual(rowStop.frame.maxY, keyboard.frame.minY)
        XCTAssertEqual(rowStop.label, "Stop Tides?")
        capture(name, after: rowStop)
        rowStop.tap()

        XCTAssertTrue(rowStop.waitForNonExistence(timeout: 5))
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCTAssertTrue(send.isEnabled)
        XCTAssertEqual(draft.value as? String, "Friday?")
        XCTAssertTrue(writing.label.contains(", Stopped,"))
        if checkScrolling {
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.23))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.96))
            start.press(forDuration: 0.05, thenDragTo: end)
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
            send.tap()
            XCTAssertTrue(stop.waitForExistence(timeout: 8))
            XCTAssertTrue(jump.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.buttons.matching(identifier: "assignment").element(boundBy: 1).isHittable)

            app.buttons["details"].tap()
            let history = app.buttons["work-history"]
            for _ in 0..<5 where !(history.exists && history.isHittable) { app.swipeUp() }
            XCTAssertTrue(history.waitForExistence(timeout: 8))
            history.tap()
            let savedAnswer = app.descendants(matching: .any).matching(identifier: "saved-answer").firstMatch
            XCTAssertTrue(savedAnswer.waitForExistence(timeout: 8))
            savedAnswer.tap()
            app.buttons["answer-version"].tap()
            let show = app.descendants(matching: .any).matching(
                NSPredicate(format: "label == %@", "Show in conversation")
            ).firstMatch
            XCTAssertTrue(show.waitForExistence(timeout: 8))
            show.tap()
            XCTAssertTrue(jump.waitForExistence(timeout: 5))
            XCTAssertTrue(stop.exists)
            jump.tap()
            XCTAssertTrue(jump.waitForNonExistence(timeout: 5))
        }
    }

    @MainActor func testComposerStopWhileStreamingKeepsDraft() {
        continueAfterFailure = false
        checkComposerStop(screenshot: "ComposerStop-Default", checkScrolling: true)
    }

    @MainActor func testComposerStopAtLargestTextSize() {
        continueAfterFailure = false
        checkComposerStop(
            screenshot: "ComposerStop-LargestText",
            options: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    }

    @MainActor func testComposerStopInDarkMode() {
        continueAfterFailure = false
        checkComposerStop(screenshot: "ComposerStop-Dark", options: ["--dark-tour"])
    }

    @MainActor func testComposerTargetAndDraftContinuity() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("General question")

        let menu = app.buttons["assignment-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let reply = app.buttons["reply-Checkout review"]
        let target = app.descendants(matching: .any).matching(identifier: "composer-target").firstMatch
        let clear = app.buttons["clear-reply"]
        let send = app.buttons["send"]
        menu.tap()
        reply.tap()
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertEqual(target.label, "Reply to Checkout review")
        XCTAssertTrue(clear.exists)
        XCTAssertEqual(clear.label, "Clear reply")
        XCTAssertEqual(send.label, "Send to Checkout review")
        XCTAssertFalse(send.isEnabled)

        draft.tap()
        draft.typeText("Only look at iOS")
        let targeted = XCTAttachment(screenshot: app.screenshot())
        targeted.name = "Composer targeting Checkout review"
        targeted.lifetime = .keepAlways
        add(targeted)
        clear.tap()
        XCTAssertTrue(target.waitForNonExistence(timeout: 5))
        XCTAssertEqual(draft.value as? String, "General question")
        XCTAssertEqual(send.label, "Send")
        let cleared = XCTAttachment(screenshot: app.screenshot())
        cleared.name = "Blot draft restored after clearing reply"
        cleared.lifetime = .keepAlways
        add(cleared)

        menu.tap()
        reply.tap()
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertEqual(draft.value as? String, "Only look at iOS")
        send.tap()
        XCTAssertTrue(target.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Only look at iOS"].waitForExistence(timeout: 5))
        XCTAssertEqual(draft.value as? String, "General question")
    }

    @MainActor func testPublicReviewTour() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--source-tour", "--synthetic-stream-recovery", "-AppleLanguages", "(en)", "-AppleLocale",
            "en_US",
        ]
        app.launch()

        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        capture("03-general", after: draft)
        app.buttons["ink-companion"].tap()
        XCTAssertFalse(app.buttons["assignment"].exists)
        draft.tap()
        draft.typeText("What changed since Friday? https://github.com/studio/ios")
        let suggestion = app.buttons["suggested-source"]
        capture("04-suggestion", after: suggestion)
        suggestion.tap()
        let preview = app.buttons["preview-commits"]
        capture("05-permission", after: preview)
        XCTAssertEqual(preview.label, "Show changes in studio/ios")
        XCTAssertTrue(app.datePickers["changes-from"].exists)
        XCTAssertTrue(app.datePickers["changes-through"].exists)
        XCTAssertTrue(app.staticTexts["Reads public commits from GitHub. No account used."].exists)
        app.buttons["Change repository"].tap()
        XCTAssertEqual(app.textFields["public-repo"].value as? String, "studio/ios")
        preview.tap()
        let item = app.buttons["include-b735aac0"]
        XCTAssertTrue(item.waitForExistence(timeout: 8))
        if !item.isHittable { app.swipeUp() }
        item.tap()
        let attach = app.buttons["attach-commits"]
        XCTAssertTrue(attach.waitForExistence(timeout: 5))
        XCTAssertTrue(attach.label.contains("2"))
        capture("06-selection", after: attach)
        attach.tap()
        let selection = app.buttons["selection"]
        XCTAssertTrue(selection.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(selection.waitForExistence(timeout: 12))
        selection.tap()
        XCTAssertTrue(app.buttons["include-a839f024"].waitForExistence(timeout: 5))
        XCTAssertFalse(item.exists)
        XCTAssertFalse(app.buttons["assignment"].exists)
    }

    @MainActor func testSelectByTitleBeforeAttaching() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--source-tour", "--synthetic-stream-recovery", "-AppleLanguages", "(en)", "-AppleLocale",
            "en_US",
        ]
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("What changed? https://github.com/studio/ios")
        app.buttons["suggested-source"].tap()
        let preview = app.buttons["preview-commits"]
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        XCTAssertEqual(preview.label, "Show changes in studio/ios")
        preview.tap()
        let choose = app.buttons["Select by title"]
        XCTAssertTrue(choose.waitForExistence(timeout: 8))
        choose.tap()
        let phrase = app.textFields["Word or phrase"]
        phrase.tap()
        phrase.typeText("trial start")
        let attach = app.buttons["attach-commits"]
        XCTAssertFalse(attach.exists)
        app.buttons["Select only matches (1 of 3)"].tap()
        XCTAssertTrue(attach.waitForExistence(timeout: 5))
        XCTAssertTrue(attach.label.contains("1"))
        attach.tap()
        app.buttons["selection"].tap()
        XCTAssertTrue(app.buttons["include-ceb280c3"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["include-a839f024"].exists)
    }
}
