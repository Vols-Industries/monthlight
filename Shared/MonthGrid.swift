import SwiftUI

struct MonthGrid: View {
    var month: Date
    var items: [CalendarItem]
    var compact = false
    var showTitles = false
    var showCounts = false
    var titleLimit = 2
    var eventFontSize: CGFloat = 9
    var eventLineLimit = 1
    var selected: Date? = nil
    var referenceDate: Date = .now
    var select: ((Date) -> Void)? = nil
    private var calendar: Calendar { SharedCalendar.calendar }

    var body: some View {
        let days = SharedCalendar.days(in: month)
        Grid(horizontalSpacing: 3, verticalSpacing: compact ? 2 : 8) {
            GridRow {
                ForEach(0..<7, id: \.self) { index in
                    Text(calendar.veryShortStandaloneWeekdaySymbols[(index + calendar.firstWeekday - 1) % 7])
                        .font(.system(size: compact ? 10 : 12, weight: .semibold))
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<(days.count / 7), id: \.self) { row in
                GridRow {
                    ForEach(0..<7, id: \.self) { col in
                        let day = days[row * 7 + col]
                        if let select {
                            Button { select(day) } label: { cell(day) }.buttonStyle(.plain)
                        } else {
                            cell(day)
                        }
                    }
                }
            }
        }
    }

    private func cell(_ day: Date) -> some View {
        let events = items.filter { $0.occurs(on: day, calendar: calendar) }
        let today = calendar.isDate(day, inSameDayAs: referenceDate)
        let inMonth = calendar.isDate(day, equalTo: month, toGranularity: .month)
        return VStack(spacing: 2) {
            let dateLabel = Text("\(calendar.component(.day, from: day))")
                .font(.system(size: compact ? 12 : 17, weight: today ? .bold : .medium, design: .rounded))
                .frame(width: compact ? 20 : 28, height: compact ? 17 : 28)
                .foregroundStyle(today ? Color.white : Color.primary)
                .background(today ? Color.teal : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(selected.map { calendar.isDate($0, inSameDayAs: day) } == true ? Color.teal : .clear))
            if select == nil {
                Link(destination: SharedCalendar.link(for: day)) { dateLabel }
                    .buttonStyle(.plain)
                    .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
            } else {
                dateLabel
            }
            if showTitles {
                ForEach(Array(events.prefix(titleLimit))) { item in
                    Link(destination: SharedCalendar.link(for: day)) {
                        Text(item.title)
                            .font(.system(size: eventFontSize, weight: .medium)).lineLimit(eventLineLimit)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(Color(red: item.red, green: item.green, blue: item.blue))
                            .padding(.horizontal, 2)
                            .background(Color(red: item.red, green: item.green, blue: item.blue).opacity(0.12), in: RoundedRectangle(cornerRadius: 2))
                    }.buttonStyle(.plain)
                    .accessibilityLabel("Show day’s meetings: \(item.title)")
                }
                if events.count > titleLimit {
                    Link("+\(events.count - titleLimit) more", destination: SharedCalendar.link(for: day))
                        .font(.system(size: 8)).foregroundStyle(.secondary)
                }
            } else if showCounts {
                Link(destination: SharedCalendar.link(for: day)) {
                    Text(events.isEmpty ? " " : "\(events.count)")
                        .font(.system(size: 9, weight: .semibold)).foregroundStyle(.teal)
                }.accessibilityLabel("\(events.count) events, open day")
            } else {
                HStack(spacing: 2) {
                    ForEach(Array(events.prefix(3))) { item in
                        Circle().fill(Color(red: item.red, green: item.green, blue: item.blue)).frame(width: 3, height: 3)
                    }
                }.frame(height: 3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(inMonth ? 1 : 0.3)
        .accessibilityElement(children: .contain)
    }
}
