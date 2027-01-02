import XCTest

final class AccessibilityTests: XCTestCase {
    private static let auditTypes: XCUIAccessibilityAuditType = [
        .hitRegion, .sufficientElementDescription, .elementDetection, .trait,
    ]

    @MainActor private func audit(_ app: XCUIApplication, screen: String) throws {
        var issues: [String] = []
        try app.performAccessibilityAudit(for: Self.auditTypes) { issue in
            // System UIAlertController dimming/chrome produces an element-less elementDetection
            // warning on some iOS 26 simulator sizes (see docs/accessibility-audit.md A11Y-14).
            if screen == "sign-in-alert", issue.auditType == .elementDetection, issue.element == nil {
                return true
            }
            let element =
                issue.element.map { "\($0.elementType.rawValue):'\($0.label)'(\($0.identifier))" } ?? "none"
            issues.append("[\(screen)] \(issue.compactDescription) (element=\(element))")
            return true
        }
        XCTAssertTrue(
            issues.isEmpty, "Accessibility audit failed on \(screen):\n" + issues.joined(separator: "\n"))
    }

    @MainActor func testAuditSignInAndEmptyConversation() throws {
        let app = XCUIApplication()
        app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let signIn = app.buttons["signin"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 12))
        try audit(app, screen: "sign-in-conversation")

        app.buttons["details"].tap()
        XCTAssertTrue(app.staticTexts["Channel options"].waitForExistence(timeout: 8))
        try audit(app, screen: "settings-details")
        app.navigationBars.buttons.firstMatch.tap()

        signIn.tap()
        let cancel = app.alerts.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        try audit(app, screen: "sign-in-alert")
        cancel.tap()
    }

    @MainActor func testAuditMainTourScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--brief-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let due = app.buttons["due"]
        XCTAssertTrue(due.waitForExistence(timeout: 12))
        try audit(app, screen: "conversation-opening")

        due.tap()
        XCTAssertTrue(app.buttons["prepare"].waitForExistence(timeout: 8))
        try audit(app, screen: "channel-brief")
        app.navigationBars.buttons.firstMatch.tap()

        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 8))
        channels.tap()
        let filter = app.descendants(matching: .any).matching(identifier: "needs-you").firstMatch
        XCTAssertTrue(filter.waitForExistence(timeout: 8))
        try audit(app, screen: "sidebar-channels")

        filter.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let blocked = app.buttons["attention-Studio"]
        XCTAssertTrue(blocked.waitForExistence(timeout: 8))
        try audit(app, screen: "needs-you")

        filter.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let studio = app.buttons["channel-Studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 8))
        studio.tap()

        let assignment = app.buttons["assignment"]
        XCTAssertTrue(assignment.waitForExistence(timeout: 8))
        try audit(app, screen: "conversation-assignment-collapsed")
        assignment.tap()
        try audit(app, screen: "conversation-assignment-expanded")

        let thread = app.descendants(matching: .any).matching(identifier: "thread-Checkout review").firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 8))
        if !thread.isHittable { app.swipeUp() }
        thread.tap()
        let replyDraft = app.descendants(matching: .any).matching(identifier: "thread-draft").firstMatch
        XCTAssertTrue(replyDraft.waitForExistence(timeout: 8))
        try audit(app, screen: "worker-thread")
        app.navigationBars.buttons.firstMatch.tap()

        let details = app.buttons["details"]
        XCTAssertTrue(details.waitForExistence(timeout: 8))
        details.tap()
        let history = app.descendants(matching: .any).matching(identifier: "work-history").firstMatch
        for _ in 0..<5 where !(history.exists && history.isHittable) { app.swipeUp() }
        XCTAssertTrue(history.waitForExistence(timeout: 8))
        try audit(app, screen: "settings-studio-details")

        history.tap()
        XCTAssertTrue(app.navigationBars["All results"].waitForExistence(timeout: 8))
        try audit(app, screen: "work-and-results")

        let saved = app.descendants(matching: .any).matching(identifier: "saved-answer").firstMatch
        if saved.waitForExistence(timeout: 3) {
            saved.tap()
            if app.staticTexts["result-answer"].waitForExistence(timeout: 5) {
                try audit(app, screen: "answer-review")
            }
        }
    }
}
