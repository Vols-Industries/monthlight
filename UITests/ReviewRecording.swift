import XCTest

/// The screen recording App Review asks for (Guideline 2.1): the typical flow on a real iPhone, from launch.
/// XCTest records the device's screen while a UI test runs; keep the recording of a passing test with
/// `systemAttachmentLifetime = "keepAlways"` on the scheme's TestAction, then export it from the result bundle
/// (`xcrun xcresulttool export attachments`). Skipped unless TEST_RUNNER_REVIEW_RECORDING is set.
///
/// The flow only reads: it opens an event and the new-event editor (cancelled). With REVIEW_COMPLETE it also
/// completes the first reminder and takes that back at once (meant for the demo list of `ReviewToDoSeed`).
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

    /// A notification banner covers the toolbar and takes the taps: wait until it has gone.
    private func waitForNoBanner() {
        let banner = springboard.otherElements["NotificationShortLookView"]
        var waited = 0.0
        while banner.exists && waited < 12 { pause(0.5); waited += 0.5 }
    }

    /// Home Screen, then the app's icon, as a person opens it. The icon's page is found by swiping.
    private func openFromHomeScreen(_ name: String) {
        app.terminate()
        XCUIDevice.shared.press(.home); pause(2.5)
        let icon = springboard.icons[name]
        _ = icon.waitForExistence(timeout: 12)   // while the build is installed the icon carries another label
        for direction in [0, 1] where !(icon.exists && icon.isHittable) {
            for _ in 0..<12 where !(icon.exists && icon.isHittable) {
                if direction == 0 { springboard.swipeLeft() } else { springboard.swipeRight() }
                pause(0.7)
            }
        }
        if icon.exists && icon.isHittable { pause(1.5); icon.tap() } else { app.activate() }
    }

    /// Health's own sheet, shown inside the app: all topics on, Continue at the end of the list, then how much
    /// to share (the past 30 days are enough for today's activity) and Allow.
    private func healthSheetIfAsked() {
        let all = app.cells["UIA.Health.AuthSheet.AllCategoryButton"]
        guard all.waitForExistence(timeout: 6) else { return }
        pause(1.5); all.tap(); pause(1.5)
        let list = app.tables.containing(.cell, identifier: "UIA.Health.AuthSheet.AllCategoryButton").firstMatch
        let next = list.staticTexts.matching(NSPredicate(format: "label IN {'Continue', 'Allow'}")).firstMatch
        for _ in 0..<4 where !(next.exists && next.isHittable) { list.swipeUp(); pause(0.8) }
        pause(1); next.tap(); pause(2)
        let recent = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Past 30 Days and Future Data'")).firstMatch
        guard recent.waitForExistence(timeout: 5) else { return }
        pause(1); recent.tap(); pause(1.5)
        let allow = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Allow'"))
            .allElementsBoundByIndex.first { $0.isHittable }
        if let allow { allow.tap(); pause(2.5) } else { print("HEALTH-TREE-BEGIN\n\(app.debugDescription)\nHEALTH-TREE-END") }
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
        // A reinstall puts the icon back on the Home Screen late: look again for a while.
        let icon = springboard.icons["Monthlight"]
        for round in 0..<8 where !(icon.exists && icon.isHittable) {
            if round == 4 { app.launch(); pause(2); app.terminate() }   // asks for nothing by itself
            XCUIDevice.shared.press(.home); pause(2)
            for direction in [0, 1] where !(icon.exists && icon.isHittable) {
                for _ in 0..<6 where !(icon.exists && icon.isHittable) {
                    if direction == 0 { springboard.swipeLeft() } else { springboard.swipeRight() }
                    pause(0.7)
                }
            }
        }
        XCTAssertTrue(icon.isHittable)
    }

    /// What is on the screen, when a run stalls: the Home Screen's tree and the system sheets that sit above it.
    func test0Explore() throws {
        guard ProcessInfo.processInfo.environment["REVIEW_EXPLORE"] != nil else { throw XCTSkip("explore only") }
        XCUIDevice.shared.press(.home); pause(2)
        let named = springboard.descendants(matching: .any).matching(NSPredicate(format: "label == 'Monthlight'"))
        for page in 0..<6 {
            let all = named.allElementsBoundByIndex
            print("PAGE \(page): \(all.count) named Monthlight: " + all.map { "\($0.elementType.rawValue) \($0.frame) hittable \($0.isHittable)" }.joined(separator: " | "))
            if let hit = all.first(where: { $0.isHittable }), page > 0 {
                print("TREE-LIB-BEGIN\n\(springboard.debugDescription)\nTREE-LIB-END")
                hit.press(forDuration: 1.3); pause(1.5)
                print("TREE-MENU-BEGIN\n\(springboard.debugDescription)\nTREE-MENU-END")
                XCUIDevice.shared.press(.home); pause(1)
                return
            }
            springboard.swipeLeft(); pause(1)
        }
        print("TREE-0-BEGIN\n\(springboard.debugDescription)\nTREE-0-END")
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
        waitForNoBanner()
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
        waitForNoBanner()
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
        waitForNoBanner()
        app.buttons["Fitness dashboard"].firstMatch.tap(); pause(2)
        let connect = app.buttons["Connect Apple Health"].firstMatch
        if connect.waitForExistence(timeout: 5) { connect.tap(); healthSheetIfAsked() }
        pause(4)
        app.swipeUp(); pause(2)
        app.buttons["Done"].firstMatch.tap(); pause(1.5)

        // Settings: the To Do and steps sections. Not scrolled: the list of calendars below names accounts.
        waitForNoBanner()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5)); pause(4.5)
        app.buttons["Done"].firstMatch.tap(); pause(2)

        XCUIDevice.shared.press(.home); pause(2.5)
    }
}
