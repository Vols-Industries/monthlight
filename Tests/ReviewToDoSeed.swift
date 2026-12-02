import XCTest
import EventKit

/// A small "To Do" list for the App Review screen recording on a real iPhone whose Reminders have none.
/// It runs inside the app, so Reminders must already be allowed there. Skipped unless asked for:
///
///   TEST_RUNNER_REVIEW_TODO=add     adds the list and five reminders, only when no "To Do" list exists
///   TEST_RUNNER_REVIEW_TODO=remove  removes it again, only when it holds nothing but those reminders
final class ReviewToDoSeed: XCTestCase {
    private static let titles = ["Send slides to the team", "Renew passport", "Book the dentist",
                                 "Buy a birthday gift for Mia", "Water the plants"]
    private let store = EKEventStore()

    private func lists() -> [EKCalendar] {
        store.calendars(for: .reminder).filter { $0.title.lowercased().filter { !$0.isWhitespace && $0 != "-" } == "todo" }
    }
    private func reminders(in list: EKCalendar) async -> [EKReminder] {
        await withCheckedContinuation { done in
            store.fetchReminders(matching: store.predicateForReminders(in: [list])) { done.resume(returning: $0 ?? []) }
        }
    }

    func testToDoList() async throws {
        let wish = ProcessInfo.processInfo.environment["REVIEW_TODO"] ?? ""
        guard ["add", "remove"].contains(wish) else { throw XCTSkip("Set TEST_RUNNER_REVIEW_TODO=add or remove.") }
        XCTAssertEqual(EKEventStore.authorizationStatus(for: .reminder), .fullAccess, "allow Reminders in the app first")
        if wish == "add" {
            XCTAssertTrue(lists().isEmpty, "a To Do list exists already; nothing added")
            guard lists().isEmpty else { return }
            let source = try XCTUnwrap(store.defaultCalendarForNewReminders()?.source ?? store.sources.first { $0.sourceType == .local })
            let list = EKCalendar(for: .reminder, eventStore: store)
            list.title = "To Do"; list.source = source
            list.cgColor = CGColor(red: 0, green: 0.6, blue: 0.6, alpha: 1)
            try store.saveCalendar(list, commit: true)
            let calendar = Calendar.current
            for (index, title) in Self.titles.enumerated() {
                let reminder = EKReminder(eventStore: store)
                reminder.title = title; reminder.calendar = list
                if index < 4 {
                    let due = calendar.date(byAdding: .day, value: [1, 3, 5, 8][index], to: .now)!
                    reminder.dueDateComponents = calendar.dateComponents([.year, .month, .day], from: due)
                }
                try store.save(reminder, commit: false)
            }
            try store.commit()
        } else {
            for list in lists() {
                let strangers = await reminders(in: list).filter { !Self.titles.contains($0.title ?? "") }
                XCTAssertTrue(strangers.isEmpty, "\"\(list.title)\" holds other reminders; left alone")
                if strangers.isEmpty { try store.removeCalendar(list, commit: true) }
            }
        }
    }
}
