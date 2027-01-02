import UIKit
import XCTest

final class BlotUITests: XCTestCase {
    @MainActor func capture(_ name: String, after element: XCUIElement) {
        let found = element.waitForExistence(timeout: 12)
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "BlotTour-" + name
        image.lifetime = .keepAlways
        add(image)
        XCTAssertTrue(found, "Missing expected content in " + name)
    }

    /// A capture for local review that the exported tour doesn’t include.
    @MainActor func keep(_ name: String, after element: XCUIElement) { capture(name, after: element) }

    @MainActor func testPersonalTourLight() { personalTour(dark: false) }

    @MainActor func testPersonalTourDark() { personalTour(dark: true) }

    @MainActor func testPersonalTourPublicGitHubIsFictional() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--personal-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let add = app.buttons["composer-add"]
        XCTAssertTrue(add.waitForExistence(timeout: 15))
        add.tap()
        XCTAssertTrue(app.navigationBars["Add"].waitForExistence(timeout: 10))
        let github = app.buttons["Public GitHub"].staticTexts["Public GitHub"]
        for _ in 0..<6 where !(github.exists && github.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(github.waitForExistence(timeout: 10))
        github.tap()
        let repo = app.textFields["public-repo"]
        XCTAssertTrue(repo.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Shows fictional commits. No request goes to GitHub."].exists)
        let preview = app.buttons["preview-commits"]
        XCTAssertFalse(preview.isEnabled)

        func focusRepository() {
            let keyboard = app.keyboards.firstMatch
            let point = repo.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
            point.tap()
            if !keyboard.waitForExistence(timeout: 3) {
                point.tap()
                XCTAssertTrue(keyboard.waitForExistence(timeout: 8))
            }
        }

        focusRepository()
        repo.typeText("sample")
        preview.staticTexts.firstMatch.tap()
        XCTAssertTrue(
            app.staticTexts["Use a public GitHub address like owner/project."].waitForExistence(timeout: 8))
        focusRepository()
        repo.typeText("/demo")
        preview.staticTexts.firstMatch.tap()
        XCTAssertTrue(app.buttons["include-b735aac0"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Fictional tour"].exists)
        XCTAssertFalse(app.buttons["Check linked pull requests"].exists)
    }

    @MainActor func testPersonalTourApprovalLight() { personalApproval(dark: false) }

    @MainActor func testPersonalTourApprovalDark() { personalApproval(dark: true) }

    /// A fictional household decision. Nothing reaches a calendar or leaves the simulator.
    @MainActor private func personalApproval(dark: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--personal-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if dark { app.launchArguments.append("--dark-tour") }
        let prefix = dark ? "personal-dark-" : "personal-light-"
        app.launch()

        XCTAssertTrue(app.buttons["channels"].waitForExistence(timeout: 12))
        app.buttons["channels"].tap()
        let action = app.buttons["attention-item"].firstMatch
        XCTAssertTrue(action.waitForExistence(timeout: 8))
        XCTAssertTrue(
            action.label.contains("Add “Boiler service” to the Family calendar for Tue 9:00–10:00 AM?"))
        action.tap()
        let approve = app.buttons["write-approve"].firstMatch
        XCTAssertTrue(approve.waitForExistence(timeout: 12))
        XCTAssertEqual(approve.label, "Add event")
        let status = app.staticTexts["write-status"].firstMatch
        XCTAssertTrue(status.label.contains("Nothing has been sent"))
        let card = app.descendants(matching: .any).matching(identifier: "write-review").firstMatch
        for text in [
            "Family", "Tue 9:00–10:00 AM", "Demo on iCloud", "Boiler service",
            "Northside Heating. Someone needs to be home.", "does not invite anyone",
        ] {
            XCTAssertTrue(
                card.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists,
                text)
        }
        XCTAssertTrue(app.buttons["write-edit"].exists)
        XCTAssertTrue(app.buttons["write-decline"].exists)
        app.swipeUp()
        capture(prefix + "approval", after: approve)
        XCTAssertGreaterThanOrEqual(Self.textContrast(status), 4.5)

        approve.tap()
        let receipt = app.descendants(matching: .any)["write-receipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 8))
        XCTAssertTrue(status.label.contains("Event added"))
        XCTAssertEqual(receipt.label, "Demo only. Nothing was created on iCloud.")
        XCTAssertFalse(app.buttons["write-approve"].exists)
        app.swipeUp()
        capture(prefix + "receipt", after: receipt)
    }

    @MainActor private func personalTour(dark: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--personal-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        if dark { app.launchArguments.append("--dark-tour") }
        let prefix = dark ? "personal-dark-" : "personal-light-"
        func screenshot(_ name: String) {
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = "BlotTour-" + prefix + name
            image.lifetime = .keepAlways
            add(image)
        }
        app.launch()

        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        XCTAssertTrue(details.label.contains("Lisbon trip · Tour"))
        let replying = app.buttons["Latest reply to Lisbon route. Keep the walking under 20 minutes."]
        let working = app.buttons.matching(identifier: "assignment").matching(
            NSPredicate(format: "label CONTAINS 'Working' AND label CONTAINS 'Checking the tram route'")
        ).firstMatch
        XCTAssertTrue(working.exists)
        XCTAssertTrue(replying.exists)
        screenshot("conversation")

        let ready = app.buttons.matching(identifier: "assignment").matching(
            NSPredicate(format: "label CONTAINS 'Ready' AND label CONTAINS 'Which museum opens early'")
        ).firstMatch
        XCTAssertTrue(ready.exists)
        XCTAssertFalse(app.buttons["Tile Museum · opening hours"].exists)
        ready.tap()
        XCTAssertEqual(ready.value as? String, "Expanded")
        XCTAssertTrue(app.buttons["Lisbon transit · museum stop"].exists)
        XCTAssertTrue(app.buttons["Tile Museum · opening hours"].exists)
        screenshot("evidence")
        ready.tap()

        app.buttons["composer-add"].tap()
        let addSheet = app.navigationBars["Add"]
        XCTAssertTrue(addSheet.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Attach from Files"].exists)
        screenshot("add")
        addSheet.buttons["Done"].tap()

        app.buttons["channels"].tap()
        let attention = app.buttons.matching(identifier: "attention-item")
        let decision = attention.firstMatch
        XCTAssertTrue(decision.waitForExistence(timeout: 8))
        XCTAssertEqual(attention.count, 1)
        XCTAssertTrue(app.staticTexts["Needs you"].exists)
        XCTAssertTrue(decision.label.contains("Boiler service"))
        for name in ["Home", "Lisbon trip", "Family calendar", "Health"] {
            XCTAssertTrue(app.buttons["channel-" + name].exists)
        }
        screenshot("needs-you")

        app.buttons["settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Signed out"].exists)
        XCTAssertTrue(app.staticTexts["Connections"].exists)
        XCTAssertTrue(app.staticTexts["Privacy"].exists)
        screenshot("settings")
        app.navigationBars.firstMatch.buttons.firstMatch.tap()

        app.buttons["channel-Home"].tap()
        XCTAssertTrue(details.waitForExistence(timeout: 8))
        XCTAssertTrue(details.label.contains("Home · Tour"))
        details.tap()
        XCTAssertTrue(app.navigationBars["Home"].exists)
        XCTAssertTrue(app.buttons["Keep me ahead of renewals and flag avoidable costs."].exists)
        XCTAssertTrue(app.staticTexts["Coming up"].exists)
        let receipt = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS 'Checked' AND label CONTAINS 'No changes.'")
        ).firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 8))
        screenshot("channel")
    }

    @MainActor func assertSignedOutGate(_ app: XCUIApplication) {
        let signIn = app.buttons["signin"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 20))
        XCTAssertEqual(signIn.label, "Continue with ChatGPT")
        XCTAssertTrue(app.descendants(matching: .any)["ink-companion"].firstMatch.exists)
        let headline = app.staticTexts["What’s on your mind?"]
        XCTAssertTrue(headline.exists)
        for id in ["draft", "channels", "details", "settings", "channel-role", "conversation-transcript"] {
            XCTAssertFalse(app.descendants(matching: .any)[id].firstMatch.exists)
        }
        XCTAssertFalse(app.buttons["Give Blot a role"].exists)
        XCTAssertFalse(app.buttons["Options"].exists)
        XCTAssertFalse(app.buttons["Read a document"].exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        let frame = headline.frame
        app.swipeUp()
        XCTAssertEqual(headline.frame, frame)
        XCTAssertTrue(signIn.isHittable)
    }

    #if targetEnvironment(simulator)
        @MainActor func testSyntheticVoiceConversation() {
            let app = openVoice()
            XCTAssertTrue(app.staticTexts["Synthetic voice test"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["Start voice"].exists)
            XCTAssertFalse(app.buttons["voice-privacy"].exists)
            let status = app.staticTexts["voice-status"]
            XCTAssertEqual(status.label, "Listening")
            app.buttons["Mute"].tap()
            XCTAssertEqual(status.label, "Muted")
            XCTAssertFalse(app.buttons["Send sample utterance"].exists)
            app.buttons["Unmute"].tap()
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
            app.buttons["End"].tap()
            XCTAssertTrue(
                app.staticTexts["Test transcript: What should I review today?"].waitForExistence(timeout: 5))
            app.buttons["voice-mode"].tap()
            XCTAssertEqual(status.label, "Listening")
            app.buttons["voice-show-chat"].tap()
            XCTAssertTrue(app.buttons["voice-mode"].waitForExistence(timeout: 5))
        }

        @MainActor func testVoiceReviewPausesListening() {
            let app = openVoice([
                "--voice-state", "review",
                "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
            ])
            XCTAssertEqual(app.staticTexts["voice-status"].label, "Paused")
            XCTAssertFalse(app.buttons["Resume"].isEnabled)
            XCTAssertFalse(app.buttons["Send sample utterance"].exists)
            let captions = app.scrollViews["voice-captions"]
            let review = app.buttons["Review in chat"]
            XCTAssertGreaterThan(app.staticTexts["voice-reply"].frame.height, captions.frame.height)
            XCTAssertTrue(app.staticTexts["A decision needs you."].isHittable)
            XCTAssertTrue(review.isHittable)
            XCTAssertLessThanOrEqual(review.frame.maxY, captions.frame.minY)
            keep("voice-review", after: app.buttons["Review in chat"])
            app.buttons["Review in chat"].tap()
            XCTAssertTrue(app.buttons["voice-mode"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["assignment"].waitForExistence(timeout: 5))
        }

        @MainActor func testVoiceVisualStates() {
            for (name, state, extra) in [
                ("listening-light", "listening", ["--voice-first-use", "-AppleInterfaceStyle", "Light"]),
                ("thinking-light", "thinking", ["-AppleInterfaceStyle", "Light"]),
                ("speaking-light", "speaking", ["-AppleInterfaceStyle", "Light"]),
                ("paused-light", "paused", ["-AppleInterfaceStyle", "Light"]),
                ("listening-dark", "listening", ["--dark-tour"]),
                ("thinking-dark", "thinking", ["--dark-tour"]),
                ("speaking-dark", "speaking", ["--dark-tour"]),
                ("paused-dark", "paused", ["--dark-tour"]),
                ("reduce-motion", "speaking", ["--voice-reduce-motion"]),
                (
                    "ax5", "speaking",
                    ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
                ),
                (
                    "ax5-follow-up", "follow-up",
                    ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
                ),
            ] {
                let app = openVoice(["--voice-state", state] + extra)
                let status = app.staticTexts["voice-status"]
                XCTAssertEqual(status.label, state == "follow-up" ? "Listening" : state.capitalized)
                XCTAssertTrue(app.buttons["End"].isHittable)
                if state == "speaking", name != "ax5" {
                    XCTAssertTrue(app.buttons["Interrupt"].isHittable)
                }
                keep("voice-" + name, after: status)
                if name == "listening-light" {
                    let privacy = app.buttons["voice-privacy"]
                    XCTAssertTrue(privacy.isHittable)
                    privacy.tap()
                    keep("voice-privacy-details", after: app.staticTexts["voice-privacy-details"])
                    privacy.tap()
                    XCTAssertFalse(app.staticTexts["voice-privacy-details"].exists)
                }
                if name == "ax5" {
                    let captions = app.scrollViews["voice-captions"]
                    let showChat = app.buttons["voice-show-chat"]
                    XCTAssertTrue(showChat.isHittable)
                    XCTAssertEqual(showChat.label, "Show chat")
                    XCTAssertTrue(app.buttons["Interrupt"].isHittable)
                    XCTAssertLessThanOrEqual(captions.frame.maxY, app.buttons["End"].frame.minY)
                    let reply = app.staticTexts["voice-reply"]
                    XCTAssertTrue(reply.isHittable)
                    keep("voice-ax5-captions", after: reply)
                }
                if state == "follow-up" {
                    let captions = app.scrollViews["voice-captions"]
                    let reply = app.staticTexts["voice-reply"]
                    let live = app.staticTexts["voice-utterance"]
                    XCTAssertGreaterThan(reply.frame.height, captions.frame.height)
                    XCTAssertTrue(live.label.contains("What comes next?"))
                    XCTAssertTrue(live.isHittable)
                    XCTAssertGreaterThan(live.frame.midY, reply.frame.maxY)
                    XCTAssertTrue(captions.frame.contains(CGPoint(x: live.frame.midX, y: live.frame.midY)))
                }
                if state == "paused" {
                    app.buttons["Resume"].tap()
                    XCTAssertEqual(status.label, "Listening")
                }
                app.buttons["End"].tap()
                XCTAssertTrue(app.buttons["voice-mode"].waitForExistence(timeout: 5))
                app.terminate()
            }
        }

        @MainActor private func openVoice(_ extra: [String] = []) -> XCUIApplication {
            let app = XCUIApplication()
            app.launchArguments =
                [
                    "--tour", "--voice-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
                ] + extra
            app.launch()
            let voice = app.buttons["voice-mode"]
            XCTAssertTrue(voice.waitForExistence(timeout: 10))
            voice.tap()
            XCTAssertTrue(app.staticTexts["voice-status"].waitForExistence(timeout: 5))
            return app
        }

        @MainActor func testSyntheticContinuedProcessing() throws {
            guard ProcessInfo.processInfo.environment["BLOT_VERIFY_CONTINUED_PROCESSING"] == "1" else {
                throw XCTSkip("Opt-in check for the app lifecycle with a stubbed background grant.")
            }
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
            app.launchArguments = [
                "--synthetic-stream-recovery", "--synthetic-continued-processing", "-AppleLanguages", "(en)",
                "-AppleLocale", "en_US", "-planAcknowledged", "YES",
            ]
            app.launch()
            let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
            XCTAssertTrue(draft.waitForExistence(timeout: 12))
            draft.tap()
            draft.typeText("Reply with one word")
            app.buttons["send"].tap()
            let partial = app.staticTexts.containing(
                NSPredicate(format: "label == %@", "Synthetic test starting.")
            ).firstMatch
            XCTAssertTrue(partial.waitForExistence(timeout: 12))
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
            let elapsed = expectation(description: "Fixture finishes before returning")
            DispatchQueue.main.asyncAfter(deadline: .now() + 22) { elapsed.fulfill() }
            wait(for: [elapsed], timeout: 25)
            app.activate()
            let answer = app.staticTexts.containing(
                NSPredicate(format: "label == %@", "Synthetic test starting. Done.")
            ).firstMatch
            XCTAssertTrue(answer.waitForExistence(timeout: 12))
            let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            screenshot.name = "Synthetic finished while away"
            screenshot.lifetime = .keepAlways
            add(screenshot)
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
                let assignment = app.buttons["assignment"].firstMatch
                let status = app.staticTexts.matching(
                    NSPredicate(format: "label CONTAINS %@", " · " + reason)
                ).firstMatch
                XCTAssertTrue(status.waitForExistence(timeout: 90), "Missing assignment status: " + reason)
                if prompt == "Test network recovery" {
                    XCTAssertTrue(status.label.hasPrefix("Paused · "))
                }
                app.terminate()
                app.launch()
                XCTAssertTrue(partial.waitForExistence(timeout: 8))
                if prompt == "Test network recovery" {
                    let menu = app.buttons["assignment-menu"]
                    XCTAssertTrue(menu.waitForExistence(timeout: 12))
                    menu.tap()
                    let keep = app.buttons["Keep partial work"]
                    XCTAssertTrue(keep.waitForExistence(timeout: 12))
                    keep.tap()
                    let stopped = app.staticTexts.matching(
                        NSPredicate(format: "label BEGINSWITH %@", "Stopped · Kept partial work")
                    ).firstMatch
                    XCTAssertTrue(stopped.waitForExistence(timeout: 60))
                    capture(prompt, after: stopped)
                    XCTAssertTrue(partial.exists)
                    app.terminate()
                    continue
                }
                XCTAssertTrue(assignment.exists)
                if assignment.value as? String != "Expanded" { assignment.tap() }
                let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "thread-"))
                    .firstMatch
                XCTAssertTrue(row.waitForExistence(timeout: 5))
                row.tap()
                let note = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", reason))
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

        // The marketplace can change the choice or turn it off from connector details.
        app.buttons["details"].firstMatch.tap()
        let options = app.buttons["Channel options"]
        for _ in 0..<6 where !options.isHittable { app.swipeUp() }
        options.tap()
        let connections = app.buttons["channel-connections"]
        for _ in 0..<6 where !connections.isHittable { app.swipeUp() }
        connections.tap()
        let calendarRow = app.buttons["connector-calendar"]
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 8))
        for _ in 0..<6 where !calendarRow.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(calendarRow.isHittable)
        keep(name + "-marketplace", after: calendarRow)
        calendarRow.tap()
        keep(name + "-detail-hero", after: app.buttons["connector-disconnect-calendar"])
        let change = app.buttons["Change Calendar access"].firstMatch
        _ = change.waitForExistence(timeout: 4)
        for _ in 0..<8 where !(change.exists && change.isHittable) { app.swipeUp(velocity: .slow) }
        capture(name + "-settings", after: change)
        change.tap()
        let request = app.buttons["marketplace-device-request"]
        for _ in 0..<6 where !request.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(request.isHittable)
        request.tap()
        XCTAssertTrue(app.buttons["device-data-allow"].waitForExistence(timeout: 8))
        sleep(2)
        XCTAssertTrue(app.buttons["device-data-allow"].exists, "The chooser closed by itself")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(change.waitForExistence(timeout: 8))
        let disconnect = app.buttons["connector-disconnect-calendar"].firstMatch
        for _ in 0..<8 where !disconnect.isHittable { app.swipeDown(velocity: .slow) }
        disconnect.tap()
        app.buttons["Confirm disconnect"].tap()
        XCTAssertTrue(change.waitForNonExistence(timeout: 8))
        app.navigationBars["Calendar"].buttons.firstMatch.tap()
        if extra.isEmpty {
            for (kind, id) in [("calendar", "field"), ("reminders", "errands")] {
                let row = app.buttons["connector-" + kind]
                for _ in 0..<6 where !row.isHittable { app.swipeUp(velocity: .slow) }
                XCTAssertTrue(row.isHittable)
                XCTAssertEqual(row.value as? String, "Connect")
                if kind == "reminders" { XCTAssertTrue(row.label.contains("Because you use Calendar")) }
                app.buttons["connector-action-" + kind].tap()
                app.buttons["marketplace-device-request"].tap()
                let choice = app.switches["device-data-" + id].firstMatch
                XCTAssertTrue(choice.waitForExistence(timeout: 8))
                let control = choice.switches.firstMatch
                if control.exists { control.tap() } else { choice.tap() }
                allow.tap()
                XCTAssertTrue(
                    app.buttons["connector-starter-" + kind].firstMatch.waitForExistence(timeout: 8))
                for _ in 0..<6 where !row.isHittable { app.swipeUp(velocity: .slow) }
                XCTAssertEqual(row.value as? String, "Connected")
            }
            keep("Device-rows-on", after: app.buttons["connector-reminders"])
            let reminderStarter = app.buttons["connector-starter-reminders"]
            for _ in 0..<6 where !reminderStarter.isHittable { app.swipeDown(velocity: .slow) }
            reminderStarter.tap()
            let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
            XCTAssertTrue(draft.waitForExistence(timeout: 8))
            XCTAssertTrue((draft.value as? String)?.contains("What reminders are due this week?") == true)
        }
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

    @MainActor func keep(_ name: String) {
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

        // Resolve the button once. A second firstMatch query can approve the separate comment.
        approve.doubleTap()
        XCTAssertTrue(app.descendants(matching: .any)["write-receipt"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "write-receipt").count, 1)
        XCTAssertTrue(status.label.contains("Pull request opened"))
        XCTAssertEqual(app.buttons["write-approve"].label, "Post comment")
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
        let receipt = app.staticTexts["write-receipt"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 8))
        XCTAssertEqual(receipt.label, "Demo only. Nothing was created on GitHub.")
        XCTAssertFalse(check.exists)
        XCTAssertEqual(app.buttons.matching(identifier: "write-approve").count, 1)
        snap("checked")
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
        let pill = app.buttons["attention-pill"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        let transcript = app.scrollViews["conversation-transcript"]
        let target = max(app.navigationBars.firstMatch.frame.maxY, transcript.frame.minY) + 24
        for _ in 0..<4 where abs(approve.frame.minY - target) > 15 {
            let start = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            let offset = min(100, max(-100, target - approve.frame.minY))
            start.press(
                forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: offset)),
                withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        snap("largest-actions")
        XCTAssertTrue(approve.isHittable)
        XCTAssertTrue(app.buttons["write-edit"].firstMatch.isHittable)
        XCTAssertTrue(app.buttons["write-decline"].firstMatch.isHittable)
        XCTAssertGreaterThanOrEqual(transcript.frame.minY, pill.frame.maxY)
        XCTAssertGreaterThanOrEqual(approve.frame.minY, pill.frame.maxY)
        approve.tap()
        XCTAssertTrue(app.descendants(matching: .any)["write-receipt"].waitForExistence(timeout: 8))
    }

    /// In dark mode the approve button's label must stand out from its fill.
    @MainActor func testWriteApprovalInDarkMode() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--write-tour", "--dark-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let approve = reachable(app.buttons["write-approve"].firstMatch, in: app)
        XCTAssertEqual(approve.label, "Open PR")
        XCTAssertTrue(approve.isHittable)
        snap("dark-actions")
        // Only the middle of the pill is read, so its rounded corners don't count as contrast.
        XCTAssertGreaterThanOrEqual(Self.textContrast(approve, inset: 0.3), 4.5)
        approve.tap()
        XCTAssertTrue(app.descendants(matching: .any)["write-receipt"].waitForExistence(timeout: 8))
    }

    /// WCAG contrast between the background and glyph interiors of an isolated label.
    @MainActor static func textContrast(_ label: XCUIElement, inset: CGFloat = 0) -> Double {
        guard let source = label.screenshot().image.cgImage,
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return 0 }
        let width = source.width
        let height = source.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard
            let context = CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return 0 }
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        let linear = (0...255).map { value in
            let s = Double(value) / 255
            return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        var low = 1.0
        var high = 0.0
        let columns = Int(CGFloat(width) * inset)..<Int(CGFloat(width) * (1 - inset))
        let rows = Int(CGFloat(height) * inset)..<Int(CGFloat(height) * (1 - inset))
        for y in rows {
            for x in columns {
                let at = (y * width + x) * 4
                let light =
                    0.2126 * linear[Int(pixels[at])] + 0.7152 * linear[Int(pixels[at + 1])]
                    + 0.0722 * linear[Int(pixels[at + 2])]
                low = min(low, light)
                high = max(high, light)
            }
        }
        return (high + 0.05) / (low + 0.05)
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

    @MainActor func testCodingHandoff() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--handoff-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["details"].waitForExistence(timeout: 12))
        app.buttons["details"].tap()
        let start = app.buttons["handoff-start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        for _ in 0..<8 where !start.isHittable { app.swipeUp() }
        start.tap()
        let task = app.descendants(matching: .any).matching(identifier: "handoff-task").firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["example-studio/checkout"].exists)
        XCTAssertTrue(app.staticTexts["GitHub Copilot cloud agent"].exists)
        // An empty task is refused before anything is proposed.
        app.buttons["handoff-review"].tap()
        XCTAssertTrue(app.staticTexts["handoff-problem"].waitForExistence(timeout: 5))
        task.tap()
        task.typeText("Restore the one-tap trial label.")
        snap("handoff-compose")
        app.buttons["handoff-review"].tap()

        // The card shows the exact destination, branch, account and task. Nothing has been sent.
        let approve = reachable(app.buttons["write-approve"].firstMatch, in: app)
        XCTAssertEqual(approve.label, "Hand off")
        XCTAssertTrue(app.staticTexts["write-status"].firstMatch.label.contains("Nothing has been sent"))
        let card = app.descendants(matching: .any).matching(identifier: "write-review").firstMatch
        for text in [
            "GitHub Copilot cloud agent", "example-studio/checkout", "main", "finn-example on GitHub",
            "Restore the one-tap trial label.", "Blot merges nothing",
        ] {
            XCTAssertTrue(
                card.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists,
                text)
        }
        snap("handoff-review")
        approve.tap()

        // Sent is Working. Ready appears only with the pull request as evidence.
        let status = app.descendants(matching: .any).matching(identifier: "handoff-status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertTrue(status.label.contains("Working"))
        let ready = NSPredicate(format: "label CONTAINS 'Ready'")
        wait(for: [expectation(for: ready, evaluatedWith: status)], timeout: 20)
        XCTAssertTrue(
            app.staticTexts["handoff-evidence"].firstMatch.label.contains("No pull request exists"))
        XCTAssertFalse(app.buttons["handoff-check"].exists)
        snap("handoff-ready")
    }

    @MainActor func testCodingHandoffIsOffWithoutConnection() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "--tour", "--handoff-tour", "--write-off", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        XCTAssertTrue(app.buttons["details"].waitForExistence(timeout: 12))
        app.buttons["details"].tap()
        let options = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@", "Channel options")
        ).firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 8))
        for _ in 0..<4 { app.swipeUp() }
        XCTAssertFalse(app.buttons["handoff-start"].exists)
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
        // Form rows off screen do not exist yet.
        func reach(_ element: XCUIElement) {
            for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
            XCTAssertTrue(element.waitForExistence(timeout: 8))
        }
        // The choice covers every channel, so it lives in Settings.
        XCTAssertTrue(app.buttons["channels"].waitForExistence(timeout: 12))
        app.buttons["channels"].tap()
        XCTAssertTrue(app.buttons["settings"].waitForExistence(timeout: 8))
        app.buttons["settings"].tap()
        let row = app.buttons["sync-settings"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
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
        app.navigationBars.buttons.firstMatch.tap()
        // Back in the sidebar, the same channels are still here.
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
            assertSignedOutGate(app)
            signIn.tap()
            let cancel = app.buttons["consent-cancel"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 10))
            cancel.tap()
            assertSignedOutGate(app)
            app.terminate()
            app.launch()
            assertSignedOutGate(app)
            print("BlotCheck gate-restored")
            signIn.tap()
            let proceed = app.buttons["consent-continue"]
            XCTAssertTrue(proceed.waitForExistence(timeout: 10))
            proceed.tap()
            XCTAssertTrue(proceed.waitForNonExistence(timeout: 10))
            let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            let authentication = system.alerts.containing(
                NSPredicate(format: "label CONTAINS[c] %@", "to sign in")
            ).firstMatch
            if authentication.waitForExistence(timeout: 10) {
                tapAuthenticationButton("Continue", in: authentication, through: app)
            }
            let safari = XCUIApplication(bundleIdentifier: "com.apple.SafariViewService")
            // The sheet and its controls may appear in different accessibility
            // trees. A page can also be replaced during the authorization redirect.
            let first = app.webViews.firstMatch
            let remote = safari.webViews.firstMatch
            let login = NSPredicate(
                format:
                    "label CONTAINS[c] 'log in' OR label CONTAINS[c] 'sign in' OR label CONTAINS[c] 'email address' OR label CONTAINS[c] 'continue with Google'"
            )
            var observations = Set<String>()
            let start = Date()
            func observe(_ tree: StaticString, _ state: StaticString) {
                let bucket: String
                switch Date().timeIntervalSince(start) {
                case ..<15: bucket = "under-15s"
                case ..<30: bucket = "15-30s"
                case ..<60: bucket = "30-60s"
                default: bucket = "60s-plus"
                }
                let event = "BlotProbe \(tree) \(state) \(bucket)"
                if observations.insert(event).inserted { print(event) }
            }
            // Observe only the existing short-circuited queries, never page content.
            func recognizesLogin(_ page: XCUIElement, tree: StaticString) -> Bool {
                guard page.exists else {
                    observe(tree, "page-gone")
                    return false
                }
                if page.descendants(matching: .any).matching(login).firstMatch.exists {
                    observe(tree, "label-match")
                    return true
                }
                guard page.textFields.firstMatch.exists else {
                    observe(tree, "no-field")
                    return false
                }
                let canContinue = page.buttons["Continue"].exists
                observe(tree, canContinue ? "field-with-continue" : "field-without-continue")
                return canContinue
            }
            // Share one wait across presentation, redirects and recognition.
            // A cold Safari service may join the app tree well after launch.
            let deadline = start.addingTimeInterval(60)
            var visible = false
            var sawPage = false
            repeat {
                let inApp = first.exists
                let inSafari = safari.state == .runningForeground && remote.exists
                if !sawPage && (inApp || inSafari) {
                    sawPage = true
                    print("BlotCheck browser-presented")
                }
                if inApp { observe("app", "page") }
                if inSafari { observe("safari", "page") }
                visible =
                    (inApp && recognizesLogin(first, tree: "app"))
                    || (inSafari && recognizesLogin(remote, tree: "safari"))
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
            // The Safari service exposes the page but not the system sheet's top-left ×.
            let close = safari.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.11))
            print("BlotCheck browser-controls")
            close.tap()
            // A remote Safari service can retain a web view after dismissal.
            // Verify the user can actually reopen consent and cancel again.
            XCTAssertTrue(signIn.waitForExistence(timeout: 20))
            XCTAssertTrue(signIn.wait(for: \.isHittable, toEqual: true, timeout: 10))
            assertSignedOutGate(app)
            signIn.tap()
            XCTAssertTrue(cancel.waitForExistence(timeout: 10))
            cancel.tap()
            print("BlotCheck browser-dismissed")
            XCTAssertTrue(visible, "No recognizable sign-in prompt")
        }
    }
#endif
