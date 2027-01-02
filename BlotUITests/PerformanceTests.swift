import XCTest

final class PerformanceTests: XCTestCase {
    @MainActor func testSignedOutLaunch() {
        let app = signedOut()
        measureLaunch(app, metric: XCTClockMetric()) { signedOutButton(in: app) }
    }

    @MainActor func testSignedOutLaunchMemory() {
        let app = signedOut()
        measureLaunch(app, metric: XCTMemoryMetric(application: app)) { signedOutButton(in: app) }
    }

    #if DEBUG
        @MainActor func testTourLaunch() {
            let app = tour()
            measureLaunch(app, metric: XCTClockMetric()) { draft(in: app) }
        }

        @MainActor func testTourLaunchMemory() {
            let app = tour()
            measureLaunch(app, metric: XCTMemoryMetric(application: app)) { draft(in: app) }
        }

        @MainActor func testTourIdleCPU() {
            let app = tour()
            app.launch()
            XCTAssertTrue(app.buttons["assignment"].firstMatch.waitForExistence(timeout: 15))
            let options = XCTMeasureOptions()
            options.iterationCount = 3
            measure(metrics: [XCTCPUMetric(application: app)], options: options) {
                Thread.sleep(forTimeInterval: 2)
            }
        }

        @MainActor func testLargeTourLaunch() {
            let app = tour(large: true)
            measureLaunch(app, metric: XCTClockMetric()) { draft(in: app) }
        }

        @MainActor func testLargeTourLaunchMemory() {
            let app = tour(large: true)
            measureLaunch(app, metric: XCTMemoryMetric(application: app)) { draft(in: app) }
        }

        @MainActor func testLargeArchiveLaunch() {
            let app = largeArchive()
            measureLaunch(app, metric: XCTClockMetric(), seedArchive: true) { draft(in: app) }
        }

        @MainActor func testLargeArchiveLaunchMemory() {
            let app = largeArchive()
            measureLaunch(app, metric: XCTMemoryMetric(application: app), seedArchive: true) {
                draft(in: app)
            }
        }

        @MainActor func testLargeArchiveScroll() {
            let app = largeArchive()
            app.launch()
            let transcript = app.scrollViews["conversation-transcript"]
            XCTAssertTrue(transcript.waitForExistence(timeout: 15))
            measure(metrics: [XCTHitchMetric(application: app), XCTMemoryMetric(application: app)]) {
                for _ in 0..<4 { transcript.swipeDown(velocity: .fast) }
                for _ in 0..<4 { transcript.swipeUp(velocity: .fast) }
            }
        }

        @MainActor func testLargeArchiveTyping() {
            let app = largeArchive()
            app.launch()
            let field = draft(in: app)
            XCTAssertTrue(field.waitForExistence(timeout: 15))
            field.tap()
            let text = "measure composer input"
            let options = XCTMeasureOptions()
            options.iterationCount = 1
            measure(
                metrics: [
                    XCTClockMetric(), XCTHitchMetric(application: app), XCTMemoryMetric(application: app),
                ],
                options: options
            ) {
                field.typeText(text)
            }
            XCTAssertTrue((field.value as? String)?.contains(text) == true)
            app.terminate()
            app.launch()
            let restored = draft(in: app)
            XCTAssertTrue(restored.waitForExistence(timeout: 15))
            XCTAssertTrue((restored.value as? String)?.contains(text) == true)
        }

        @MainActor private func tour(large: Bool = false) -> XCUIApplication {
            let app = XCUIApplication()
            app.launchArguments = large ? ["--tour", "--perf-500"] : ["--tour"]
            return app
        }

        @MainActor private func largeArchive() -> XCUIApplication {
            let app = XCUIApplication()
            app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
            app.launchArguments = ["--perf-500-archive"]
            return app
        }

        @MainActor private func draft(in app: XCUIApplication) -> XCUIElement {
            app.descendants(matching: .any)["draft"].firstMatch
        }
    #endif

    @MainActor private func signedOut() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        #if DEBUG
            app.launchEnvironment["BLOT_UI_TEST"] = UUID().uuidString
            app.launchArguments.append("--signed-out")
        #endif
        return app
    }

    @MainActor private func signedOutButton(in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", "Continue with ChatGPT")).firstMatch
    }

    @MainActor private func measureLaunch(
        _ app: XCUIApplication, metric: XCTMetric, seedArchive: Bool = false, control: () -> XCUIElement
    ) {
        continueAfterFailure = false
        if seedArchive {
            app.launch()
            XCTAssertTrue(control().waitForExistence(timeout: 15))
            app.terminate()
        }
        let options = XCTMeasureOptions()
        options.invocationOptions = [.manuallyStart]
        measure(metrics: [metric], options: options) {
            app.terminate()
            startMeasuring()
            app.launch()
        }
        XCTAssertTrue(control().waitForExistence(timeout: 15))
        XCTAssertTrue(control().isHittable)
    }
}
