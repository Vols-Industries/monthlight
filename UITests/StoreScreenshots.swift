import XCTest

/// The App Store screenshots. Seed the simulator first (Tests/DemoDataSeed.swift), then:
///
///   TEST_RUNNER_SCREENSHOT_DIR=/tmp/shots xcodebuild test -project Monthlight.xcodeproj -scheme Monthlight \
///     -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' -only-testing:MonthlightUITests/StoreScreenshots
///
/// Skipped unless TEST_RUNNER_SCREENSHOT_DIR is set.
final class StoreScreenshots: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        guard let path = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_SCREENSHOT_DIR to take the store screenshots.")
        }
        folder = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
    }

    private func shoot(_ name: String) throws {
        sleep(1) // let sheets and the list settle
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }

    func testScreens() throws {
        XCUIDevice.shared.appearance = .light
        let app = XCUIApplication(); app.launch()
        XCTAssertTrue(app.buttons["Next month"].waitForExistence(timeout: 15))
        try shoot("monthlight-1")

        // Next month, then the 3rd: a working day with meetings.
        app.buttons["Next month"].tap()
        let third = app.staticTexts["3"].firstMatch
        XCTAssertTrue(third.waitForExistence(timeout: 5))
        third.tap()
        try shoot("monthlight-2")

        app.buttons["Today"].tap()
        XCUIDevice.shared.appearance = .dark
        try shoot("monthlight-3")
        XCUIDevice.shared.appearance = .light

        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        try shoot("monthlight-4")
    }
}
