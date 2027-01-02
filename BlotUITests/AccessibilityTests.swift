import XCTest

extension XCUIApplication {
    @MainActor func revealInReview(_ element: XCUIElement) {
        // At the largest text size on SE, a standard swipe can start on the pinned actions.
        let start = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.52))
        let end = coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        for _ in 0..<12 {
            if element.exists && element.isHittable { return }
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertTrue(element.exists && element.isHittable, "Could not reveal \(element)")
    }
}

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
        app.launchArguments = ["--signed-out", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let signIn = app.buttons["signin"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 12))
        try audit(app, screen: "sign-in-conversation")

        signIn.tap()
        let cancel = app.buttons["consent-cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        let capture = XCTAttachment(screenshot: app.screenshot())
        capture.name = "ChatGPT-consent"
        capture.lifetime = .keepAlways
        add(capture)
        app.revealInReview(app.staticTexts["Recipient: OpenAI."])
        try audit(app, screen: "sign-in-consent")
        cancel.tap()
    }

    @MainActor func testAuditMainTourScreens() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--tour", "--brief-tour", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        let channelPage = app.buttons["details"]
        XCTAssertTrue(channelPage.waitForExistence(timeout: 12))
        try audit(app, screen: "conversation-opening")

        channelPage.tap()
        XCTAssertTrue(app.buttons["channel-more-menu"].waitForExistence(timeout: 8))
        try audit(app, screen: "channel-brief")
        app.navigationBars.buttons.firstMatch.tap()

        let channels = app.buttons["channels"]
        XCTAssertTrue(channels.waitForExistence(timeout: 8))
        channels.tap()
        let blocked = app.buttons["attention-item"].firstMatch
        XCTAssertTrue(blocked.waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons.matching(identifier: "attention-item").count, 1)
        try audit(app, screen: "sidebar-channels")

        let studio = app.buttons["channel-Studio"]
        XCTAssertTrue(studio.waitForExistence(timeout: 8))
        for _ in 0..<4 where !studio.isHittable { app.swipeUp() }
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
        try audit(app, screen: "settings-studio-details")
        let history = app.buttons["All recent"]
        for _ in 0..<5 where !history.isHittable { app.swipeUp() }
        if history.isHittable {
            history.tap()
            XCTAssertTrue(app.navigationBars["All recent"].waitForExistence(timeout: 8))
            try audit(app, screen: "work-and-results")
        } else {
            for _ in 0..<4 { app.swipeDown() }
        }

        let saved = app.descendants(matching: .any).matching(identifier: "saved-answer").firstMatch
        if saved.waitForExistence(timeout: 3) {
            saved.tap()
            if app.descendants(matching: .any)["result-answer"].firstMatch.waitForExistence(timeout: 5) {
                try audit(app, screen: "answer-review")
            }
        }
    }
}
