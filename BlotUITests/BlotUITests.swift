import XCTest

final class BlotUITests: XCTestCase {
    @MainActor private func capture(_ name: String, after element: XCUIElement) {
        let found = element.waitForExistence(timeout: 12)
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "BlotTour-" + name
        image.lifetime = .keepAlways
        add(image)
        XCTAssertTrue(found, "Missing expected content in " + name)
    }

    #if targetEnvironment(simulator)
        @MainActor func testSyntheticVoiceConversation() {
            let app = XCUIApplication()
            app.launchArguments = [
                "--tour", "--voice-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            ]
            app.launch()
            app.buttons["voice-mode"].tap()
            XCTAssertTrue(app.staticTexts["Synthetic voice test"].waitForExistence(timeout: 5))
            app.buttons["Start voice"].tap()
            let status = app.staticTexts["voice-status"]
            XCTAssertEqual(status.label, "Listening")
            app.buttons["Send sample utterance"].tap()
            XCTAssertTrue(app.buttons["Interrupt"].waitForExistence(timeout: 5))
            XCTAssertEqual(status.label, "Speaking")
            let speaking = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            speaking.name = "Synthetic voice conversation — speaking"
            speaking.lifetime = .keepAlways
            add(speaking)
            app.buttons["Interrupt"].tap()
            XCTAssertEqual(status.label, "Listening")
            app.buttons["Done"].tap()
            XCTAssertTrue(
                app.staticTexts["Test transcript: What should I review today?"].waitForExistence(timeout: 5))
        }

        @MainActor func testSyntheticStreamRecovery() {
            continueAfterFailure = false
            for (prompt, reason) in [
                ("Test network recovery", "Connection lost at "),
                ("Test background recovery", "Paused in background at "),
            ] {
                let app = XCUIApplication()
                app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
                app.launchArguments = [
                    "--synthetic-stream-recovery", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                    "-planAcknowledged", "YES",
                ]
                app.launch()
                let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
                XCTAssertTrue(draft.waitForExistence(timeout: 12))
                draft.tap()
                draft.typeText(prompt)
                app.buttons["send"].tap()
                let partial = app.staticTexts["Synthetic partial answer."]
                XCTAssertTrue(partial.waitForExistence(timeout: 8))
                if prompt == "Test background recovery" {
                    XCUIDevice.shared.press(.home)
                    app.activate()
                }
                XCTAssertTrue(app.buttons["Keep partial work"].waitForExistence(timeout: 12))
                app.terminate()
                app.launch()
                XCTAssertTrue(partial.waitForExistence(timeout: 8))
                let assignment = app.buttons["assignment"].firstMatch
                XCTAssertTrue(assignment.exists)
                if assignment.value as? String != "Expanded" { assignment.tap() }
                let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-"))
                    .firstMatch
                XCTAssertTrue(row.waitForExistence(timeout: 5))
                row.tap()
                let note = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", reason))
                    .firstMatch
                capture(prompt, after: note)
                let continuation = app.buttons["review-continuation"]
                XCTAssertTrue(continuation.exists)
                continuation.tap()
                let send = app.buttons["Send and continue"]
                XCTAssertTrue(send.waitForExistence(timeout: 5))
                send.tap()
                XCTAssertTrue(
                    app.staticTexts["Synthetic continuation complete."].waitForExistence(timeout: 8))
                app.terminate()
            }
        }
    #endif

    @MainActor func testPrivateRoleSurvivesChannelCreation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        channels.tap()
        app.buttons["New channel"].tap()
        let name = app.textFields["new-channel-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Field notes")
        let role = app.descendants(matching: .any).matching(identifier: "new-channel-role").firstMatch
        role.tap()
        role.typeText("Track each sighting.")
        app.buttons["Create"].tap()
        let saved = app.staticTexts["channel-role"]
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.label, "Track each sighting.")
        app.terminate()
        app.launch()
        XCTAssertTrue(saved.waitForExistence(timeout: 12))
        XCTAssertEqual(saved.label, "Track each sighting.")
        XCTAssertTrue(app.staticTexts["Private role · Off for replies"].exists)
        XCTAssertTrue(app.buttons["signin"].exists)
    }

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
        XCTAssertFalse(app.buttons["send"].exists)
        let hide = app.buttons["dismiss-draft-keyboard"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        hide.tap()
        XCTAssertTrue(hide.waitForNonExistence(timeout: 5))
        XCTAssertEqual(draft.value as? String, "Review the launch")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        draft.tap()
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
        app.buttons["Connections and context"].tap()
        let move = app.buttons["New channel from draft"]
        XCTAssertTrue(move.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Attach from Files"].exists)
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
        XCTAssertTrue(app.buttons["signin"].exists)
        app.buttons["channels"].tap()
        XCTAssertTrue(general.waitForExistence(timeout: 8))
        general.tap()
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertNotEqual(draft.value as? String, "Review the launch")
    }

    /// Runs only against `scripts/agents-test-server.py`, which is not OpenAI.
    /// Set `TEST_RUNNER_BLOT_COMPUTER_TEST_SERVER` to its port.
    @MainActor func testComputerTaskAgainstLocalTestServer() throws {
        guard let port = ProcessInfo.processInfo.environment["BLOT_COMPUTER_TEST_SERVER"], UInt16(port) != nil
        else { throw XCTSkip("Start scripts/agents-test-server.py and pass its port.") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--computer-test-server", port, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("Find the opening hours")
        app.buttons["Connections and context"].tap()
        app.buttons["use-computer"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "computer-test-server").firstMatch
                .waitForExistence(timeout: 5))
        keep("computer-setup")
        app.swipeUp()
        let key = app.secureTextFields["computer-key"]
        if key.waitForExistence(timeout: 3) {
            key.tap()
            key.typeText("sk-test-server-not-a-real-key-0000")
            app.buttons["computer-connect"].tap()
        }
        let start = app.buttons["computer-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        keep("computer-connected")
        start.tap()
        let source = app.staticTexts["computer-source"]
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertEqual(source.label, "Test server on this Mac · not OpenAI")
        let alerts = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if alerts.waitForExistence(timeout: 5) { alerts.tap() }
        let origin = app.descendants(matching: .any).matching(identifier: "computer-origin").firstMatch
        XCTAssertTrue(origin.waitForExistence(timeout: 15))
        XCTAssertEqual(origin.label, "https://example.com")
        XCTAssertTrue(app.staticTexts["Needs you"].exists)
        keep("computer-needs-you")
        app.buttons["computer-allow-once"].tap()
        XCTAssertTrue(app.staticTexts["Ready"].waitForExistence(timeout: 40))
        XCTAssertTrue(
            app.descendants(matching: .any).matching(identifier: "computer-answer").firstMatch.label
                .hasPrefix("Test server answer."))
        keep("computer-ready")
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Ready"].waitForExistence(timeout: 12))
        XCTAssertEqual(app.staticTexts["computer-source"].label, "Test server on this Mac · not OpenAI")
    }

    /// Runs only against `scripts/agents-test-server.py`, which is not OpenAI.
    /// Nothing there runs on a clock. Only Run now creates a run.
    @MainActor func testScheduledJobAgainstLocalTestServer() throws {
        guard let port = ProcessInfo.processInfo.environment["BLOT_COMPUTER_TEST_SERVER"], UInt16(port) != nil
        else { throw XCTSkip("Start scripts/agents-test-server.py and pass its port.") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--computer-test-server", port, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        func keep(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("Find the opening hours")
        app.buttons["Connections and context"].tap()
        app.buttons["use-computer"].tap()
        app.swipeUp()
        let key = app.secureTextFields["computer-key"]
        if key.waitForExistence(timeout: 3) {
            key.tap()
            key.typeText("sk-test-server-not-a-real-key-0000")
            app.buttons["computer-connect"].tap()
        }
        let begin = app.buttons["computer-start"]
        XCTAssertTrue(begin.waitForExistence(timeout: 10))
        begin.tap()
        let alerts = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Don’t Allow"]
        if alerts.waitForExistence(timeout: 5) { alerts.tap() }
        // No job is offered before the first success.
        XCTAssertTrue(app.buttons["computer-allow-once"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["computer-repeat"].exists)
        app.buttons["computer-allow-once"].tap()
        let offer = app.buttons["computer-repeat"]
        XCTAssertTrue(offer.waitForExistence(timeout: 40))
        offer.tap()
        let start = app.buttons["schedule-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        keep("schedule-sheet")
        app.swipeUp()
        start.tap()
        let state = app.staticTexts["job-state"]
        XCTAssertTrue(state.waitForExistence(timeout: 10))
        app.swipeUp()
        keep("job-scheduled")
        // The server’s first manual run reports no change: a receipt and no new card.
        app.buttons["job-run-now"].tap()
        let fact = app.staticTexts["job-fact"]
        let quiet = NSPredicate(format: "label == %@", "No changes reported.")
        expectation(for: quiet, evaluatedWith: fact)
        waitForExpectations(timeout: 30)
        XCTAssertEqual(state.label, "Ready")
        keep("job-unchanged")
        app.buttons["job-more"].tap()
        app.buttons["Delete job…"].tap()
        app.buttons["job-delete"].tap()
        XCTAssertTrue(state.waitForNonExistence(timeout: 10))
    }

    @MainActor func testLocalStopWithoutSignIn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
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
        XCTAssertTrue(app.buttons["signin"].exists)
    }

    @MainActor func testSwitchUnsentDraftsAfterRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let composer = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 12))
        composer.tap()
        composer.typeText("First thought")
        app.buttons["Connections and context"].tap()
        let save = app.buttons["set-aside"]
        XCTAssertTrue(save.waitForExistence(timeout: 8))
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(composer.waitForExistence(timeout: 12))
        XCTAssertNotEqual(composer.value as? String, "First thought")
        composer.tap()
        composer.typeText("Second thought")
        for text in ["First thought", "Second thought"] {
            app.buttons["Connections and context"].tap()
            let saved = app.buttons["saved-drafts"]
            XCTAssertTrue(saved.waitForExistence(timeout: 8))
            saved.tap()
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8))
            row.tap()
            let open = app.buttons["Set current draft aside and open"]
            XCTAssertTrue(open.waitForExistence(timeout: 8))
            open.tap()
            XCTAssertTrue(open.waitForNonExistence(timeout: 8))
            XCTAssertEqual(composer.value as? String, text)
            XCTAssertTrue(app.buttons["signin"].exists)
        }
    }

    @MainActor func testSafariLoopbackDenial() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["--check-loopback-denial", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("Save this draft")
        app.buttons["signin"].tap()
        let proceed = app.alerts.buttons["Continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 8))
        proceed.tap()
        let denied = app.alerts.staticTexts["ChatGPT plan access wasn’t granted. Your draft is saved."]
        XCTAssertTrue(denied.waitForExistence(timeout: 25))
        app.alerts.buttons["OK"].tap()
        XCTAssertTrue(app.buttons["signin"].waitForExistence(timeout: 8))
        XCTAssertEqual(draft.value as? String, "Save this draft")
    }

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

    /// Fictional records only. `--device-data-tour` never opens EventKit or the network.
    @MainActor private func deviceDataConsent(_ name: String, extra: [String] = []) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments =
            ["--tour", "--device-data-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
        let choose = app.buttons["device-data-choose"].firstMatch
        XCTAssertTrue(choose.waitForExistence(timeout: 12))
        for _ in 0..<4 where !choose.isHittable { app.swipeUp() }
        capture(name + "-card", after: choose)
        choose.tap()
        let calendar = app.switches["device-data-field"].firstMatch
        XCTAssertTrue(calendar.waitForExistence(timeout: 8))
        let allow = app.buttons["device-data-allow"].firstMatch
        XCTAssertFalse(allow.isEnabled)
        let toggle = calendar.switches.firstMatch
        if toggle.exists { toggle.tap() } else { calendar.tap() }
        capture(name + "-choose", after: allow)
        XCTAssertTrue(allow.isEnabled)
        allow.tap()
        let answer = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Fictional example'"))
            .firstMatch
        capture(name + "-answer", after: answer)
        XCTAssertFalse(app.buttons["device-data-choose"].exists)

        // Channel details can change the choice or turn it off.
        app.buttons["Options"].firstMatch.tap()
        app.buttons["Channel details"].firstMatch.tap()
        let change = app.buttons["Change Calendar access"].firstMatch
        _ = change.waitForExistence(timeout: 4)
        for _ in 0..<8 where !(change.exists && change.isHittable) { app.swipeUp(velocity: .slow) }
        capture(name + "-settings", after: change)
        change.tap()
        XCTAssertTrue(app.buttons["device-data-allow"].waitForExistence(timeout: 8))
        sleep(2)
        XCTAssertTrue(app.buttons["device-data-allow"].exists, "The chooser closed by itself")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(change.waitForExistence(timeout: 8))
        app.buttons["device-data-off-calendar"].firstMatch.tap()
        XCTAssertTrue(change.waitForNonExistence(timeout: 8))
    }

    @MainActor func testDeviceDataConsent() { deviceDataConsent("DeviceData") }

    @MainActor func testDeviceDataConsentAtLargestTextSize() {
        deviceDataConsent(
            "DeviceData-XXXL",
            extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
    }

    @MainActor func testDeviceDataConsentInDarkMode() {
        deviceDataConsent("DeviceData-Dark", extra: ["--dark-tour"])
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

    @MainActor private func keep(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    /// Fictional words only. Real speech needs a device.
    @MainActor private func dictateExample(_ arguments: [String], named prefix: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments =
            ["--tour", "--dictation-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + arguments
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("For Friday:")
        let key = app.buttons["dictate"]
        XCTAssertEqual(key.label, "Dictate")
        key.tap()
        let enable = app.buttons["enable-dictation"]
        XCTAssertTrue(enable.waitForExistence(timeout: 5))
        keep(prefix + "-explanation")
        for _ in 0..<5 where !enable.isHittable { app.swipeUp() }
        XCTAssertTrue(enable.isHittable)
        keep(prefix + "-enable")
        enable.tap()
        XCTAssertTrue(enable.waitForNonExistence(timeout: 5))
        let status = app.descendants(matching: .any).matching(identifier: "dictation-status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        let words = "For Friday: Only compare the iPhone numbers"
        let heard = expectation(for: NSPredicate(format: "value == %@", words), evaluatedWith: draft)
        wait(for: [heard], timeout: 8)
        XCTAssertEqual(key.label, "Stop dictation")
        XCTAssertTrue(key.isHittable)
        XCTAssertFalse(app.buttons["send"].isEnabled)
        keep(prefix + "-listening")
        key.tap()
        XCTAssertTrue(status.waitForNonExistence(timeout: 5))
        XCTAssertEqual(draft.value as? String, words)
        XCTAssertTrue(app.buttons["send"].isEnabled)
        keep(prefix + "-draft")
    }

    @MainActor func testExampleDictationFillsDraft() { dictateExample([], named: "dictation-light") }

    @MainActor func testExampleDictationAtLargestTextSize() {
        dictateExample(
            [
                "--dark-tour", "-UIPreferredContentSizeCategoryName",
                "UICTContentSizeCategoryAccessibilityXXXL",
            ], named: "dictation-large-dark")
    }

    @MainActor func testDictationStatusReplacesReplyTarget() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--dictation-tour", "--voice-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let assignment = app.buttons["assignment"]
        XCTAssertTrue(assignment.waitForExistence(timeout: 12))
        assignment.tap()
        let reply = app.buttons["reply-Checkout review"]
        if !reply.isHittable { app.swipeUp() }
        reply.tap()
        let target = app.descendants(matching: .any).matching(identifier: "composer-target").firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        let status = app.descendants(matching: .any).matching(identifier: "dictation-status").firstMatch
        XCTAssertFalse(status.exists)
        let key = app.buttons["dictate"]
        XCTAssertTrue(app.buttons["voice-mode"].exists)
        key.tap()
        app.buttons["enable-dictation"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertFalse(target.exists)
        XCTAssertFalse(app.buttons["clear-reply"].exists)
        XCTAssertFalse(app.buttons["voice-mode"].exists)
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        let words = "Only compare the iPhone numbers"
        let heard = expectation(for: NSPredicate(format: "value == %@", words), evaluatedWith: draft)
        wait(for: [heard], timeout: 8)
        XCTAssertEqual(app.buttons["send"].label, "Send to Checkout review")
        keep("dictation-target-listening")
        key.tap()
        XCTAssertTrue(target.waitForExistence(timeout: 5))
        XCTAssertFalse(status.exists)
        XCTAssertTrue(app.buttons["voice-mode"].exists)
        XCTAssertEqual(target.label, "Reply to Checkout review")
        XCTAssertEqual(draft.value as? String, words)
        keep("dictation-target-restored")
    }

    /// Uses the real service. Apple’s recognizer may not start in Simulator, so either outcome
    /// passes as long as iOS asks for nothing else.
    @MainActor func testMicrophoneIsTheOnlyPermission() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .microphone)
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-dictation-enabled", "NO",
        ]
        app.launch()
        let key = app.buttons["dictate"]
        guard key.waitForExistence(timeout: 12) else {
            throw XCTSkip("This simulator has no on-device dictation language.")
        }
        key.tap()
        app.buttons["enable-dictation"].tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(system.alerts.firstMatch.waitForExistence(timeout: 8))
        system.alerts.buttons["Allow"].tap()
        let listening = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'dictation-status' AND label CONTAINS 'Listening'")
        ).firstMatch
        let failure = app.alerts["Dictation"]
        let settled = expectation(
            for: NSPredicate { _, _ in listening.exists || failure.exists }, evaluatedWith: nil)
        wait(for: [settled], timeout: 60)
        XCTAssertFalse(system.alerts.firstMatch.exists)
        XCTAssertFalse(app.staticTexts["dictation-blocked"].exists)
        keep("dictation-microphone-only")
        if failure.exists { failure.buttons["OK"].tap() } else { key.tap() }
        XCTAssertTrue(listening.waitForNonExistence(timeout: 8))
        XCTAssertEqual(key.label, "Dictate")
    }

    /// Uses the real service and iOS permission alert. No audio is recorded after denial.
    @MainActor func testDeniedMicrophoneKeepsDraft() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .microphone)
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-dictation-enabled", "NO",
        ]
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        let key = app.buttons["dictate"]
        guard key.waitForExistence(timeout: 5) else {
            throw XCTSkip("This simulator has no on-device dictation language.")
        }
        draft.tap()
        draft.typeText("Keep this")
        key.tap()
        let enable = app.buttons["enable-dictation"]
        XCTAssertTrue(enable.waitForExistence(timeout: 5))
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertFalse(system.alerts.firstMatch.exists)
        enable.tap()
        XCTAssertTrue(system.alerts.firstMatch.waitForExistence(timeout: 8))
        keep("dictation-permission")
        system.alerts.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Don'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["dictation-blocked"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Open Settings"].exists)
        keep("dictation-denied")
        app.buttons["Close"].tap()
        XCTAssertEqual(draft.value as? String, "Keep this")
        XCTAssertEqual(key.label, "Dictate")
    }

    /// Kept for local review only. These are not part of the exported tour.
    @MainActor private func snap(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "BlotWrite-" + name
        image.lifetime = .keepAlways
        add(image)
    }

    /// Waits for a control, then drags the conversation until the control is clear of the composer.
    @discardableResult @MainActor private func reachable(_ element: XCUIElement, in app: XCUIApplication)
        -> XCUIElement
    {
        XCTAssertTrue(element.waitForExistence(timeout: 12))
        let window = app.windows.firstMatch.frame
        for _ in 0..<30 where element.frame.maxY > window.height * 0.7 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(
                    forDuration: 0.1,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
            usleep(500_000)
        }
        return element
    }

    /// Fictional decisions and a stand-in connection. No request leaves the simulator.
    @MainActor func testWriteApproval() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--write-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let approve = reachable(app.buttons["write-approve"].firstMatch, in: app)
        XCTAssertEqual(approve.label, "Open PR")
        let status = app.staticTexts["write-status"].firstMatch
        XCTAssertTrue(status.label.contains("Nothing has been sent"))
        let card = app.descendants(matching: .any).matching(identifier: "write-review").firstMatch
        for text in [
            "example-studio/checkout", "fix/trial-label", "finn-example on GitHub", "does not merge",
        ] {
            XCTAssertTrue(
                card.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists,
                text)
        }
        snap("review")

        // Closing the editor leaves the decision open. Saving changes the text and still sends nothing.
        app.buttons["write-edit"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(approve.waitForExistence(timeout: 5))
        app.buttons["write-edit"].firstMatch.tap()
        let title = app.descendants(matching: .any).matching(identifier: "write-field-title").firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(" again")
        snap("edit")
        app.buttons["write-save"].tap()
        XCTAssertTrue(
            card.staticTexts.containing(NSPredicate(format: "label CONTAINS 'again'")).firstMatch
                .waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.contains("Nothing has been sent"))

        // Two quick taps produce one confirmed result. The demo offers no link because nothing exists.
        approve.tap()
        if approve.exists && approve.isHittable { approve.tap() }
        XCTAssertTrue(app.descendants(matching: .any)["write-receipt"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "write-receipt").count, 1)
        XCTAssertTrue(status.label.contains("Pull request opened"))
        snap("receipt")

        // Declining the second decision closes it.
        reachable(app.buttons["write-decline"].firstMatch, in: app).tap()
        XCTAssertTrue(app.staticTexts["Declined. Nothing was sent."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["write-approve"].exists)
    }

    /// An unanswered request is checked, never sent again.
    @MainActor func testUnconfirmedWriteIsChecked() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--write-tour", "--write-timeout", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let approve = reachable(app.buttons["write-approve"].firstMatch, in: app)
        approve.tap()
        let check = app.buttons["write-check"]
        XCTAssertTrue(check.waitForExistence(timeout: 8))
        XCTAssertEqual(check.label, "Check GitHub")
        XCTAssertTrue(app.staticTexts["Not confirmed. It may have gone through."].exists)
        XCTAssertEqual(app.buttons.matching(identifier: "write-approve").count, 1)
        snap("unconfirmed")
        check.tap()
        XCTAssertTrue(app.descendants(matching: .any)["write-receipt"].waitForExistence(timeout: 8))
    }

    /// The decision stays reachable and readable at the largest text size.
    @MainActor func testWriteApprovalAtLargestTextSize() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--write-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["write-status"].firstMatch.waitForExistence(timeout: 12))
        app.swipeUp(velocity: .slow)
        snap("largest-top")
        let approve = reachable(app.buttons["write-approve"].firstMatch, in: app)
        XCTAssertTrue(approve.isHittable)
        XCTAssertTrue(app.buttons["write-edit"].firstMatch.isHittable)
        XCTAssertTrue(app.buttons["write-decline"].firstMatch.isHittable)
        snap("largest-actions")
        approve.tap()
        XCTAssertTrue(app.descendants(matching: .any)["write-receipt"].waitForExistence(timeout: 8))
    }

    /// Without a write connection the decision can be read, edited or declined, and not sent.
    @MainActor func testWriteIsOffWithoutConnection() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--write-tour", "--write-off", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let approve = app.buttons["write-approve"].firstMatch
        XCTAssertTrue(approve.waitForExistence(timeout: 12))
        XCTAssertFalse(approve.isEnabled)
        XCTAssertTrue(app.staticTexts["write-unavailable"].firstMatch.exists)
        XCTAssertTrue(app.buttons["write-decline"].firstMatch.isEnabled)
        snap("off")
    }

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
        draft.typeText("Summarize the shorebird survey")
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
        draft.typeText("Keep this follow-up")
        XCTAssertTrue(stop.isHittable)
        XCTAssertFalse(send.exists)
        capture(name, after: stop)
        if checkScrolling {
            scrollUp()
            XCTAssertTrue(jump.waitForExistence(timeout: 5))
        }
        stop.tap()

        XCTAssertTrue(stop.waitForNonExistence(timeout: 5))
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        XCTAssertTrue(send.isEnabled)
        XCTAssertEqual(draft.value as? String, "Keep this follow-up")
        XCTAssertEqual(writing.label, "Stopped locally")
        if checkScrolling {
            XCTAssertTrue(jump.exists)
            send.tap()
            XCTAssertTrue(stop.waitForExistence(timeout: 8))
            XCTAssertTrue(jump.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.buttons.matching(identifier: "assignment").element(boundBy: 1).isHittable)

            app.buttons["details"].tap()
            let history = app.descendants(matching: .any).matching(identifier: "work-history").firstMatch
            if !history.waitForExistence(timeout: 4) || !history.isHittable { app.swipeUp() }
            XCTAssertTrue(history.waitForExistence(timeout: 8))
            history.tap()
            let savedAnswer = app.descendants(matching: .any).matching(identifier: "saved-answer").firstMatch
            XCTAssertTrue(savedAnswer.waitForExistence(timeout: 8))
            savedAnswer.tap()
            let show = app.buttons["Show in conversation"]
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

        let assignment = app.buttons["assignment"]
        XCTAssertTrue(assignment.waitForExistence(timeout: 5))
        assignment.tap()
        let reply = app.buttons["reply-Checkout review"]
        let target = app.descendants(matching: .any).matching(identifier: "composer-target").firstMatch
        let clear = app.buttons["clear-reply"]
        let send = app.buttons["send"]
        if !reply.isHittable { app.swipeUp() }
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

        if !reply.isHittable { app.swipeUp() }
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
        app.launchArguments = ["--source-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        capture("03-general", after: app.buttons["signin"])
        app.buttons["ink-companion"].tap()
        XCTAssertFalse(app.buttons["assignment"].exists)
        draft.tap()
        draft.typeText("What changed since Friday? https://github.com/studio/ios")
        let suggestion = app.buttons["suggested-source"]
        capture("04-suggestion", after: suggestion)
        suggestion.tap()
        let preview = app.buttons["preview-commits"]
        capture("05-permission", after: preview)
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
        app.launchArguments = ["--source-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        draft.typeText("What changed? https://github.com/studio/ios")
        app.buttons["suggested-source"].tap()
        app.buttons["preview-commits"].tap()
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

    @MainActor func testDomainBrief() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--brief-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let due = app.buttons["due"]
        XCTAssertTrue(due.waitForExistence(timeout: 12))
        due.tap()
        let prepare = app.buttons["prepare"]
        capture("07-finance", after: prepare)
        prepare.tap()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 8))
        XCTAssertTrue((draft.value as? String)?.contains("studio lease") == true)
        app.buttons["channels"].tap()
        let design = app.buttons["channel-Design"]
        capture("13-channels", after: design)
        if !design.isHittable || design.frame.maxY > app.frame.maxY - 100 { app.swipeUp() }
        design.tap()
        let role = app.staticTexts["channel-role"]
        capture("08-design", after: role)
        XCTAssertTrue(app.buttons["details"].label.contains("Design"))
        XCTAssertEqual(role.label, "Keep our visual direction consistent across the app.")
        XCTAssertFalse((draft.value as? String)?.contains("studio lease") == true)
        due.tap()
        let complete = app.buttons["Complete"]
        XCTAssertTrue(complete.waitForExistence(timeout: 8))
        complete.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(due.waitForNonExistence(timeout: 8))
        app.buttons["channels"].tap()
        let filter = app.descendants(matching: .any).matching(identifier: "needs-you").firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 8))
        filter.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let followUp = app.buttons["attention-Finance"]
        capture("09-attention", after: followUp)
        let blocked = app.buttons["attention-Studio"]
        XCTAssertTrue(blocked.label.hasPrefix("Studio, Blocked, Trial figures are missing."))
        XCTAssertTrue(followUp.label.hasPrefix("Finance, Coming up, Decide whether"))
        followUp.tap()
        XCTAssertTrue(prepare.waitForExistence(timeout: 8))
        app.buttons["Done"].tap()
        XCTAssertTrue((draft.value as? String)?.contains("studio lease") == true)
        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 8))
        details.tap()
        let history = app.descendants(matching: .any).matching(identifier: "work-history").firstMatch
        if !history.waitForExistence(timeout: 4) || !history.isHittable { app.swipeUp() }
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        history.tap()
        let answer = app.descendants(matching: .any).matching(identifier: "saved-answer").firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 8))
        answer.tap()
        capture("10-version", after: app.staticTexts["Text to save or share"])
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

    /// The fictional demo syncs to memory only. Not part of the screenshot tour.
    @MainActor func testOptionalSyncStartsOffAndKeepsHistory() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        func keep(_ name: String) {
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = "BlotSync-" + name
            image.lifetime = .keepAlways
            add(image)
        }
        XCTAssertTrue(app.buttons["details"].waitForExistence(timeout: 12))
        app.buttons["details"].tap()
        // Form rows off screen do not exist yet.
        func reach(_ element: XCUIElement) {
            for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
            XCTAssertTrue(element.waitForExistence(timeout: 8))
        }
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 8))
        let row = app.buttons["sync-settings"]
        reach(row)
        XCTAssertTrue(row.label.contains("Off"))
        keep("01-row")
        row.tap()
        let turnOn = app.buttons["sync-turn-on"]
        XCTAssertTrue(turnOn.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Sync now"].exists)
        keep("02-off")
        turnOn.tap()
        let confirm = app.buttons["sync-confirm"]
        XCTAssertTrue(app.navigationBars["Before you turn on sync"].waitForExistence(timeout: 8))
        keep("03-review")
        reach(app.staticTexts["ChatGPT sign-in and every connection credential"])
        // Leaving the explanation changes nothing.
        reach(app.buttons["Not now"])
        app.buttons["Not now"].tap()
        XCTAssertTrue(turnOn.waitForExistence(timeout: 8))
        turnOn.tap()
        XCTAssertTrue(app.navigationBars["Before you turn on sync"].waitForExistence(timeout: 8))
        reach(confirm)
        confirm.tap()
        XCTAssertTrue(app.buttons["Sync now"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Fictional demo. Nothing leaves this simulator."].exists)
        keep("04-on")
        app.buttons["Turn off iCloud sync"].tap()
        let off = app.buttons["Turn off"]
        XCTAssertTrue(off.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Turn off and delete iCloud copy"].exists)
        keep("05-turn-off")
        off.tap()
        XCTAssertTrue(turnOn.waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["Done"].tap()
        // The same channels and draft are still here.
        app.buttons["channels"].tap()
        XCTAssertTrue(app.buttons["channel-Studio"].waitForExistence(timeout: 8))
        reach(app.buttons["channel-Travel"])
    }
}

#if BLOT_SIGN_IN_CHECK && targetEnvironment(simulator)
    extension BlotUITests {
        /// Only on a fresh unattended simulator. Do not type into the provider page.
        @MainActor func testSignedOutHandoff() throws {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            defer { app.terminate() }
            let signIn = app.buttons["signin"]
            XCTAssertTrue(signIn.waitForExistence(timeout: 30))
            let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
            XCTAssertTrue(draft.waitForExistence(timeout: 10))
            draft.tap()
            draft.typeText("Save this draft")
            signIn.tap()
            let cancel = app.alerts.buttons["Cancel"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 10))
            cancel.tap()
            XCTAssertEqual(draft.value as? String, "Save this draft")
            app.terminate()
            app.launch()
            XCTAssertTrue(signIn.waitForExistence(timeout: 20))
            XCTAssertEqual(draft.value as? String, "Save this draft")
            print("BlotCheck draft-restored")
            signIn.tap()
            let proceed = app.alerts.buttons["Continue"]
            XCTAssertTrue(proceed.waitForExistence(timeout: 10))
            proceed.tap()
            XCTAssertTrue(proceed.waitForNonExistence(timeout: 10))
            let safari = XCUIApplication(bundleIdentifier: "com.apple.SafariViewService")
            // The sheet and its controls may appear in different accessibility
            // trees. A page can also be replaced during the authorization redirect.
            let first = app.webViews.firstMatch
            let remote = safari.webViews.firstMatch
            let login = NSPredicate(
                format:
                    "label CONTAINS[c] 'log in' OR label CONTAINS[c] 'sign in' OR label CONTAINS[c] 'email address' OR label CONTAINS[c] 'continue with Google'"
            )
            func recognizesLogin(_ page: XCUIElement) -> Bool {
                guard page.exists else { return false }
                return page.descendants(matching: .any).matching(login).firstMatch.exists
                    || (page.textFields.firstMatch.exists && page.buttons["Continue"].exists)
            }
            // Share one wait across presentation, redirects and recognition.
            // A cold Safari service may join the app tree well after launch.
            let deadline = Date().addingTimeInterval(60)
            var visible = false
            var sawPage = false
            repeat {
                let inApp = first.exists
                let inSafari = safari.state == .runningForeground && remote.exists
                if !sawPage && (inApp || inSafari) {
                    sawPage = true
                    print("BlotCheck browser-presented")
                }
                visible = (inApp && recognizesLogin(first)) || (inSafari && recognizesLogin(remote))
                if visible || app.alerts.firstMatch.exists { break }
                RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            } while Date() < deadline
            if app.alerts.firstMatch.exists {
                print("BlotCheck app-alert")
                for (phrase, category) in [
                    ("Keychain", "keychain"), ("callback", "callback"), ("verify", "verification"),
                    ("Safari couldn’t open", "load-failed"),
                ] {
                    if app.alerts.staticTexts.matching(
                        NSPredicate(format: "label CONTAINS[c] %@", phrase)
                    ).firstMatch.exists {
                        print("BlotCheck " + category)
                    }
                }
                XCTFail("Sign-in returned an app alert")
                return
            }
            guard sawPage else {
                print("BlotCheck page-inaccessible")
                XCTFail("No accessible Safari page")
                return
            }
            if visible {
                print("BlotCheck login-page")
            } else {
                let page = !first.exists && safari.state == .runningForeground ? remote : first
                for (phrase, category) in [
                    ("Verify you are human", "challenge"), ("Something went wrong", "provider-error"),
                    ("Invalid request", "invalid-request"), ("Access denied", "access-denied"),
                    ("cf_route_error", "routing-error"),
                ] {
                    if page.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", phrase))
                        .firstMatch.exists
                    {
                        print("BlotCheck " + category)
                        break
                    }
                }
            }
            // Safari uses .close. A Done button may belong to input controls.
            // Require a unique native bar item outside the page and keyboard.
            func closeControl() -> XCUIElement? {
                let roots = safari.state == .runningForeground ? [safari, app] : [app]
                let close = NSPredicate(format: "label == %@ OR identifier == %@", "Close", "Close")
                for root in roots {
                    guard !root.webViews.buttons.matching(close).firstMatch.exists,
                        !root.alerts.buttons.matching(close).firstMatch.exists,
                        !root.keyboards.buttons.matching(close).firstMatch.exists
                    else { return nil }
                }
                for root in roots {
                    for bars in [root.navigationBars, root.toolbars] {
                        let matches = bars.buttons.matching(close)
                        if matches.count == 1 && matches.firstMatch.isHittable {
                            return matches.firstMatch
                        }
                    }
                }
                return nil
            }
            guard let close = closeControl() else {
                XCTFail("No accessible native Safari Close button")
                return
            }
            print("BlotCheck browser-controls")
            close.tap()
            // A remote Safari service can retain a web view after dismissal.
            // Verify the user can actually reopen consent and cancel again.
            // The connecting indicator replaces the button until cancellation.
            XCTAssertTrue(signIn.waitForExistence(timeout: 20))
            XCTAssertTrue(signIn.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertEqual(draft.value as? String, "Save this draft")
            signIn.tap()
            XCTAssertTrue(cancel.waitForExistence(timeout: 10))
            cancel.tap()
            print("BlotCheck browser-dismissed")
            XCTAssertTrue(visible, "No recognizable sign-in prompt")
        }
    }
#endif
