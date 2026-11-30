import Foundation
import AppIntents
import WidgetKit

struct TaskItem: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var due: Date?
    static let remindersAppURL = URL(string: "x-apple-reminderkit://")!
    static let widgetURL = URL(string: "monthlight://reminders")!
}
struct StepSummary: Codable, Equatable {
    var count: Int
    var updated: Date
    var timeZoneID: String
    func isCurrent(on date: Date) -> Bool {
        timeZoneID == TimeZone.current.identifier && Calendar.current.isDate(updated, inSameDayAs: date)
    }
}
struct DashboardData: Codable {
    static let tasksPerPage = 6
    var remindersAuthorized = false
    var tasks: [TaskItem] = []
    var steps: StepSummary? = nil
    var updated: Date = .distantPast
    static var file: URL? {
        SharedCalendar.file?.deletingLastPathComponent().appendingPathComponent("dashboard.json")
    }
    static func read() -> DashboardData {
        guard let file, let data = try? Data(contentsOf: file),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }
    func save() throws {
        guard let file = Self.file else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(self).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try file.excludeFromBackup()
    }
}

struct ShowTaskPageIntent: AppIntent {
    static var title: LocalizedStringResource = "Show reminders page"
    static var openAppWhenRun = false
    @Parameter(title: "Page") var page: Int
    init() {}
    init(page: Int) { self.page = page }
    func perform() async throws -> some IntentResult {
        let count = DashboardData.read().tasks.count
        let lastPage = max(0, (count - 1) / DashboardData.tasksPerPage)
        SharedCalendar.defaults.set(min(max(page, 0), lastPage), forKey: "taskPage")
        WidgetCenter.shared.reloadTimelines(ofKind: "MonthlightMonth")
        return .result()
    }
}

struct CompleteReminderIntent: AppIntent {
    static var title: LocalizedStringResource = "Complete reminder"
    static var openAppWhenRun = false
    @Parameter(title: "Reminder identifier") var identifier: String
    init() {}
    init(identifier: String) { self.identifier = identifier }
    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        do {
            try await DashboardRefresh.shared.completeReminder(id: identifier)
            SharedCalendar.defaults.removeObject(forKey: "reminderActionError")
        } catch {
            SharedCalendar.defaults.set(error.localizedDescription, forKey: "reminderActionError")
        }
        WidgetCenter.shared.reloadTimelines(ofKind: "MonthlightMonth")
        #endif
        return .result()
    }
}

// Force execution in the app process, where the user's EventKit grant lives.
#if !WIDGET_EXTENSION
extension CompleteReminderIntent: ForegroundContinuableIntent {}
#endif

struct RefreshWidgetIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh calendar, reminders and steps"
    static var openAppWhenRun = false
    init() {}
    @MainActor func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        _ = await BackgroundRefresh.shared.refresh()
        #endif
        return .result()
    }
}
#if !WIDGET_EXTENSION
extension RefreshWidgetIntent: ForegroundContinuableIntent {}
#endif

struct ChangeWidgetMonthIntent: AppIntent {
    static var title: LocalizedStringResource = "Change calendar month"
    static var openAppWhenRun = false
    @Parameter(title: "Month") var timestamp: Double
    init() {}
    init(timestamp: Double) { self.timestamp = timestamp }
    @MainActor func perform() async throws -> some IntentResult {
        guard timestamp.isFinite, abs(timestamp) < 100_000_000_000 else { return .result() }
        #if !WIDGET_EXTENSION
        let date = Date(timeIntervalSince1970: timestamp)
        let isCurrent = Calendar.current.isDate(date, equalTo: .now, toGranularity: .month)
        SharedCalendar.defaults.set(isCurrent ? 0 : timestamp, forKey: "widgetMonth")
        let model = CalendarModel()
        model.refresh(around: date)
        WidgetCenter.shared.reloadTimelines(ofKind: "MonthlightMonth")
        #endif
        return .result()
    }
}
#if !WIDGET_EXTENSION
extension ChangeWidgetMonthIntent: ForegroundContinuableIntent {}
#endif
