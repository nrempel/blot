import XCTest

final class MultiModelUITests: XCTestCase {
    @MainActor private func snap(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor private func openSettings(_ app: XCUIApplication) {
        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 12))
        channels.tap()
        let settings = app.buttons["settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 8))
    }

    @MainActor func testAccountsAddKeyAndModelPicker() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--tour", "--multimodel-fixtures",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()

        // 1. Conversation toolbar Liquid Glass model picker (progressive disclosure)
        let toolbarPicker = app.buttons["model-picker-toolbar"]
        XCTAssertTrue(toolbarPicker.waitForExistence(timeout: 12))
        toolbarPicker.tap()
        XCTAssertTrue(app.buttons["Add Claude…"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Add Grok…"].exists)
        snap(app, "ModelPicker-ProgressiveDisclosure")

        // Deep-link from Model Picker -> Add Claude key (no redundant section header)
        app.buttons["Add Claude…"].tap()
        XCTAssertTrue(app.navigationBars["Add Claude key"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["provider-key-paste"].exists)
        XCTAssertTrue(app.staticTexts["provider-key-payer"].exists)
        XCTAssertFalse(app.staticTexts["Claude API key"].exists)
        snap(app, "AddKey-Claude-Empty")

        // Expand Details disclosure
        let details = app.buttons["Details"]
        if details.waitForExistence(timeout: 4) {
            details.tap()
            snap(app, "AddKey-Claude-Details")
        }

        // Live local format validation error
        let field = app.secureTextFields["provider-key-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("bad-key")
        XCTAssertTrue(app.staticTexts["provider-key-format-error"].waitForExistence(timeout: 4))

        // Typing a valid fixture Claude key auto-saves and pops back to the conversation
        field.tap()
        let clear = String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10)
        field.typeText(clear + "sk-ant-fixture-12345678")
        XCTAssertTrue(toolbarPicker.waitForExistence(timeout: 10))

        // Model picker now shows Claude grouped with its payer header (Fixture shown once in header)
        toolbarPicker.tap()
        XCTAssertTrue(
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'Claude Sonnet'")).firstMatch
                .waitForExistence(timeout: 6))
        snap(app, "ModelPicker-ClaudeConnected")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()

        // Settings -> Accounts
        openSettings(app)
        snap(app, "Settings-After")
        app.staticTexts["Accounts"].tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["ChatGPT"].exists)
        XCTAssertTrue(app.staticTexts["OpenAI"].exists)
        XCTAssertTrue(app.staticTexts["Claude"].exists)
        XCTAssertTrue(app.staticTexts["Grok"].exists)

        // Add Grok xai- chat key -> row shows "Add Grok Build key" for the missing crsr_ key
        let addGrok = app.buttons["add-key-grok"]
        XCTAssertTrue(addGrok.waitForExistence(timeout: 6))
        addGrok.tap()
        XCTAssertTrue(app.navigationBars["Add Grok key"].waitForExistence(timeout: 8))
        let grokField = app.secureTextFields["provider-key-field"]
        XCTAssertTrue(grokField.waitForExistence(timeout: 6))
        grokField.tap()
        grokField.typeText("xai-fixture-12345678")
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["add-missing-key-grok"].waitForExistence(timeout: 6))
        snap(app, "Accounts-ConnectedClaudeAndGrokChat")

        // Verify Remove flow on Claude
        let removeClaude =
            app.buttons["remove-key-claude"].exists
            ? app.buttons["remove-key-claude"] : app.buttons["Remove"].firstMatch
        XCTAssertTrue(removeClaude.waitForExistence(timeout: 6))
        removeClaude.tap()
        let confirmRemove =
            app.buttons["confirm-remove-claude"].exists
            ? app.buttons["confirm-remove-claude"] : app.buttons["Remove Claude key"]
        XCTAssertTrue(confirmRemove.waitForExistence(timeout: 6))
        confirmRemove.tap()
        XCTAssertTrue(app.buttons["add-key-claude"].waitForExistence(timeout: 6))
        snap(app, "Accounts-AfterRemoveClaude")
    }

    @MainActor func testAccountsDarkAX5() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = [
            "--tour", "--dark-tour", "--multimodel-fixtures", "--multimodel-connected",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityExtraExtraExtraLarge",
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()

        openSettings(app)
        app.staticTexts["Accounts"].tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 8))
        snap(app, "Accounts-Dark-AX5")
    }
}
