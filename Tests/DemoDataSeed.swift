import XCTest
import EventKit

/// Fills a simulator with a believable month of events and a To Do list, for screenshots.
/// Skipped unless asked for, and never on a device:
///
///   TEST_RUNNER_SEED_DEMO=1 xcodebuild test -project Monthlight.xcodeproj -scheme Monthlight \
///     -destination 'platform=iOS Simulator,name=iPhone 18 Pro Max' -only-testing:MonthlightTests/DemoDataSeed
final class DemoDataSeed: XCTestCase {
    func testSeedDemoMonth() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Demo data is written only on a simulator.")
        #else
        guard ProcessInfo.processInfo.environment["SEED_DEMO"] == "1" else { throw XCTSkip("Set TEST_RUNNER_SEED_DEMO=1 to seed.") }
        let store = EKEventStore()
        XCTAssertEqual(EKEventStore.authorizationStatus(for: .event), .fullAccess, "grant calendar access with simctl privacy first")
        XCTAssertEqual(EKEventStore.authorizationStatus(for: .reminder), .fullAccess, "grant reminders access with simctl privacy first")
        let source = try XCTUnwrap(store.sources.first { $0.sourceType == .local })

        // Start clean: earlier demo calendars and lists go first.
        for calendar in store.calendars(for: .event) + store.calendars(for: .reminder)
        where ["Work", "Family", "Personal", "To Do"].contains(calendar.title) && calendar.source.sourceType == .local {
            try store.removeCalendar(calendar, commit: true)
        }
        func calendar(_ title: String, _ entity: EKEntityType, _ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) throws -> EKCalendar {
            let value = EKCalendar(for: entity, eventStore: store)
            value.title = title; value.source = source
            value.cgColor = CGColor(red: red, green: green, blue: blue, alpha: 1)
            try store.saveCalendar(value, commit: true)
            return value
        }
        let work = try calendar("Work", .event, 0.0, 0.48, 0.8)
        let family = try calendar("Family", .event, 0.95, 0.55, 0.15)
        let personal = try calendar("Personal", .event, 0.55, 0.35, 0.85)
        let todo = try calendar("To Do", .reminder, 0.0, 0.6, 0.6)

        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        func at(_ dayOffset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            cal.date(bySettingHour: hour, minute: minute, second: 0, of: cal.date(byAdding: .day, value: dayOffset, to: today)!)!
        }
        func event(_ title: String, _ calendar: EKCalendar, _ day: Int, _ hour: Int, _ minute: Int = 0,
                   minutes: Int = 60, location: String? = nil, allDay: Bool = false) throws {
            let value = EKEvent(eventStore: store)
            value.title = title; value.calendar = calendar; value.location = location; value.isAllDay = allDay
            value.startDate = at(day, hour, minute)
            value.endDate = allDay ? value.startDate : value.startDate.addingTimeInterval(TimeInterval(minutes * 60))
            try store.save(value, span: .thisEvent, commit: false)
        }
        // Today.
        try event("Team standup", work, 0, 9, 15, minutes: 15, location: "https://teams.microsoft.com/l/meetup-join/demo")
        try event("Design review", work, 0, 10, 30, minutes: 90, location: "Studio 3")
        try event("Lunch with Alex", personal, 0, 12, 30, location: "Harbour café")
        try event("School pick-up", family, 0, 15, 45, minutes: 30)
        try event("Yoga", personal, 0, 18, 0, minutes: 75, location: "Kallio studio")
        // The weeks around it.
        let plan: [(String, EKCalendar, Int, Int, Int)] = [
            ("Team standup", work, -6, 9, 15), ("Quarterly planning", work, -5, 13, 0), ("Dentist", personal, -4, 8, 30),
            ("Team standup", work, -3, 9, 15), ("Piano lesson", family, -3, 17, 0), ("Book club", personal, -2, 19, 0),
            ("Grocery run", family, -1, 11, 0), ("Team standup", work, 1, 9, 15), ("1:1 with Sam", work, 1, 14, 0),
            ("Parents' evening", family, 2, 18, 0), ("Team standup", work, 3, 9, 15), ("Product demo", work, 3, 15, 0),
            ("Running club", personal, 4, 7, 0), ("Cinema", personal, 5, 20, 0), ("Team standup", work, 6, 9, 15),
            ("Sprint retro", work, 7, 14, 0), ("Piano lesson", family, 8, 17, 0), ("Haircut", personal, 9, 10, 0),
            ("Team standup", work, 10, 9, 15), ("Client workshop", work, 11, 10, 0), ("Christmas market", family, 13, 12, 0),
            ("Team standup", work, 14, 9, 15), ("Yoga", personal, 15, 18, 0), ("Office party", work, 17, 18, 0),
            ("Team standup", work, -10, 9, 15), ("Board games night", personal, -9, 19, 0), ("Swimming", family, -8, 10, 0),
            ("Team standup", work, -13, 9, 15), ("Car service", personal, -12, 8, 0), ("Birthday dinner", family, -11, 19, 30),
        ]
        for (title, calendar, day, hour, minute) in plan { try event(title, calendar, day, hour, minute) }
        try event("Trip to Lisbon", family, 19, 0, allDay: true)
        try event("Trip to Lisbon", family, 20, 0, allDay: true)
        try store.commit()

        let tasks: [(String, Int?)] = [("Renew passport", 3), ("Book the dentist", 5), ("Send slides to the team", 1),
                                       ("Buy a birthday gift for Mia", 8), ("Water the plants", nil)]
        for (title, dueIn) in tasks {
            let reminder = EKReminder(eventStore: store)
            reminder.title = title; reminder.calendar = todo
            if let dueIn {
                reminder.dueDateComponents = cal.dateComponents([.year, .month, .day], from: cal.date(byAdding: .day, value: dueIn, to: today)!)
            }
            try store.save(reminder, commit: false)
        }
        try store.commit()
        #endif
    }
}
