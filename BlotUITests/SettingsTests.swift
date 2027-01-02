import XCTest

extension BlotUITests {
    @MainActor func testSettingsAfterReturningFromAChannel() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--brief-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        XCTAssertTrue(details.label.contains("Finance"))
        details.tap()
        XCTAssertTrue(app.buttons["Add to channel"].waitForExistence(timeout: 8))
        app.navigationBars.buttons.firstMatch.tap()
        for channel in ["Studio", "General"] {
            app.buttons["channels"].tap()
            app.buttons["channel-" + channel].tap()
            app.buttons["channels"].tap()
            app.buttons["settings"].tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
            let connections = app.staticTexts["Connections"]
            XCTAssertTrue(connections.waitForExistence(timeout: 5))
            XCTAssertTrue(connections.isHittable)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "SettingsAfterReturn"
            shot.lifetime = .keepAlways
            add(shot)
            connections.tap()
            XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 8))
            app.navigationBars["Connections"].buttons.firstMatch.tap()
            app.navigationBars["Settings"].buttons.firstMatch.tap()
            app.buttons["channel-General"].tap()
        }
    }

    /// Stop before discovery or any request to a provider.
    @MainActor private func checkServerSetup(
        _ app: XCUIApplication, savedKey: Bool, fromMarketplace: Bool = false
    ) {
        let add = app.buttons[fromMarketplace ? "Add custom server" : "add-server"]
        for _ in 0..<6 where !(add.exists && add.isHittable) { app.swipeDown() }
        add.tap()
        let purpose = app.staticTexts["Connect to see which read-only tools this server offers."]
        XCTAssertTrue(purpose.waitForExistence(timeout: 8))
        let warning = app.staticTexts[
            "Blot hasn’t reviewed servers outside the list. This server isn’t available in chat."
        ]
        XCTAssertTrue(warning.exists)
        XCTAssertLessThan(purpose.frame.minY, warning.frame.minY)
        let approval = app.staticTexts["Computer tasks need your separate approval to use these tools."]
        XCTAssertEqual(approval.exists, savedKey)
        keep(savedKey ? "Server-setup-saved" : "Server-setup", after: purpose)
        XCTAssertFalse(app.descendants(matching: .any)["background-use"].exists)
        let address = app.textFields["server-address"]
        let name = app.textFields["server-account-name"]
        for _ in 0..<4 where !(address.exists && address.isHittable) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.staticTexts["Example: https://example.com/mcp"].exists)
        address.tap()
        address.typeText("https://example.com/mcp\n")
        // Next should focus the name without a second tap or a discovery request.
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("Home\n")
        XCTAssertEqual(name.value as? String, "Home")
        XCTAssertTrue(app.staticTexts["Account name (optional)"].exists)
        XCTAssertTrue(app.staticTexts["Example: Work"].exists)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(
            app.navigationBars[fromMarketplace ? "Connections" : "Advanced"].waitForExistence(timeout: 8))
    }

    @MainActor func testSettingsFitsAndSeparatesConnections() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--tour", "--plan-limit-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        channels.tap()
        let settings = app.buttons["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["ChatGPT account"].isHittable)
        XCTAssertTrue(app.buttons["plan-model"].exists)
        XCTAssertTrue(app.staticTexts["Using ChatGPT plan · Manage usage"].isHittable)
        XCTAssertTrue(app.staticTexts["Privacy"].isHittable)
        XCTAssertTrue(app.staticTexts["About"].isHittable)
        app.staticTexts["ChatGPT account"].tap()
        XCTAssertTrue(
            app.staticTexts["Real ChatGPT accounts aren’t available in the fictional tour."]
                .waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Sign out"].exists)
        app.navigationBars["ChatGPT accounts"].buttons["Settings"].tap()
        app.staticTexts["Connections"].tap()
        XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["connector-github"].exists)
        XCTAssertFalse(app.buttons["connector-linear"].exists)
        XCTAssertTrue(
            app.staticTexts["Real server connections aren’t available in the fictional tour."].exists)
        XCTAssertFalse(app.staticTexts["OpenAI API key (optional)"].exists)
        let github = app.buttons["connector-github"]
        XCTAssertEqual(github.value as? String, "Connect")
        github.tap()
        let manageGitHub = app.buttons["Manage GitHub access"]
        XCTAssertTrue(manageGitHub.waitForExistence(timeout: 8))
        manageGitHub.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["github-binding"].firstMatch.waitForExistence(timeout: 8))
        app.navigationBars["GitHub"].buttons.firstMatch.tap()
        XCTAssertTrue(manageGitHub.waitForExistence(timeout: 8))
        app.navigationBars["GitHub"].buttons.firstMatch.tap()
        app.buttons["connections-advanced"].firstMatch.tap()
        app.buttons["Advanced"].tap()
        XCTAssertTrue(app.navigationBars["Advanced"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["add-server"].exists)
        XCTAssertTrue(app.staticTexts["OpenAI API key (optional)"].exists)
        XCTAssertFalse(app.buttons["Add API key"].exists)
    }

    /// The channel page and Settings show the same marketplace.
    @MainActor func testConnectionsLeadWithThisIPhone() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--synthetic-stream-recovery", "--google-test-server", "--microsoft-test-server",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        func reveal(_ element: XCUIElement) {
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
            for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(element.isHittable)
        }
        func checkDirectory(_ name: String) {
            XCTAssertTrue(app.navigationBars["Connections"].waitForExistence(timeout: 8))
            let calendar = app.buttons["connector-calendar"]
            capture(name, after: calendar)
            XCTAssertTrue(calendar.isHittable)
            XCTAssertEqual(calendar.value as? String, "Connect")
            let hero = app.buttons["connections-hero"]
            XCTAssertEqual(hero.label, "0 connected")
            XCTAssertTrue(app.staticTexts["For you"].exists)
            XCTAssertEqual(app.buttons.matching(identifier: "connector-calendar").count, 1)
            XCTAssertFalse(app.staticTexts["Unlock Keychain and try again."].exists)
            hero.tap()
            XCTAssertTrue(app.staticTexts["No connected services yet."].waitForExistence(timeout: 5))
            XCTAssertFalse(app.staticTexts["For you"].exists)
            hero.tap()
            app.buttons["iPhone"].tap()
            XCTAssertTrue(calendar.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["connector-linear"].exists)
            app.buttons["All"].tap()
            let search = app.textFields["connections-search"]
            XCTAssertTrue(search.exists)
            search.tap()
            search.typeText("Linear")
            XCTAssertTrue(app.buttons["connector-linear"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["connector-calendar"].exists)
            app.buttons["Clear search"].tap()
            XCTAssertEqual(search.value as? String, "Search connections")
            for _ in 0..<4 where !calendar.isHittable { app.swipeDown(velocity: .slow) }
            XCTAssertTrue(calendar.isHittable)
            XCTAssertFalse(app.staticTexts["Not configured in this build"].exists)
            XCTAssertFalse(app.staticTexts["Public GitHub"].exists)
            let google = app.buttons["connector-google"]
            reveal(google)
            XCTAssertEqual(google.value as? String, "Connect")
            reveal(app.buttons["connector-microsoft"])
            reveal(app.buttons["connector-linear"])
            let notion = app.buttons["connector-com.notion/mcp"]
            reveal(notion)
            capture(name + "-end", after: notion)
        }

        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 12))
        details.firstMatch.tap()
        let options = app.buttons["Channel options"]
        XCTAssertTrue(options.waitForExistence(timeout: 8))
        reveal(options)
        options.tap()
        let link = app.buttons["channel-connections"]
        reveal(link)
        XCTAssertTrue(app.buttons["proactive-updates-link"].exists)
        XCTAssertTrue(app.buttons["Memory"].exists)
        XCTAssertTrue(app.buttons["Manage"].exists)
        link.tap()
        checkDirectory("Connections-channel")
        app.terminate()

        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launch()
        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        channels.tap()
        let settings = app.buttons["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        let row = app.staticTexts["Connections"]
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        reveal(row)
        row.tap()
        checkDirectory("Connections-settings")
        app.buttons["connections-advanced"].firstMatch.tap()
        app.buttons["Advanced"].tap()
        keep("Connections-advanced", after: app.buttons["add-server"])
        app.navigationBars["Advanced"].buttons.firstMatch.tap()
        app.buttons["connections-advanced"].firstMatch.tap()
        checkServerSetup(app, savedKey: false, fromMarketplace: true)
    }

    @MainActor func testSettingsAddsAndRemovesAPIKey() throws {
        guard let port = ProcessInfo.processInfo.environment["BLOT_COMPUTER_TEST_SERVER"], UInt16(port) != nil
        else { throw XCTSkip("Start scripts/agents-test-server.py and pass its port.") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--computer-test-server", port, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        func reveal(_ element: XCUIElement, above: Bool = false) {
            for _ in 0..<10 where !(element.exists && element.isHittable) {
                if above { app.swipeDown() } else { app.swipeUp() }
            }
            XCTAssertTrue(element.isHittable)
        }
        func openAdvanced() {
            channels.tap()
            let settings = app.buttons["settings"]
            XCTAssertTrue(settings.waitForExistence(timeout: 8))
            settings.tap()
            app.staticTexts["Connections"].tap()
            let advanced = app.buttons["connections-advanced"].firstMatch
            reveal(advanced)
            advanced.tap()
            app.buttons["Advanced"].tap()
            XCTAssertTrue(app.navigationBars["Advanced"].waitForExistence(timeout: 8))
        }
        openAdvanced()
        let addKey = app.buttons["Add API key"]
        reveal(addKey)
        keep("Advanced-no-key", after: addKey)
        XCTAssertFalse(app.staticTexts["Saved on this iPhone"].exists)
        XCTAssertFalse(app.buttons["Remove key"].exists)
        addKey.tap()
        keep("Advanced-add-key", after: app.navigationBars["Add API key"])
        XCTAssertTrue(
            app.staticTexts[
                "This optional key lets Blot browse the web or finish a task after you close the app. Ordinary chat doesn’t need it."
            ].exists)
        reveal(app.buttons["computer-next-limit"])
        app.buttons["computer-next-limit"].tap()
        reveal(app.buttons["computer-next-paste"])
        app.buttons["computer-next-paste"].tap()

        let key = app.secureTextFields["computer-key"]
        XCTAssertTrue(key.waitForExistence(timeout: 8))
        key.tap()
        key.typeText("invalid")
        app.buttons["computer-connect"].tap()
        XCTAssertTrue(
            app.staticTexts[
                "That doesn’t look like an OpenAI API key. Keys start with sk-. Never paste a ChatGPT password or token."
            ].waitForExistence(timeout: 5))
        key.tap()
        key.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "invalid".count))
        key.typeText("sk-test-server-not-a-real-key-0000")
        app.buttons["computer-connect"].tap()

        let saved = app.staticTexts["Saved on this iPhone"]
        XCTAssertTrue(app.navigationBars["Advanced"].waitForExistence(timeout: 8))
        reveal(saved)
        XCTAssertTrue(app.staticTexts["Use a computer"].exists)
        XCTAssertFalse(addKey.exists)
        keep("Advanced-saved", after: saved)
        checkServerSetup(app, savedKey: true)

        // Check with a saved key: without it the button would always be hidden.
        app.terminate()
        app.launch()
        let add = app.buttons["composer-add"]
        XCTAssertTrue(add.waitForExistence(timeout: 12))
        add.tap()
        reveal(app.buttons["Public GitHub"])
        let background = app.buttons["keep-going-composer"]
        keep("Add-connected-empty", after: app.buttons["Public GitHub"])
        XCTAssertFalse(background.exists)
        app.buttons["Done"].tap()
        let draft = app.descendants(matching: .any).matching(identifier: "draft").firstMatch
        draft.tap()
        draft.typeText("Check opening hours")
        add.tap()
        reveal(background)
        keep("Add-connected-draft", after: background)
        app.buttons["Done"].tap()
        openAdvanced()
        let remove = app.buttons["Remove key"]
        reveal(remove)
        remove.tap()
        let confirm = app.buttons["computer-delete-confirm"]
        reveal(app.buttons["Keep key"])
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        app.buttons["Keep key"].tap()
        reveal(saved, above: true)
        reveal(remove)
        remove.tap()
        reveal(confirm)
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 8))
        app.terminate()
        app.launch()
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        openAdvanced()
        reveal(addKey)
        XCTAssertFalse(saved.exists)
    }

    @MainActor func testAuthenticationSessionLoopbackDenial() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--signed-out", "--check-loopback-denial", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        assertSignedOutGate(app)
        app.buttons["signin"].tap()
        let proceed = app.buttons["consent-continue"]
        XCTAssertTrue(proceed.waitForExistence(timeout: 8))
        proceed.tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let authentication = springboard.alerts.containing(
            NSPredicate(format: "label CONTAINS[c] %@", "to sign in")
        ).firstMatch
        XCTAssertTrue(authentication.waitForExistence(timeout: 8))
        tapAuthenticationButton("Continue", in: authentication, through: app)
        let denied = app.alerts.staticTexts["ChatGPT plan access wasn’t granted. Your draft is saved."]
        XCTAssertTrue(denied.waitForExistence(timeout: 25))
        app.alerts.buttons["OK"].tap()
        assertSignedOutGate(app)
        XCTAssertTrue(app.buttons["signin"].isHittable)
    }

    @MainActor func tapAuthenticationButton(
        _ label: String, in alert: XCUIElement, through app: XCUIApplication
    ) {
        let button = alert.buttons[label]
        XCTAssertTrue(button.exists)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(
            CGVector(dx: button.frame.midX - app.frame.minX, dy: button.frame.midY - app.frame.minY)
        )
        .tap()
    }
}
