import SwiftUI
import WidgetKit
import AppIntents

struct MonthEntry: TimelineEntry {
    var date: Date
    var selectedMonth: Double = SharedCalendar.defaults.double(forKey: "widgetMonth")
    var displayedMonth: Date { selectedMonth == 0 ? date : Date(timeIntervalSince1970: selectedMonth) }
    var snapshot: CalendarSnapshot
    var dashboard: DashboardData = DashboardData.read()
    var taskPage: Int = SharedCalendar.defaults.integer(forKey: "taskPage")
}
struct MonthProvider: TimelineProvider {
    func placeholder(in context: Context) -> MonthEntry { MonthEntry(date: .now, snapshot: .empty) }
    func getSnapshot(in context: Context, completion: @escaping (MonthEntry) -> Void) {
        completion(MonthEntry(date: .now, snapshot: SharedCalendar.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<MonthEntry>) -> Void) {
        let snapshot = SharedCalendar.read()
        let now = Date.now
        let cal = Calendar.current
        // Include future midnights so the date highlight can roll over without the app opening.
        let entries = [MonthEntry(date: now, snapshot: snapshot)] + (1...7).map {
            MonthEntry(date: cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: now))!, snapshot: snapshot)
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(3600))))
    }
}
struct MonthWidgetView: View {
    var entry: MonthEntry
    @Environment(\.widgetFamily) private var family
    private var expanded: Bool {
        if #available(iOS 27.0, *) { return family == .systemExtraLargePortrait || family == .systemExtraLarge }
        return family == .systemExtraLarge
    }
    private func adjacentMonth(_ delta: Int) -> Date {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .month, for: entry.displayedMonth)!.start
        return calendar.date(byAdding: .month, value: delta, to: start)!
    }
    private var visibleTasks: [TaskItem] { Array(entry.dashboard.tasks.prefix(9)) }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .center, spacing: 4) {
                Button(intent: ChangeWidgetMonthIntent(timestamp: adjacentMonth(-1).timeIntervalSince1970)) {
                    Image(systemName: "chevron.left").frame(width: 36, height: 36)
                }.buttonStyle(.plain).accessibilityLabel("Previous month")
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.displayedMonth.formatted(.dateTime.month(.wide)).uppercased())
                        .font(.system(size: 15, weight: .regular))
                        .lineLimit(1).minimumScaleFactor(0.75).layoutPriority(1)
                    Text(entry.displayedMonth.formatted(.dateTime.year())).font(.system(size: 9)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 2)
                VStack(alignment: .trailing, spacing: 1) {
                    if let steps = entry.dashboard.steps, steps.isCurrent(on: entry.date) {
                        Label(steps.count.formatted(), systemImage: "figure.walk")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(.teal)
                        Text("Steps · \(steps.updated.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 9)).foregroundStyle(.secondary)
                    } else {
                        Label("Steps —", systemImage: "figure.walk")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }.privacySensitive()
                Link(destination: URL(string: "monthlight://new?time=\(entry.date.timeIntervalSince1970)")!) {
                    Image(systemName: "plus").frame(width: 28, height: 28)
                }.accessibilityLabel("Create calendar event")
                Button(intent: ChangeWidgetMonthIntent(timestamp: adjacentMonth(1).timeIntervalSince1970)) {
                    Image(systemName: "chevron.right").frame(width: 36, height: 36)
                }.buttonStyle(.plain).accessibilityLabel("Next month")
            }
            CompactMonthCalendar(date: entry.displayedMonth, today: entry.date, items: entry.snapshot.items, fillsAvailableSpace: true, wrapEventTitles: family == .systemLarge)
            if expanded {
                Divider().opacity(0.35)
                VStack(alignment: .leading, spacing: 5) {
                    Link("TO DO", destination: TaskItem.widgetURL)
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
                    if !entry.dashboard.remindersAuthorized {
                        Text("Connect Apple Reminders in the app").font(.system(size: 11))
                    } else if entry.dashboard.tasks.isEmpty {
                        Text(SharedCalendar.defaults.bool(forKey: "todoListMissing") ? "To Do list not found" : "No incomplete tasks in To Do").font(.system(size: 11)).foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .leading), count: 3), alignment: .leading, spacing: 6) {
                        ForEach(visibleTasks) { task in
                            Link(destination: TaskItem.widgetURL) {
                                Label(task.title, systemImage: "circle")
                                    .font(.system(size: 9)).lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.plain).accessibilityLabel("\(task.title). Open Apple Reminders")
                        }
                        }
                    }
                    if entry.dashboard.tasks.count > 9 {
                        Link("+\(entry.dashboard.tasks.count - 9) more", destination: TaskItem.widgetURL)
                            .font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                }
            }
            if expanded, let message = SharedCalendar.defaults.string(forKey: "reminderActionError") {
                Text(message).font(.system(size: 9)).foregroundStyle(.red).lineLimit(2)
            }
            HStack {
                if !entry.snapshot.authorized {
                    Text("Open Monthlight → Connect calendars")
                } else {
                    Text("Calendar synced \(entry.snapshot.updated.formatted(date: .omitted, time: .shortened))")
                }
                Spacer()
                Button(intent: RefreshWidgetIntent()) {
                    Image(systemName: "arrow.clockwise").frame(width: 28, height: 28)
                }.buttonStyle(.plain).accessibilityLabel("Refresh widget")
            }.font(.system(size: 8)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .padding(.top, 12)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(SharedCalendar.link(for: entry.date))
    }
}
// Fixed-width day columns prevent long titles from widening the calendar.
struct CompactMonthCalendar: View {
    let date: Date
    let today: Date
    let items: [CalendarItem]
    var fillsAvailableSpace = false
    var wrapEventTitles = false
    private var calendar: Calendar { SharedCalendar.calendar }

    private let compactWeekHeight: CGFloat = 64
    private var naturalHeight: CGFloat {
        15 + CGFloat(SharedCalendar.days(in: date).count / 7) * compactWeekHeight
    }
    var body: some View {
        GeometryReader { geometry in
            let dates = SharedCalendar.days(in: date)
            let weeks = dates.count / 7
            let column = max(1, (geometry.size.width - 6) / 7)
            let rowHeight = max(0, geometry.size.height - 15) / CGFloat(max(1, weeks))
            VStack(spacing: 0) {
                HStack(spacing: 1) {
                    ForEach(0..<7, id: \.self) { index in
                        Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + index) % 7])
                            .font(.system(size: 8, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: column, height: 15)
                    }
                }
                ForEach(0..<weeks, id: \.self) { week in
                    let row = rowHeight
                    HStack(alignment: .top, spacing: 1) {
                        ForEach(0..<7, id: \.self) { weekday in
                            dayCell(dates[week * 7 + weekday], width: column, height: row)
                        }
                    }.frame(height: row, alignment: .top)
                }
            }
        }
        .frame(maxHeight: fillsAvailableSpace ? .infinity : naturalHeight, alignment: .top)
    }

    private func dayCell(_ day: Date, width: CGFloat, height: CGFloat) -> some View {
        let events = items.filter { $0.occurs(on: day, calendar: calendar) }
        let today = calendar.isDate(day, inSameDayAs: self.today)
        let inMonth = calendar.isDate(day, equalTo: date, toGranularity: .month)
        let dateHeight: CGFloat = wrapEventTitles ? 16 : 18
        let rowSpacing: CGFloat = wrapEventTitles ? 0.5 : 1
        let available = max(0, height - dateHeight - 2)
        let twoLineCapacity = Int(available / (20 + rowSpacing))
        // Use two lines on quiet days and compact rows when there are more meetings.
        let useTwoLines = wrapEventTitles && events.count <= twoLineCapacity
        let titleHeight: CGFloat = useTwoLines ? 20 : (wrapEventTitles ? 9.5 : 10)
        let capacity = max(0, Int(available / (titleHeight + rowSpacing)))
        let shown = min(events.count, capacity)
        return Link(destination: SharedCalendar.link(for: day)) {
            VStack(alignment: .leading, spacing: rowSpacing) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: today ? 11 : 10, weight: today ? .heavy : .regular))
                    .foregroundStyle(today ? Color.white : Color.primary)
                    .frame(width: today ? 25 : dateHeight, height: dateHeight)
                    .background(today ? Color(red: 0.0, green: 0.43, blue: 0.46) : Color.clear, in: Capsule())
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        if events.count > shown {
                            Text("+\(events.count - shown)").font(.system(size: 7)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(height: dateHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                ForEach(Array(events.prefix(shown))) { item in
                    let tint = Color(red: item.red, green: item.green, blue: item.blue)
                    HStack(alignment: .top, spacing: 3) {
                        Rectangle().fill(tint).frame(width: wrapEventTitles ? 1.5 : 2)
                        Text(item.title).font(.system(size: wrapEventTitles && !useTwoLines ? 7.5 : 8, weight: .regular)).fontWidth(wrapEventTitles ? .condensed : .standard)
                            .foregroundStyle(.primary.opacity(0.8))
                            .lineLimit(useTwoLines ? 2 : 1)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(width: width, height: titleHeight, alignment: .top)
                    .background(item.allDay ? tint.opacity(0.2) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 1))
                }
                Spacer(minLength: 0)
            }
            .frame(width: width, height: height, alignment: .top)
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((today ? "Today, " : "") + day.formatted(date: .complete, time: .omitted) + ", \(events.count) events. Show day's meetings.")
        .frame(width: width, height: height, alignment: .top)
        .background(today ? Color.teal.opacity(0.23) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            if today {
                RoundedRectangle(cornerRadius: 5).strokeBorder(Color.teal, lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        .opacity(inMonth || today ? 1 : 0.25)
        .buttonStyle(.plain)
    }
}

struct MonthWidget: Widget {
    private var families: [WidgetFamily] {
        if #available(iOS 27.0, *) { return [.systemLarge, .systemExtraLargePortrait, .systemExtraLarge] }
        return [.systemLarge, .systemExtraLarge]
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MonthlightMonth", provider: MonthProvider()) { entry in
            MonthWidgetView(entry: entry)
        }
        .configurationDisplayName("Month, tasks & steps")
        .description("Your full month, Apple Reminders, and daily steps.")
        .supportedFamilies(families)
        .contentMarginsDisabled()
    }
}
