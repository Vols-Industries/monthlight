import XCTest
import EventKit
import EventKitUI
import SwiftUI
@testable import Monthlight

@MainActor final class EventKitIntegrationTests: XCTestCase {
    private func fixtureCalendar(_ entity: EKEntityType, store: EKEventStore) throws -> EKCalendar {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Fixture writes are restricted to the simulator.")
        #else
        XCTAssertEqual(EKEventStore.authorizationStatus(for: entity), .fullAccess)
        guard let source = store.sources.first(where: { $0.sourceType == .local }) else {
            throw XCTSkip("Simulator has no local EventKit source.")
        }
        let calendar = EKCalendar(for: entity, eventStore: store)
        calendar.title = entity == .reminder ? "To Do" : "Monthlight test \(UUID().uuidString)"
        calendar.source = source
        try store.saveCalendar(calendar, commit: true)
        return calendar
        #endif
    }
    func testDetailsDoneDismissesSheet() async throws {
        let model = CalendarModel()
        let calendar = try fixtureCalendar(.event, store: model.store)
        defer { try? model.store.removeCalendar(calendar, commit: true) }
        let event = EKEvent(eventStore: model.store)
        event.calendar = calendar; event.title = "Details dismissal fixture"
        event.startDate = Date.now.addingTimeInterval(3600)
        event.endDate = event.startDate.addingTimeInterval(1800)
        try model.store.save(event, span: .thisEvent, commit: true)
        let closed = expectation(description: "Done dismisses the meeting sheet")
        let host = UIHostingController(rootView: DetailsDismissalHarness(event: event, model: model, closed: { closed.fulfill() }))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousKey = scene.windows.first { $0.isKeyWindow }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true; window.rootViewController = nil; previousKey?.makeKeyAndVisible() }
        var details: EKEventViewController?
        for _ in 0..<40 {
            details = findDetails(in: host)
            if details?.view.window != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let controller = try XCTUnwrap(details)
        try await Task.sleep(for: .milliseconds(400)) // Complete the sheet's presentation animation.
        let navigationItem = try XCTUnwrap(controller.navigationController?.navigationBar.topItem)
        let items = (navigationItem.leftBarButtonItems ?? []) + (navigationItem.rightBarButtonItems ?? [])
        let done = try XCTUnwrap(items.first { item in
            item.accessibilityIdentifier == "meetingDetails.done" || item.action.map(NSStringFromSelector)?.lowercased().contains("done") == true
        }, "The visible Done button must be present")
        let action = try XCTUnwrap(done.action)
        XCTAssertTrue(UIApplication.shared.sendAction(action, to: done.target, from: done, for: nil))
        await fulfillment(of: [closed], timeout: 2)
    }
    private func findDetails(in controller: UIViewController) -> EKEventViewController? {
        if let details = controller as? EKEventViewController { return details }
        if let presented = controller.presentedViewController, let details = findDetails(in: presented) { return details }
        for child in controller.children {
            if let details = findDetails(in: child) { return details }
        }
        return nil
    }
    func testCalendarCreateEditDelete() throws {
        let store = EKEventStore()
        let calendar = try fixtureCalendar(.event, store: store)
        defer { try? store.removeCalendar(calendar, commit: true) }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar; event.title = "Original test meeting"
        event.startDate = Date().addingTimeInterval(3600)
        event.endDate = event.startDate.addingTimeInterval(1800)
        try store.save(event, span: .thisEvent, commit: true)
        let identifier = try XCTUnwrap(event.eventIdentifier)
        let saved = try XCTUnwrap(store.event(withIdentifier: identifier))
        saved.title = "Edited test meeting"; saved.notes = "Fixture notes"
        try store.save(saved, span: .thisEvent, commit: true)
        XCTAssertEqual(store.event(withIdentifier: saved.eventIdentifier)?.title, "Edited test meeting")
        XCTAssertEqual(store.event(withIdentifier: saved.eventIdentifier)?.notes, "Fixture notes")
        try store.remove(saved, span: .thisEvent, commit: true)
        let remaining = store.events(matching: store.predicateForEvents(withStart: event.startDate.addingTimeInterval(-60), end: event.endDate.addingTimeInterval(60), calendars: [calendar]))
        XCTAssertTrue(remaining.isEmpty)
    }
    func testScheduledDeletionRefreshKeepsOtherEventIdentity() async throws {
        let model = CalendarModel()
        let calendar = try fixtureCalendar(.event, store: model.store)
        defer { try? model.store.removeCalendar(calendar, commit: true) }
        let start = Date.now.addingTimeInterval(3600)
        var fixtures: [EKEvent] = []
        for index in 0..<2 {
            let event = EKEvent(eventStore: model.store)
            event.calendar = calendar; event.title = "Deletion refresh fixture \(index)"
            event.startDate = start.addingTimeInterval(Double(index) * 3600)
            event.endDate = event.startDate.addingTimeInterval(1800)
            try model.store.save(event, span: .thisEvent, commit: true)
            fixtures.append(event)
        }
        model.refreshVisibleMonth(around: start)
        let retainedID = try XCTUnwrap(model.items.first { $0.eventIdentifier == fixtures[1].eventIdentifier }?.id)
        let deletedID = try XCTUnwrap(fixtures[0].eventIdentifier)
        try model.store.remove(fixtures[0], span: .thisEvent, commit: true)
        model.scheduleRefresh(around: start)
        model.scheduleRefresh(around: start)
        try await Task.sleep(for: .milliseconds(750))
        XCTAssertFalse(model.items.contains { $0.eventIdentifier == deletedID })
        XCTAssertEqual(model.items.first { $0.eventIdentifier == fixtures[1].eventIdentifier }?.id, retainedID)
        if Calendar.current.isDate(start, equalTo: SharedCalendar.widgetMonth(), toGranularity: .month) {
            XCTAssertFalse(SharedCalendar.read().items.contains { $0.eventIdentifier == deletedID })
        }
    }
    func testCommittedEditsUpdateVisibleEventsWithoutRefresh() throws {
        let model = CalendarModel()
        let calendar = try fixtureCalendar(.event, store: model.store)
        defer { try? model.store.removeCalendar(calendar, commit: true) }
        let event = EKEvent(eventStore: model.store)
        event.calendar = calendar; event.title = "Immediate update fixture"
        event.startDate = Date.now.addingTimeInterval(3600)
        event.endDate = event.startDate.addingTimeInterval(1800)
        try model.store.save(event, span: .thisEvent, commit: true)
        model.applyCommittedEdit(event, originalID: nil, originalStart: nil, deleted: false)
        let id = try XCTUnwrap(event.eventIdentifier)
        let oldStart = event.startDate
        XCTAssertEqual(model.items.count, 1)
        XCTAssertEqual(model.items.first?.eventIdentifier, id)
        event.startDate = event.startDate.addingTimeInterval(600)
        event.endDate = event.endDate.addingTimeInterval(600)
        try model.store.save(event, span: .thisEvent, commit: true)
        model.applyCommittedEdit(event, originalID: id, originalStart: oldStart, deleted: false)
        XCTAssertEqual(model.items.count, 1)
        XCTAssertEqual(model.items.first?.start, event.startDate)
        let deletedStart = event.startDate
        try model.store.remove(event, span: .thisEvent, commit: true)
        model.applyCommittedEdit(event, originalID: id, originalStart: deletedStart, deleted: true)
        XCTAssertTrue(model.items.isEmpty)
        XCTAssertTrue(model.events.isEmpty)
    }
    func testRecurringOccurrenceEditLeavesOtherOccurrenceUnchanged() throws {
        let store = EKEventStore()
        let calendar = try fixtureCalendar(.event, store: store)
        defer { try? store.removeCalendar(calendar, commit: true) }
        let event = EKEvent(eventStore: store)
        event.calendar = calendar; event.title = "Recurring fixture"
        let start = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        event.startDate = start; event.endDate = start.addingTimeInterval(1800)
        event.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .daily, interval: 1, end: EKRecurrenceEnd(occurrenceCount: 3)))
        try store.save(event, span: .thisEvent, commit: true)
        let predicate = store.predicateForEvents(withStart: start.addingTimeInterval(-60), end: start.addingTimeInterval(4 * 86400), calendars: [calendar])
        let occurrences = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
        XCTAssertEqual(occurrences.count, 3)
        guard occurrences.count == 3 else { return }
        let selected = occurrences[1]; selected.title = "Only second occurrence"
        try store.save(selected, span: .thisEvent, commit: true)
        let updated = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
        XCTAssertEqual(updated.map { $0.title! }, ["Recurring fixture", "Only second occurrence", "Recurring fixture"])
    }
    func testReminderCompletionAndUndoPersist() async throws {
        let store = DashboardRefresh.shared.reminders
        let calendar = try fixtureCalendar(.reminder, store: store)
        defer { try? store.removeCalendar(calendar, commit: true) }
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = calendar; reminder.title = "Completion fixture"
        try store.save(reminder, commit: true)
        let id = reminder.calendarItemIdentifier
        try await DashboardRefresh.shared.refreshReminders()
        XCTAssertTrue(DashboardData.read().tasks.contains { $0.id == id })
        try await DashboardRefresh.shared.completeReminder(id: id)
        XCTAssertEqual((store.calendarItem(withIdentifier: id) as? EKReminder)?.isCompleted, true)
        XCTAssertFalse(DashboardData.read().tasks.contains { $0.id == id })
        try await DashboardRefresh.shared.completeReminder(id: id, completed: false)
        XCTAssertEqual((store.calendarItem(withIdentifier: id) as? EKReminder)?.isCompleted, false)
        XCTAssertTrue(DashboardData.read().tasks.contains { $0.id == id })
    }
}

private struct DetailsDismissalHarness: View {
    let event: EKEvent
    let model: CalendarModel
    let closed: () -> Void
    @State private var presented = false
    var body: some View {
        Text("Calendar")
            .onAppear { presented = true }
            .sheet(isPresented: $presented, onDismiss: closed) {
                EditableMeetingDetails(event: event, model: model)
                    .presentationDetents([.medium, .large])
            }
    }
}
