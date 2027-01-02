import XCTest

/// UI tests for the visual system. See the ownership table in docs/design.md.
extension BlotUITests {
    @MainActor func testInkGalleryModes() {
        continueAfterFailure = false
        let modes: [(name: String, arguments: [String], expected: String)] = [
            ("Light", [], "Ink gallery"),
            ("Dark", ["--gallery-dark"], "Ink gallery"),
            ("LargeText", ["--gallery-large-text"], "Ink gallery"),
            ("ReduceMotion", ["--gallery-reduce-motion"], "Reduce Motion · Still beads"),
            (
                "ReduceTransparency", ["--gallery-reduce-transparency"],
                "Reduce Transparency · Solid controls"
            ),
            ("IncreaseContrast", ["--gallery-increase-contrast"], "Increase Contrast · Stronger edges"),
        ]
        let app = XCUIApplication()
        for mode in modes {
            app.launchArguments =
                ["--ink-gallery", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + mode.arguments
            app.launch()
            let screenshotName = "InkGallery-" + mode.name
            capture(screenshotName, after: app.staticTexts[mode.expected])
            if mode.arguments.isEmpty {
                let confirm = app.buttons["Confirm activity"]
                XCTAssertTrue(confirm.waitForExistence(timeout: 5))
                confirm.tap()
            }
            app.terminate()
        }
    }
}
