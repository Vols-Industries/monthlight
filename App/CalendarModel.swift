import SwiftUI
import EventKit
import WidgetKit

@MainActor final class CalendarModel: ObservableObject {
    let store = EKEventStore()
    @Published var events: [EKEvent] = []
    @Published var calendars: [EKCalendar] = []
    @Published var items: [CalendarItem] = []
    @Published var authorized = false
    @Published var error: String?
    private var pendingRefresh: Task<Void, Never>?
    // Coalesce EventKit notifications and editor completion into one refresh.
    // Let sheet dismissal finish before synchronous EventKit queries start.
    func scheduleRefresh(around date: Date) {
        pendingRefresh?.cancel()
        pendingRefresh = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            self.refreshVisibleMonth(around: date)
        }
    }
    func refreshVisibleMonth(around date: Date) {
        let widgetMonth = SharedCalendar.widgetMonth()
        if !Calendar.current.isDate(date, equalTo: widgetMonth, toGranularity: .month) {
            refresh(around: widgetMonth)
        }
        refresh(around: date)
    }
    var hidden: Set<String> {
        get { Set(SharedCalendar.defaults.stringArray(forKey: "hiddenCalendars") ?? []) }
        set { SharedCalendar.defaults.set(Array(newValue), forKey: "hiddenCalendars") }
    }
    private var grantedThisRun = false
    /// Whether the calendars may be read. After the person allows them, EventKit can keep answering
    /// `.notDetermined` to the process that asked until the next launch (seen on an iPhone with iOS 27.2),
    /// which left the month on "Connect your calendars". So the answer to the request counts for this run.
    var allowed: Bool { grantedThisRun || EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    func connect() async {
        do { grantedThisRun = try await store.requestFullAccessToEvents(); refresh() }
        catch { self.error = error.localizedDescription }
    }
    func refresh(around date: Date = .now) {
        authorized = allowed
        guard authorized else {
            events = []; items = []; calendars = []
            publish(.empty)
            return
        }
        calendars = store.calendars(for: .event)
        let visible = calendars.filter { !hidden.contains($0.calendarIdentifier) }
        let cal = Calendar.current
        let start = cal.date(byAdding: .month, value: -2, to: date)!
        let end = cal.date(byAdding: .month, value: 3, to: date)!
        events = visible.isEmpty ? [] : store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: visible))
            .sorted(by: Self.eventOrder)
        items = makeItems(events)
        // Publish the range for the month currently selected in the widget.
        if cal.isDate(date, equalTo: SharedCalendar.widgetMonth(), toGranularity: .month) {
            publish(CalendarSnapshot(updated: .now, authorized: true, items: items))
        }
    }
    private func makeItems(_ events: [EKEvent]) -> [CalendarItem] {
        events.enumerated().map { index, event in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(cgColor: event.calendar.cgColor).getRed(&r, green: &g, blue: &b, alpha: &a)
            return CalendarItem(id: "\(event.eventIdentifier ?? "event-\(index)")-\(event.startDate.timeIntervalSince1970)", title: event.title ?? "Untitled", start: event.startDate, end: event.endDate, allDay: event.isAllDay, calendarID: event.calendar.calendarIdentifier, red: Double(r), green: Double(g), blue: Double(b), eventIdentifier: event.eventIdentifier)
        }
    }
    // EventKitUI has already committed the write before this is called.
    // Update the visible projection without waiting for another database scan.
    func applyCommittedEdit(_ event: EKEvent, originalID: String?, originalStart: Date?, deleted: Bool) {
        events.removeAll {
            $0 === event || ($0.eventIdentifier == originalID && $0.startDate == originalStart)
        }
        if !deleted, !hidden.contains(event.calendar.calendarIdentifier) { events.append(event) }
        events.sort(by: Self.eventOrder)
        items = makeItems(events)
    }
    static func eventOrder(_ lhs: EKEvent, _ rhs: EKEvent) -> Bool {
        let left = isPriorityCalendar(lhs.calendar.title)
        let right = isPriorityCalendar(rhs.calendar.title)
        if left != right { return left }
        if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
        if lhs.title != rhs.title { return (lhs.title ?? "") < (rhs.title ?? "") }
        return (lhs.eventIdentifier ?? "") < (rhs.eventIdentifier ?? "")
    }
    private static func isPriorityCalendar(_ title: String) -> Bool {
        title.localizedCaseInsensitiveContains("priority") || title.localizedCaseInsensitiveContains("family")
    }
    private func publish(_ snapshot: CalendarSnapshot) {
        let previous = SharedCalendar.read()
        // Preserve a recent identical snapshot rather than waking unrelated widgets.
        if previous.authorized == snapshot.authorized, previous.items == snapshot.items,
           Date.now.timeIntervalSince(previous.updated) < 15 * 60 { return }
        do { try SharedCalendar.write(snapshot); WidgetCenter.shared.reloadTimelines(ofKind: "MonthlightMonth") }
        catch { self.error = "Widget data could not be saved. Check App Group signing. " + error.localizedDescription }
    }
}
