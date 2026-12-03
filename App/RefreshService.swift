import Foundation
import EventKit
import HealthKit
import WidgetKit
import BackgroundTasks
import UIKit

@MainActor final class DashboardRefresh {
    static let shared = DashboardRefresh()
    let reminders = EKEventStore()
    let health = HKHealthStore()
    private var reminderRevision = 0
    private var stepRevision = 0
    private var remindersGrantedThisRun = false

    /// Whether the Reminders may be read. After the person allows them, EventKit keeps answering
    /// `.notDetermined` to the process that asked until the next launch (iOS 27), which left the To do
    /// section on "Connect Apple Reminders". So the answer to the request counts for this run.
    var remindersAllowed: Bool {
        remindersGrantedThisRun || EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }
    func requestReminders() async throws {
        remindersGrantedThisRun = try await reminders.requestFullAccessToReminders()
    }

    func refreshReminders() async throws {
        reminderRevision += 1
        let revision = reminderRevision
        guard remindersAllowed else {
            var snapshot = DashboardData.read()
            snapshot.remindersAuthorized = false; snapshot.tasks = []
            try save(snapshot); return
        }
        let lists = reminders.calendars(for: .reminder).filter { Self.isToDoList($0.title) }
        let listStatusChanged = SharedCalendar.defaults.bool(forKey: "todoListMissing") != lists.isEmpty
        SharedCalendar.defaults.set(lists.isEmpty, forKey: "todoListMissing")
        if listStatusChanged { WidgetCenter.shared.reloadTimelines(ofKind: "MonthlightMonth") }
        guard !lists.isEmpty else {
            var snapshot = DashboardData.read()
            snapshot.remindersAuthorized = true; snapshot.tasks = []
            try save(snapshot); return
        }
        let predicate = reminders.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: lists)
        let result: [EKReminder] = try await withCheckedThrowingContinuation { continuation in
            reminders.fetchReminders(matching: predicate) { values in
                if let values { continuation.resume(returning: values) }
                else { continuation.resume(throwing: RefreshError.unavailable) }
            }
        }
        try Task.checkCancellation()
        guard revision == reminderRevision else { return }
        var snapshot = DashboardData.read()
        snapshot.remindersAuthorized = remindersAllowed
        snapshot.tasks = snapshot.remindersAuthorized ? result.map { reminder in
            TaskItem(id: reminder.calendarItemIdentifier, title: reminder.title ?? "Untitled", due: reminder.dueDateComponents.flatMap {
                ($0.calendar ?? Calendar.current).date(from: $0)
            })
        }.sorted {
            if $0.due != $1.due { return ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        } : []
        try save(snapshot)
    }

    static func isToDoList(_ name: String) -> Bool {
        name.lowercased().filter { !$0.isWhitespace && $0 != "-" } == "todo"
    }

    func completeReminder(id: String, completed: Bool = true) async throws {
        guard remindersAllowed else { throw RefreshError.permission }
        guard let reminder = reminders.calendarItem(withIdentifier: id) as? EKReminder else { throw RefreshError.missing }
        guard Self.isToDoList(reminder.calendar.title) else { throw RefreshError.missing }
        guard reminder.calendar.allowsContentModifications else { throw RefreshError.readOnly }
        if reminder.isCompleted != completed {
            reminder.isCompleted = completed
            try reminders.save(reminder, commit: true)
        }
        reminderRevision += 1 // Invalidate any read started before this write.
        var snapshot = DashboardData.read()
        if completed { snapshot.tasks.removeAll { $0.id == id } }
        try save(snapshot)
        SharedCalendar.defaults.removeObject(forKey: "reminderActionError")
        // Fetch again to include the next occurrence of a repeating reminder.
        // A delayed fetch must not undo the result of a successful write.
        do { try await refreshReminders() } catch { /* The committed write remains valid. */ }
        reminderRevision += 1
        var latest = DashboardData.read()
        latest.tasks.removeAll { $0.id == id }
        if !completed {
            latest.tasks.append(TaskItem(id: id, title: reminder.title ?? "Untitled", due: reminder.dueDateComponents.flatMap {
                ($0.calendar ?? Calendar.current).date(from: $0)
            }))
            latest.tasks.sort {
                if $0.due != $1.due { return ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
                return $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
        }
        try save(latest)
    }

    func refreshSteps() async throws {
        guard HKHealthStore.isHealthDataAvailable(), SharedCalendar.defaults.bool(forKey: "stepsRequested") else { return }
        stepRevision += 1
        let revision = stepRevision
        let now = Date.now
        let type = HKObjectType.quantityType(forIdentifier: .stepCount)!
        let predicate = HKQuery.predicateForSamples(withStart: Calendar.current.startOfDay(for: now), end: now, options: .strictStartDate)
        let count: Double? = try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, result, error in
                if let error {
                    if error.isNoHealthData { continuation.resume(returning: nil) } else { continuation.resume(throwing: error) }
                } else { continuation.resume(returning: result?.sumQuantity()?.doubleValue(for: .count())) }
            }
            health.execute(query)
        }
        try Task.checkCancellation()
        guard revision == stepRevision else { return }
        var snapshot = DashboardData.read()
        if let count, count.isFinite, count >= 0, count < Double(Int.max) {
            snapshot.steps = StepSummary(count: Int(count.rounded()), updated: now, timeZoneID: TimeZone.current.identifier)
        } else { snapshot.steps = nil }
        try save(snapshot)
    }
    private func save(_ snapshot: DashboardData) throws {
        let previous = DashboardData.read()
        guard previous.remindersAuthorized != snapshot.remindersAuthorized || previous.tasks != snapshot.tasks || previous.steps != snapshot.steps else { return }
        var value = snapshot; value.updated = .now
        try value.save()
        WidgetCenter.shared.reloadTimelines(ofKind: "MonthlightMonth")
    }
}

enum RefreshError: LocalizedError {
    case permission, missing, readOnly, unavailable
    var errorDescription: String? {
        switch self {
        case .permission: return "Open Monthlight and allow Reminders access."
        case .missing: return "This reminder no longer exists. Open Monthlight to refresh."
        case .readOnly: return "This reminder list is read-only."
        case .unavailable: return "Reminders are temporarily unavailable. Please retry."
        }
    }
}

@MainActor final class BackgroundRefresh {
    static let shared = BackgroundRefresh()
    static let identifier = "industries.vols.monthlight.refresh"
    private let calendarModel = CalendarModel()
    private var observer: HKObserverQuery?
    private var changes: NSObjectProtocol?
    private var storeChangeTask: Task<Void, Never>?
    private var refreshTask: Task<Bool, Never>?

    func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { task in
            Task { @MainActor in
                self.schedule()
                let work = Task { @MainActor in await self.refresh() }
                task.expirationHandler = { work.cancel() }
                task.setTaskCompleted(success: await work.value)
            }
        }
        changes = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in
            Task { @MainActor in
                // The visible calendar handles its own changes. Avoid querying it twice.
                guard UIApplication.shared.applicationState != .active else { return }
                self.storeChangeTask?.cancel()
                self.storeChangeTask = Task { @MainActor in
                    do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                    self.calendarModel.refresh(around: SharedCalendar.widgetMonth())
                    try? await DashboardRefresh.shared.refreshReminders()
                }
            }
        }
        startHealthObserver()
        FitnessStore.shared.startObservers()
        schedule()
    }
    func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: Self.identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: ProcessInfo.processInfo.isLowPowerModeEnabled ? 60 * 60 : 30 * 60)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.identifier)
        do { try BGTaskScheduler.shared.submit(request) }
        catch { SharedCalendar.defaults.set("Background refresh is unavailable; open the app to refresh.", forKey: "refreshStatus") }
    }
    func refresh() async -> Bool {
        if let refreshTask { return await refreshTask.value }
        let work = Task { @MainActor () -> Bool in
            guard !Task.isCancelled else { return false }
            self.calendarModel.error = nil
            self.calendarModel.refresh(around: SharedCalendar.widgetMonth())
            var success = self.calendarModel.error == nil
            do { try await DashboardRefresh.shared.refreshReminders() } catch { success = false }
            guard !Task.isCancelled else { return false }
            do { try await DashboardRefresh.shared.refreshSteps() } catch { success = false }
            do { try await FitnessStore.shared.refresh() } catch { success = false }
            SharedCalendar.defaults.set(success ? "Updated" : "Some data could not refresh; unlock and open the app.", forKey: "refreshStatus")
            WidgetCenter.shared.reloadTimelines(ofKind: "MonthlightMonth")
            return success
        }
        refreshTask = work
        let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        refreshTask = nil
        return result
    }
    func startHealthObserver() {
        guard observer == nil, HKHealthStore.isHealthDataAvailable(), SharedCalendar.defaults.bool(forKey: "stepsRequested") else { return }
        let type = HKObjectType.quantityType(forIdentifier: .stepCount)!
        let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
            guard error == nil else { completion(); return }
            Task { @MainActor in
                do { try await DashboardRefresh.shared.refreshSteps() } catch { /* Locked data may be unavailable; preserve the timestamped cache. */ }
                completion()
            }
        }
        observer = query
        DashboardRefresh.shared.health.execute(query)
        DashboardRefresh.shared.health.enableBackgroundDelivery(for: type, frequency: .hourly) { success, _ in
            if !success { SharedCalendar.defaults.set("Background step updates are unavailable.", forKey: "refreshStatus") }
        }
    }
}

final class MonthlightDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Remove cached forecasts and coordinates from the retired weather feature.
        SharedCalendar.defaults.removeObject(forKey: "locationWeather")
        BackgroundRefresh.shared.register()
        return true
    }
    func applicationDidEnterBackground(_ application: UIApplication) { BackgroundRefresh.shared.schedule() }
}
