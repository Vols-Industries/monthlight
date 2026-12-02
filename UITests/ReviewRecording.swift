import XCTest

/// The screen recording App Review asks for (Guideline 2.1): the typical flow on a real iPhone, from launch.
/// XCTest records the device's screen while a UI test runs; keep the recording of a passing test with
/// `systemAttachmentLifetime = "keepAlways"` on the scheme's TestAction, then export it from the result bundle
/// (`xcrun xcresulttool export attachments`). Skipped unless TEST_RUNNER_REVIEW_RECORDING is set.
///
/// The flow only reads: it opens an event and the new-event editor (cancelled), and completes no reminder.
final class ReviewRecording: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["REVIEW_RECORDING"] != nil else {
            throw XCTSkip("Set TEST_RUNNER_REVIEW_RECORDING=1 to run the review recording flow.")
        }
        continueAfterFailure = false
    }

    private func pause(_ seconds: Double = 1.2) { Thread.sleep(forTimeInterval: seconds) }

    private func allowIfAsked() {
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 4) else { return }
        pause(1.5)
        for label in ["Allow Full Access", "Allow", "OK"] where alert.buttons[label].firstMatch.exists {
            alert.buttons[label].firstMatch.tap(); pause(); return
        }
    }

    /// Home Screen, then the app's icon, as a person opens it. The icon's page is found by swiping.
    private func openFromHomeScreen(_ name: String) {
        app.terminate()
        XCUIDevice.shared.press(.home); pause(2.5)
        let icon = springboard.icons[name]
        for direction in [0, 1] where !(icon.exists && icon.isHittable) {
            for _ in 0..<12 where !(icon.exists && icon.isHittable) {
                if direction == 0 { springboard.swipeLeft() } else { springboard.swipeRight() }
                pause(0.7)
            }
        }
        if icon.exists && icon.isHittable { pause(1.5); icon.tap() } else { app.activate() }
    }

    private func healthSheetIfAsked() {
        for host in [app, XCUIApplication(bundleIdentifier: "com.apple.Health")] {
            let all = host.descendants(matching: .any).matching(NSPredicate(format: "label == 'Turn On All'")).firstMatch
            guard all.waitForExistence(timeout: 5) else { continue }
            pause(1.5); all.tap(); pause(1.5)
            host.buttons["Allow"].firstMatch.tap(); pause(2)
            return
        }
        print("HEALTH-TREE-BEGIN\n\(app.debugDescription)\nHEALTH-TREE-END")
    }

    /// Before the take: leaves the Home Screen on the icon's page. With REVIEW_GRANT it also allows the
    /// calendars, the Reminders and Health once, which shows that each prompt can be answered by the take.
    func test1Prepare() throws {
        if ProcessInfo.processInfo.environment["REVIEW_GRANT"] != nil {
            app.launch()
            XCTAssertTrue(app.buttons["Next month"].waitForExistence(timeout: 20))
            if app.buttons["Connect calendars"].exists { app.buttons["Connect calendars"].tap(); allowIfAsked() }
            app.swipeUp(); pause()
            let reminders = app.buttons["Connect Apple Reminders"]
            if reminders.exists {
                reminders.tap(); allowIfAsked()
                expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: reminders)
                waitForExpectations(timeout: 15)
            }
            app.swipeDown(); pause()
            app.buttons["Fitness dashboard"].firstMatch.tap(); pause(2)
            app.buttons["Connect Apple Health"].firstMatch.tap(); healthSheetIfAsked(); pause(3)
            print("FITNESS-TREE-BEGIN\n\(app.debugDescription)\nFITNESS-TREE-END")
        }
        app.terminate()
        XCUIDevice.shared.press(.home); pause(2)
        let icon = springboard.icons["Monthlight"]
        for direction in [0, 1] where !(icon.exists && icon.isHittable) {
            for _ in 0..<12 where !(icon.exists && icon.isHittable) {
                if direction == 0 { springboard.swipeLeft() } else { springboard.swipeRight() }
                pause(0.7)
            }
        }
        XCTAssertTrue(icon.isHittable)
    }

    func test0Explore() throws {
        guard ProcessInfo.processInfo.environment["REVIEW_EXPLORE"] != nil else { throw XCTSkip("explore only") }
        XCUIDevice.shared.press(.home); pause(2)
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62)).press(forDuration: 1.4); pause(1.5)
        print("TREE-1-BEGIN\n\(springboard.debugDescription)\nTREE-1-END")
        XCUIDevice.shared.press(.home)
    }

    func test2Recording() throws {
        openFromHomeScreen("Monthlight")
        XCTAssertTrue(app.buttons["Next month"].waitForExistence(timeout: 15)); pause(2)

        if app.buttons["Connect calendars"].exists {
            app.buttons["Connect calendars"].tap(); allowIfAsked(); pause(2)
        }
        pause(1.5)

        // The month: forward, back, then a few days until one has events.
        app.buttons["Next month"].tap(); pause(2)
        app.buttons["Previous month"].tap(); pause(1.5)
        let meeting = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Open meeting:'")).firstMatch
        let days = (ProcessInfo.processInfo.environment["REVIEW_DAYS"] ?? "3,4,5,6,7,8").split(separator: ",").compactMap { Int($0) }
        for number in days {
            let cell = app.staticTexts["\(number)"].firstMatch
            guard cell.exists && cell.isHittable else { continue }
            cell.tap(); pause(1.3)
            if meeting.exists { break }
        }
        if meeting.exists && meeting.isHittable {
            meeting.tap(); pause(3)
            let done = app.buttons["meetingDetails.done"].firstMatch
            if done.waitForExistence(timeout: 5) { done.tap() } else { app.swipeDown(velocity: .fast) }
            pause(1.5)
        }

        // Apple's own editor for a new event, cancelled: nothing is saved.
        let add = app.buttons["Add event"]
        if add.isEnabled {
            add.tap(); pause(3)
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.waitForExistence(timeout: 5) { cancel.tap(); pause(1.5) }
            let discard = app.buttons["Discard Changes"].firstMatch
            if discard.exists { discard.tap(); pause() }
        }

        // To do.
        app.swipeUp(); pause(1.5)
        if app.buttons["Connect Apple Reminders"].exists {
            app.buttons["Connect Apple Reminders"].tap(); allowIfAsked(); pause(2.5)
        }
        pause(2)
        // Complete a reminder and take it back; only with REVIEW_COMPLETE, on a demo list.
        let complete = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Complete reminder:'")).firstMatch
        if ProcessInfo.processInfo.environment["REVIEW_COMPLETE"] != nil, complete.exists, complete.isHittable {
            complete.tap(); pause(2.5)
            let undo = app.buttons["Undo completion"]
            if undo.waitForExistence(timeout: 5) { undo.tap(); pause(2) }
        }
        app.swipeDown(); pause(1.2)
        app.buttons["Today"].tap(); pause(1.5)

        // Fitness dashboard.
        app.buttons["Fitness dashboard"].firstMatch.tap(); pause(2)
        let connect = app.buttons["Connect Apple Health"].firstMatch
        if connect.waitForExistence(timeout: 5) { connect.tap(); healthSheetIfAsked() }
        pause(4)
        app.swipeUp(); pause(2)
        app.buttons["Done"].firstMatch.tap(); pause(1.5)

        // Settings: the To Do and steps sections, the calendars, About.
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5)); pause(2.5)
        app.swipeUp(); pause(2)
        app.swipeUp(); pause(2.5)
        app.buttons["Done"].firstMatch.tap(); pause(2)

        XCUIDevice.shared.press(.home); pause(2.5)
    }
}
