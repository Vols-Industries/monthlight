import XCTest

/// The first run, as App Review meets it: nothing allowed yet. It needs a fresh install, so it is skipped
/// unless TEST_RUNNER_FIRST_RUN is set:
///
///   xcrun simctl uninstall booted industries.vols.monthlight
///   TEST_RUNNER_FIRST_RUN=1 xcodebuild test -project Monthlight.xcodeproj -scheme Monthlight \
///     -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:MonthlightUITests/FirstRunTests
final class FirstRunTests: XCTestCase {
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUpWithError() throws {
        guard ProcessInfo.processInfo.environment["FIRST_RUN"] != nil else {
            throw XCTSkip("Set TEST_RUNNER_FIRST_RUN=1 on a fresh install.")
        }
        continueAfterFailure = false
    }

    private func allow() {
        let alert = springboard.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 40))
        for label in ["Allow Full Access", "Allow", "OK"] where alert.buttons[label].firstMatch.exists {
            alert.buttons[label].firstMatch.tap(); return
        }
        XCTFail("No allow button in \(alert.debugDescription)")
    }

    private func waitUntilGone(_ element: XCUIElement) {
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        waitForExpectations(timeout: 20)
    }

    /// Allowing the calendars, then the Reminders, must each show at once, without a relaunch. EventKit keeps
    /// answering `.notDetermined` to the process that asked (see `DashboardRefresh.remindersAllowed` and
    /// `CalendarModel.allowed`), which once left the To do section on "Connect Apple Reminders" and, on a real
    /// iPhone, the month on "Connect your calendars".
    func testAllowingCalendarsAndRemindersShowsAtOnce() {
        let app = XCUIApplication(); app.launch()
        // An alert left on screen by an earlier run would be dismissed by XCUITest with "Don't Allow".
        if springboard.alerts.firstMatch.waitForExistence(timeout: 3) { allow() }

        let calendars = app.buttons["Connect calendars"]
        if calendars.waitForExistence(timeout: 30) { calendars.tap(); allow() }
        waitUntilGone(calendars)

        let reminders = app.buttons["Connect Apple Reminders"]
        XCTAssertTrue(reminders.waitForExistence(timeout: 10))
        reminders.tap(); allow()
        waitUntilGone(reminders)
    }
}
