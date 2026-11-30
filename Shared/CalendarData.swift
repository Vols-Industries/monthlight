import Foundation

struct CalendarItem: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var calendarID: String
    var red: Double
    var green: Double
    var blue: Double
    var eventIdentifier: String? = nil

    func occurs(on day: Date, calendar: Calendar = .current) -> Bool {
        let startOfDay = calendar.startOfDay(for: day)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay)!
        return start < nextDay && (end > startOfDay || (start == end && start >= startOfDay))
    }
}

struct CalendarSnapshot: Codable {
    var updated: Date
    var authorized: Bool
    var items: [CalendarItem]
    static let empty = CalendarSnapshot(updated: .distantPast, authorized: false, items: [])
}

enum SharedCalendar {
    static let group = "group.industries.vols.monthlight"
    static var defaults: UserDefaults { UserDefaults(suiteName: group)! }
    static func widgetMonth(reference: Date = .now) -> Date {
        let stored = defaults.double(forKey: "widgetMonth")
        return stored == 0 ? reference : Date(timeIntervalSince1970: stored)
    }
    static var calendar: Calendar {
        var value = Calendar.current
        let first = defaults.integer(forKey: "firstWeekday")
        if (1...7).contains(first) { value.firstWeekday = first }
        return value
    }
    static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("calendar.json")
    }
    static func read() -> CalendarSnapshot {
        guard let file, let data = try? Data(contentsOf: file),
              let snapshot = try? JSONDecoder().decode(CalendarSnapshot.self, from: data)
        else { return .empty }
        return snapshot
    }
    static func write(_ snapshot: CalendarSnapshot) throws {
        guard let file else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(snapshot).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try file.excludeFromBackup()
    }
    static func days(in month: Date, calendar: Calendar = calendar) -> [Date] {
        let start = calendar.dateInterval(of: .month, for: month)!.start
        let offset = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: month)!.count
        let cells = ((offset + count + 6) / 7) * 7
        return (0..<cells).map { calendar.date(byAdding: .day, value: $0 - offset, to: start)! }
    }
    static func link(for date: Date) -> URL {
        URL(string: "monthlight://day?time=\(date.timeIntervalSince1970)")!
    }
}

extension URL {
    /// The widget snapshots are caches of calendar, reminder and Health data, rebuilt on every refresh. They
    /// stay out of iCloud and computer backups: Health data must never reach iCloud. An atomic write replaces
    /// the file, and the flag with it, so it is set again after every write.
    func excludeFromBackup() throws {
        var url = self
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}

struct CalendarRoute {
    let date: Date
    let isCreation: Bool
    init?(url: URL) {
        guard url.scheme == "monthlight", url.host == "day" || url.host == "event" || url.host == "new",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let value = components.queryItems?.first(where: { $0.name == "time" })?.value,
              let timestamp = Double(value), timestamp.isFinite,
              abs(timestamp) < 100_000_000_000 else { return nil }
        date = Date(timeIntervalSince1970: timestamp)
        isCreation = url.host == "new"
        if url.host == "event" {
            guard let identifier = components.queryItems?.first(where: { $0.name == "id" })?.value, !identifier.isEmpty else { return nil }
            // Older widget snapshots may still contain event links. Treat them
            // as day navigation, never as a request to present meeting details.
        }
    }
}
