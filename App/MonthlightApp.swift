import SwiftUI
import EventKit
import EventKitUI

@main struct MonthlightApp: App {
    @UIApplicationDelegateAdaptor(MonthlightDelegate.self) private var delegate
    var body: some Scene { WindowGroup { CalendarScreen() } }
}

struct EventEditor: UIViewControllerRepresentable {
    let store: EKEventStore
    let model: CalendarModel
    let event: EKEvent
    var completed: (EKEventEditViewAction) -> Void
    func makeCoordinator() -> Coordinator {
        let originalID = event.eventIdentifier
        let originalStart = event.startDate
        return Coordinator { action, savedEvent in
            if action != .canceled {
                model.applyCommittedEdit(savedEvent ?? event, originalID: originalID, originalStart: originalStart, deleted: action == .deleted)
            }
            completed(action)
        }
    }
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}
    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let completed: (EKEventEditViewAction, EKEvent?) -> Void
        init(_ completed: @escaping (EKEventEditViewAction, EKEvent?) -> Void) { self.completed = completed }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { completed(action, controller.event) }
    }
}

/// The public pages the App Store listing also links to.
enum AppLinks {
    static let privacy = URL(string: "https://vols-industries.github.io/light-apps/monthlight/privacy.html")!
    static let support = URL(string: "https://vols-industries.github.io/light-apps/support.html#monthlight")!
    static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "–") (\(info?["CFBundleVersion"] as? String ?? "–"))"
    }
}

struct EditSelection: Identifiable {
    let id = UUID()
    let event: EKEvent
}

struct MeetingDetails: UIViewControllerRepresentable {
    let event: EKEvent
    let edit: () -> Void
    let done: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(edit: edit, done: done) }
    func makeUIViewController(context: Context) -> UINavigationController {
        let details = EKEventViewController()
        details.delegate = context.coordinator
        details.event = event
        details.allowsEditing = false
        details.allowsCalendarPreview = false
        // EventKit can replace its own navigation items after appearing. Keep
        // our buttons on the containing controller so their actions remain ours.
        let container = UIViewController()
        container.navigationItem.title = "Meeting details"
        container.navigationItem.largeTitleDisplayMode = .never
        container.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: context.coordinator, action: #selector(Coordinator.close))
        container.navigationItem.rightBarButtonItem?.accessibilityIdentifier = "meetingDetails.done"
        if event.calendar.allowsContentModifications {
            container.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .edit, target: context.coordinator, action: #selector(Coordinator.beginEditing))
        }
        container.addChild(details)
        container.view.addSubview(details.view)
        details.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            details.view.topAnchor.constraint(equalTo: container.view.topAnchor),
            details.view.bottomAnchor.constraint(equalTo: container.view.bottomAnchor),
            details.view.leadingAnchor.constraint(equalTo: container.view.leadingAnchor),
            details.view.trailingAnchor.constraint(equalTo: container.view.trailingAnchor)
        ])
        details.didMove(toParent: container)
        let navigation = UINavigationController(rootViewController: container)
        navigation.navigationBar.prefersLargeTitles = false
        return navigation
    }
    func updateUIViewController(_ controller: UINavigationController, context: Context) {
        context.coordinator.edit = edit
        context.coordinator.done = done
    }
    final class Coordinator: NSObject, EKEventViewDelegate {
        var edit: () -> Void
        var done: () -> Void
        init(edit: @escaping () -> Void, done: @escaping () -> Void) { self.edit = edit; self.done = done }
        // EventKit installs its own native Done button when the view appears.
        // Its delegate must dismiss the SwiftUI sheet, just like our toolbar action.
        func eventViewController(_ controller: EKEventViewController, didCompleteWith action: EKEventViewAction) {
            done()
        }
        @objc func beginEditing() { edit() }
        @objc func close() { done() }
    }
}

struct EditableMeetingDetails: View {
    let event: EKEvent
    @ObservedObject var model: CalendarModel
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var revision = 0
    var body: some View {
        // One navigation controller owns the bar and safe-area insets.
        MeetingDetails(event: event, edit: { editing = true }, done: { dismiss() })
            .id(revision)
            .sheet(isPresented: $editing) {
                EventEditor(store: model.store, model: model, event: event) { action in
                    editing = false
                    let date = event.startDate ?? Date.now
                    if action == .deleted { dismiss() } else { revision += 1 }
                    if action != .canceled { model.scheduleRefresh(around: date) }
                }
            }
    }
}

struct ReminderSelection: Identifiable {
    let id: String
}
struct ReminderNoteView: View {
    let identifier: String
    @State private var reminder: EKReminder?
    var body: some View {
        Form {
            if let reminder {
                Section { Text(reminder.title ?? "Untitled").font(.title3).textSelection(.enabled) }
                Section("Notes") { Text(reminder.notes?.isEmpty == false ? reminder.notes! : "No notes").textSelection(.enabled) }
                if let due = reminder.dueDateComponents.flatMap({ ($0.calendar ?? Calendar.current).date(from: $0) }) {
                    Section("Due") { Text(due.formatted(date: .complete, time: .shortened)) }
                }
                Section("List") { Text(reminder.calendar.title) }
                if let url = reminder.url, ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
                    Section { Link("Open attached link", destination: url) }
                }
            } else { Text("Reminder unavailable. Check Reminders access or refresh the list.") }
        }
        .navigationTitle("Reminder").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if EKEventStore.authorizationStatus(for: .reminder) == .fullAccess {
                reminder = DashboardRefresh.shared.reminders.calendarItem(withIdentifier: identifier) as? EKReminder
            }
        }
    }
}

struct CalendarScreen: View {
    @StateObject private var model = CalendarModel()
    @StateObject private var dashboard = DashboardModel()
    @Environment(\.scenePhase) private var phase
    @State private var month = Date.now
    @State private var day = Date.now
    @State private var query = ""
    @State private var edit: EditSelection?
    @State private var details: EditSelection?
    @State private var reminderSelection: ReminderSelection?
    @State private var scrollReset = UUID()
    @State private var settings = false
    @State private var fitness = false
    @AppStorage("firstWeekday", store: SharedCalendar.defaults) private var firstWeekday = 0

    var body: some View {
        NavigationStack() {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack {
                        Button { move(-1) } label: {
                            Image(systemName: "chevron.left").frame(width: 44, height: 44)
                        }.accessibilityLabel("Previous month")
                        Spacer()
                        Text(month.formatted(.dateTime.month(.wide).year()))
                            .font(.title2.bold()).multilineTextAlignment(.center)
                        Spacer()
                        Button { move(1) } label: {
                            Image(systemName: "chevron.right").frame(width: 44, height: 44)
                        }.accessibilityLabel("Next month")
                    }
                    MonthGrid(month: month, items: model.items, selected: day) { day = $0; query = ""; scrollReset = UUID() }
                        .frame(height: 250)
                    if !model.authorized {
                        ContentUnavailableView {
                            Label("Connect your calendars", systemImage: "calendar")
                        } description: {
                            Text("Allow calendar access to see your events here.")
                        } actions: {
                            Button("Connect calendars") { Task { await model.connect() } }.buttonStyle(.borderedProminent)
                            Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(query.isEmpty ? day.formatted(date: .complete, time: .omitted) : "Results in loaded months")
                                .font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                            let matches = model.events.filter { event in
                                if !query.isEmpty { return (event.title ?? "").localizedCaseInsensitiveContains(query) }
                                let start = Calendar.current.startOfDay(for: day)
                                let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
                                return event.startDate < end && (event.endDate > start || (event.startDate == event.endDate && event.startDate >= start))
                            }
                            if matches.isEmpty { Text("No events for this day").foregroundStyle(.secondary) }
                            ForEach(Array(matches.enumerated()), id: \.offset) { _, event in
                                HStack(spacing: 8) {
                                    Button { details = EditSelection(event: event) } label: {
                                        HStack(spacing: 8) {
                                            RoundedRectangle(cornerRadius: 2)
                                                .fill(Color(cgColor: event.calendar.cgColor)).frame(width: 3, height: 34)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(event.title ?? "Untitled")
                                                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                                                    .foregroundStyle(.primary)
                                                Text(eventRowMetadata(event))
                                                    .font(.system(size: 11)).foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }.frame(maxWidth: .infinity, alignment: .leading)
                                        }.frame(minHeight: 44).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                     .accessibilityLabel("Open meeting: \(event.title ?? "Untitled"). \(eventRowMetadata(event))")
                                    if event.calendar.allowsContentModifications {
                                        Button { edit = EditSelection(event: event) } label: {
                                            Image(systemName: "pencil").frame(width: 36, height: 44)
                                        }.accessibilityLabel("Edit \(event.title ?? "meeting")")
                                    }
                                }
                                Divider()
                            }
                        }
                    }
                    if let steps = dashboard.data.steps, steps.isCurrent(on: .now) {
                        Label("\(steps.count.formatted()) steps today", systemImage: "figure.walk")
                            .font(.headline).foregroundStyle(.teal)
                    }
                    Divider()
                    HStack {
                        Text("To do").font(.title2.bold())
                        Spacer()
                        if dashboard.lastCompleted != nil { Button("Undo completion") { dashboard.undoCompletion() } }
                    }
                    if !dashboard.status.isEmpty { Text(dashboard.status).font(.caption).foregroundStyle(.secondary) }
                    if !dashboard.data.remindersAuthorized {
                        Button("Connect Apple Reminders") { Task { await dashboard.connectReminders() } }
                    } else if dashboard.data.tasks.isEmpty {
                        Text(SharedCalendar.defaults.bool(forKey: "todoListMissing") ? "To Do list not found" : "No incomplete tasks in To Do").foregroundStyle(.secondary)
                    } else {
                        ForEach(dashboard.data.tasks) { task in
                            HStack(alignment: .top, spacing: 12) {
                                Button { dashboard.complete(task) } label: {
                                    Image(systemName: "circle").frame(width: 32, height: 32).foregroundStyle(.teal)
                                }.disabled(dashboard.completing.contains(task.id))
                                 .accessibilityLabel("Complete reminder: \(task.title)")
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(task.title).font(.body).fixedSize(horizontal: false, vertical: true)
                                    if let due = task.due {
                                        Text(due.formatted(date: .abbreviated, time: .omitted)).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }.padding(20)
            }
            .id(scrollReset)
            .background(Color(uiColor: .systemGroupedBackground))
            .refreshable { _ = await BackgroundRefresh.shared.refresh(); reload(); dashboard.data = DashboardData.read() }
            .navigationTitle("Monthlight").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search loaded months")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Today") { day = .now; month = .now; model.refresh() } }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { fitness = true } label: { Image(systemName: "figure.run") }.accessibilityLabel("Fitness dashboard")
                    Button { settings = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Settings")
                    Button { createEvent(on: day) } label: { Image(systemName: "plus") }
                        .disabled(!model.authorized).accessibilityLabel("Add event")
                }
            }
            .sheet(isPresented: $fitness) { FitnessScreen() }
            .sheet(item: $reminderSelection) { selection in
                NavigationStack {
                    Group {
                        if selection.id == "all" {
                            List(dashboard.data.tasks) { task in
                                NavigationLink(task.title) { ReminderNoteView(identifier: task.id) }
                            }.navigationTitle("To Do")
                        } else { ReminderNoteView(identifier: selection.id) }
                    }
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { reminderSelection = nil } } }
                }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .sheet(item: $details) { selection in
                EditableMeetingDetails(event: selection.event, model: model)
                    .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
            }
            .sheet(item: $edit) { selection in
                EventEditor(store: model.store, model: model, event: selection.event) { action in
                    edit = nil
                    if action != .canceled { model.scheduleRefresh(around: month) }
                }
            }
            .sheet(isPresented: $settings) {
                NavigationStack {
                    Form {
                        DashboardSettings(model: dashboard)
                        Picker("Week starts", selection: $firstWeekday) {
                            Text("System default").tag(0)
                            Text("Sunday").tag(1)
                            Text("Monday").tag(2)
                            Text("Saturday").tag(7)
                        }.onChange(of: firstWeekday) { _, _ in reload() }
                        Section("Visible calendars") {
                            ForEach(model.calendars, id: \.calendarIdentifier) { calendar in
                                Toggle(calendar.title, isOn: Binding(get: {
                                    !model.hidden.contains(calendar.calendarIdentifier)
                                }, set: { visible in
                                    var hidden = model.hidden
                                    if visible { hidden.remove(calendar.calendarIdentifier) } else { hidden.insert(calendar.calendarIdentifier) }
                                    model.hidden = hidden
                                    reload()
                                }))
                            }
                        }
                        Text("Accounts and shared calendars come from calendars already configured on this iPhone.").font(.footnote)
                        Section("About") {
                            Link("Privacy policy", destination: AppLinks.privacy)
                            Link("Support", destination: AppLinks.support)
                            LabeledContent("Version", value: AppLinks.version)
                        }
                    }.navigationTitle("Settings")
                        .toolbar { Button("Done") { settings = false } }
                }
            }
            .alert("Calendar", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("OK") { model.error = nil }
            } message: { Text(model.error ?? "") }
            .onAppear { reload(); dashboard.refreshReminders(); dashboard.refreshSteps() }
            .onChange(of: phase) { _, value in if value == .active { reload(); dashboard.refreshReminders(); dashboard.refreshSteps() } }
            .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).debounce(for: .milliseconds(200), scheduler: RunLoop.main)) { _ in model.scheduleRefresh(around: month); dashboard.refreshReminders() }
            .onOpenURL { url in
                if url.scheme == "monthlight", url.host == "fitness-sharing" {
                    UIApplication.shared.open(URL(string: "activitysharing://")!, options: [:]) { opened in
                        if !opened {
                            UIApplication.shared.open(URL(string: "fitnessapp://")!, options: [:]) { appOpened in
                                if !appOpened { DispatchQueue.main.async { fitness = true } }
                            }
                        }
                    }
                    return
                }
                if url.scheme == "monthlight", url.host == "fitness" {
                    settings = false; edit = nil; details = nil; reminderSelection = nil
                    fitness = true
                    return
                }
                if url.scheme == "monthlight", url.host == "reminder" || url.host == "reminders" {
                    settings = false; fitness = false; edit = nil; details = nil
                    dashboard.refreshReminders()
                    reminderSelection = nil
                    // Also accept cached per-task links, but always open the main app.
                    UIApplication.shared.open(TaskItem.remindersAppURL, options: [:]) { opened in
                        if !opened {
                            DispatchQueue.main.async { reminderSelection = ReminderSelection(id: "all") }
                        }
                    }
                    return
                }
                reminderSelection = nil
                guard let route = CalendarRoute(url: url) else { return }
                settings = false; fitness = false; edit = nil; details = nil; query = ""
                day = route.date; month = day; reload()
                scrollReset = UUID()
                if route.isCreation { createEvent(on: day); return }
                // Widget taps always stop at the selected day's meeting list.
                // Details are presented only by the meeting-row button above.
            }
        }.tint(.teal)
    }
    private func createEvent(on date: Date) {
        guard model.authorized else {
            model.error = "Connect your calendars before creating an event."; return
        }
        guard let target = model.store.defaultCalendarForNewEvents, target.allowsContentModifications else {
            model.error = "No writable default calendar is available. Choose one in iPhone Calendar settings."; return
        }
        let event = EKEvent(eventStore: model.store)
        event.calendar = target
        event.startDate = Calendar.current.isDateInToday(date) ? Date.now : Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: date)!
        event.endDate = event.startDate.addingTimeInterval(3600)
        edit = EditSelection(event: event)
    }
    private func eventRowMetadata(_ event: EKEvent) -> String {
        var parts: [String] = []
        if event.status == .canceled { parts.append("Canceled") }
        if event.isAllDay {
            parts.append("All day")
        } else {
            let sameDay = Calendar.current.isDate(event.startDate, inSameDayAs: event.endDate)
            let start = event.startDate.formatted(date: sameDay ? .omitted : .abbreviated, time: .shortened)
            let end = event.endDate.formatted(date: sameDay ? .omitted : .abbreviated, time: .shortened)
            parts.append("\(start)–\(end)")
            let minutes = max(0, Int(event.endDate.timeIntervalSince(event.startDate) / 60))
            if minutes >= 60 {
                parts.append(minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m")
            } else { parts.append("\(minutes)m") }
        }
        let location = (event.location ?? "").split(whereSeparator: { $0.isNewline }).joined(separator: ", ")
        let meetingText = [event.url?.absoluteString ?? "", location, event.notes ?? ""].joined(separator: " ").lowercased()
        let service: String? = meetingText.contains("teams.microsoft.com") || meetingText.contains("teams.live.com") ? "Teams" :
            meetingText.contains("zoom.us") ? "Zoom" : meetingText.contains("meet.google.com") ? "Google Meet" :
            meetingText.contains("webex.com") ? "Webex" : nil
        if !location.isEmpty && !location.lowercased().contains("https://") && !location.lowercased().contains("http://") {
            parts.append(location)
        } else if let service { parts.append(service) }
        if let title = event.calendar?.title, !title.isEmpty { parts.append(title) }
        return parts.joined(separator: " · ")
    }
    private func reload() { model.refreshVisibleMonth(around: month) }
    private func move(_ delta: Int) {
        month = Calendar.current.date(byAdding: .month, value: delta, to: month)!
        day = month
        model.refresh(around: month)
    }
}
