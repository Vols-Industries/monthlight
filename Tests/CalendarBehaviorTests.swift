import XCTest
import EventKit
import AppIntents
@testable import Monthlight

final class CalendarBehaviorTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
    private func item(start: Date, end: Date) -> CalendarItem {
        CalendarItem(id: "sample", title: "Meeting", start: start, end: end, allDay: false,
                     calendarID: "test", red: 0, green: 0, blue: 1,
                     eventIdentifier: "series/id?with=reserved&characters")
    }
    func testLegacyEventLinkSelectsDayWithoutRequestingCreation() throws {
        let expected = date(2026, 11, 5, 14)
        var components = URLComponents()
        components.scheme = "monthlight"; components.host = "event"
        components.queryItems = [URLQueryItem(name: "id", value: "series/id?with=reserved&characters"),
                                URLQueryItem(name: "time", value: String(expected.timeIntervalSince1970))]
        let route = try XCTUnwrap(CalendarRoute(url: try XCTUnwrap(components.url)))
        XCTAssertEqual(route.date, expected)
        XCTAssertFalse(route.isCreation)
    }
    func testDayNavigationPreservesTappedDayOfMultiDayMeeting() throws {
        let meeting = item(start: date(2026, 11, 5, 23), end: date(2026, 11, 8))
        let tappedDay = date(2026, 11, 7)
        XCTAssertTrue(meeting.occurs(on: tappedDay, calendar: calendar))
        let route = try XCTUnwrap(CalendarRoute(url: SharedCalendar.link(for: tappedDay)))
        XCTAssertEqual(route.date, tappedDay)
        XCTAssertFalse(route.isCreation)
    }
    func testDayLinkAndInvalidLinks() {
        let expected = date(2026, 12, 31)
        XCTAssertEqual(CalendarRoute(url: SharedCalendar.link(for: expected))?.date, expected)
        XCTAssertTrue(CalendarRoute(url: URL(string: "monthlight://new?time=1")!)?.isCreation == true)
        XCTAssertNil(CalendarRoute(url: URL(string: "monthlight://day?time=nan")!))
        XCTAssertNil(CalendarRoute(url: URL(string: "monthlight://event?time=1")!))
        XCTAssertNil(CalendarRoute(url: URL(string: "https://day?time=1")!))
        XCTAssertNil(CalendarRoute(url: URL(string: "monthlight://day?time=1e20")!))
    }
    func testMidnightEndDoesNotAppearOnNextDay() {
        let event = item(start: date(2026, 11, 5, 23), end: date(2026, 11, 6))
        XCTAssertTrue(event.occurs(on: date(2026, 11, 5), calendar: calendar))
        XCTAssertFalse(event.occurs(on: date(2026, 11, 6), calendar: calendar))
    }
    func testMultiDayAndZeroDurationEvents() {
        let event = item(start: date(2026, 11, 5), end: date(2026, 11, 8))
        XCTAssertTrue(event.occurs(on: date(2026, 11, 7), calendar: calendar))
        XCTAssertFalse(event.occurs(on: date(2026, 11, 8), calendar: calendar))
        let instant = item(start: date(2026, 11, 5), end: date(2026, 11, 5))
        XCTAssertTrue(instant.occurs(on: date(2026, 11, 5), calendar: calendar))
    }
    func testMonthIncludesLeapDayAndFullWeeks() {
        for firstWeekday in 1...7 {
            var cal = calendar; cal.firstWeekday = firstWeekday
            let days = SharedCalendar.days(in: date(2028, 2, 15), calendar: cal)
            XCTAssertEqual(days.count % 7, 0)
            XCTAssertTrue(days.contains(date(2028, 2, 29)))
            XCTAssertEqual(cal.component(.weekday, from: days.first!), firstWeekday)
        }
    }
    @MainActor func testPriorityCalendarsThenTime() {
        let store = EKEventStore()
        func event(_ name: String, hour: Int) -> EKEvent {
            let event = EKEvent(eventStore: store)
            let source = EKCalendar(for: .event, eventStore: store); source.title = name
            event.calendar = source; event.title = name
            event.startDate = date(2026, 11, 5, hour); event.endDate = date(2026, 11, 5, hour + 1)
            return event
        }
        let values = [event("Work", hour: 8), event("Family", hour: 17), event("PRIORITY", hour: 12)]
        XCTAssertEqual(values.sorted(by: CalendarModel.eventOrder).map { $0.title! }, ["PRIORITY", "Family", "Work"])
    }
    func testStepCacheDoesNotCarryYesterdayForward() {
        let snapshot = StepSummary(count: 100, updated: date(2026, 11, 5, 12), timeZoneID: TimeZone.current.identifier)
        XCTAssertFalse(snapshot.isCurrent(on: date(2026, 11, 7)))
    }
    func testReminderIntentUsesAppProcessWithoutOpeningApp() {
        let _: any ForegroundContinuableIntent = CompleteReminderIntent()
        XCTAssertFalse(CompleteReminderIntent.openAppWhenRun)
    }
}
