import SwiftUI
import EventKit
import HealthKit
import WidgetKit

@MainActor final class DashboardModel: ObservableObject {
    @Published var data = DashboardData.read()
    @Published var status = ""
    @Published var lastCompleted: TaskItem?
    @Published var completing: Set<String> = []

    func connectSteps() async {
        guard HKHealthStore.isHealthDataAvailable() else { status = "Apple Health is unavailable on this device."; return }
        do {
            let type = HKObjectType.quantityType(forIdentifier: .stepCount)!
            try await DashboardRefresh.shared.health.requestAuthorization(toShare: [], read: [type])
            SharedCalendar.defaults.set(true, forKey: "stepsRequested")
            BackgroundRefresh.shared.startHealthObserver()
            refreshSteps()
        } catch { status = error.localizedDescription }
    }
    func connectReminders() async {
        do { _ = try await DashboardRefresh.shared.reminders.requestFullAccessToReminders(); refreshReminders() }
        catch { status = error.localizedDescription }
    }
    func refreshSteps() {
        Task {
            do { try await DashboardRefresh.shared.refreshSteps(); data = DashboardData.read() }
            catch { status = "Steps could not refresh. Unlock your iPhone and check Health access." }
        }
    }
    func refreshReminders() {
        Task {
            do { try await DashboardRefresh.shared.refreshReminders(); data = DashboardData.read() }
            catch { status = error.localizedDescription }
        }
    }
    func complete(_ task: TaskItem) {
        guard !completing.contains(task.id) else { return }
        completing.insert(task.id)
        Task {
            defer { completing.remove(task.id) }
            do {
                try await DashboardRefresh.shared.completeReminder(id: task.id)
                data = DashboardData.read(); lastCompleted = task; status = ""
            } catch { status = error.localizedDescription; data = DashboardData.read() }
        }
    }
    func undoCompletion() {
        guard let task = lastCompleted else { return }
        Task {
            do {
                try await DashboardRefresh.shared.completeReminder(id: task.id, completed: false)
                data = DashboardData.read(); lastCompleted = nil; status = ""
            } catch { status = error.localizedDescription }
        }
    }
}

struct DashboardSettings: View {
    @ObservedObject var model: DashboardModel
    var body: some View {
        Section("To-do list") {
            Button("Connect Apple Reminders") { Task { await model.connectReminders() } }
            Text("Shows only the To Do list, earliest due first, then undated tasks.").font(.caption)
            ForEach(Array(model.data.tasks.prefix(10))) { task in
                Label(task.title, systemImage: "circle")
            }
        }
        Section("Daily steps") {
            Button("Connect Apple Health") { Task { await model.connectSteps() } }
            Button("Refresh steps") { model.refreshSteps() }
            Text("Read-only access to step count. No health data is written or uploaded.").font(.caption)
            if let steps = model.data.steps, steps.isCurrent(on: .now) {
                Label("\(steps.count.formatted()) steps today", systemImage: "figure.walk")
                Text("Updated \(steps.updated.formatted(date: .omitted, time: .shortened))").font(.caption)
            }
            if !model.status.isEmpty { Text(model.status).font(.caption) }
        }
    }
}
