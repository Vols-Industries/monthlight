import Foundation

struct FitnessRings: Codable {
    var move: Double
    var moveGoal: Double
    var moveUnit: String
    var exercise: Double
    var exerciseGoal: Double?
    var stand: Double
    var standGoal: Double?
}
struct FitnessWorkout: Codable, Identifiable {
    var id: String
    var name: String
    var date: Date
    var minutes: Double
}
struct FitnessData: Codable {
    var updated: Date = .distantPast
    var timeZoneID: String = TimeZone.current.identifier
    var rings: FitnessRings?
    var steps: Int?
    var distanceMeters: Double? = nil
    var heartRate: Double?
    var heartRateDate: Date?
    var workouts: [FitnessWorkout] = []
    func isToday(on date: Date = .now) -> Bool {
        timeZoneID == TimeZone.current.identifier && Calendar.current.isDate(updated, inSameDayAs: date)
    }
    static func distanceText(_ meters: Double?) -> String {
        guard let meters, meters.isFinite, meters >= 0 else { return "—" }
        if meters < 1000 { return "\(meters.formatted(.number.precision(.fractionLength(0)))) m" }
        return "\((meters / 1000).formatted(.number.precision(.fractionLength(1)))) km"
    }
    func activities(on date: Date) -> [(title: String, symbol: String)] {
        guard isToday(on: date) else { return [] }
        var result: [(String, String)] = []
        if let distanceMeters { result.append(("Walked / ran \(Self.distanceText(distanceMeters))", "figure.walk")) }
        if let rings {
            result.append(("Stood during \(Int(rings.stand)) hours", "figure.stand"))
        }
        let todayWorkouts = workouts.filter { Calendar.current.isDate($0.date, inSameDayAs: date) && $0.date <= date }
        let grouped = Dictionary(grouping: todayWorkouts, by: \.name)
        for name in grouped.keys.sorted() {
            let minutes = grouped[name]!.reduce(0) { $0 + $1.minutes }
            result.append(("\(name) · \(minutes.formatted(.number.precision(.fractionLength(0)))) min", name == "Yoga" ? "figure.yoga" : "figure.run"))
        }
        if todayWorkouts.isEmpty, let rings {
            result.append(("Exercise · \(Int(rings.exercise)) min", "figure.run"))
        }
        return result
    }
    static var file: URL? { SharedCalendar.file?.deletingLastPathComponent().appendingPathComponent("fitness.json") }
    static func read() -> Self {
        guard let file, let data = try? Data(contentsOf: file), let result = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return result
    }
    func save() throws {
        guard let file = Self.file else { throw CocoaError(.fileNoSuchFile) }
        try JSONEncoder().encode(self).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        try file.excludeFromBackup()
    }
}
