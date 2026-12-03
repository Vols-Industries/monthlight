import Foundation
import HealthKit
import WidgetKit

extension Error {
    /// HealthKit answers a statistics query over no samples (no steps yet today, or a phone with no Health
    /// data at all) with this error, not with an empty result. It means "nothing to show", not a failure.
    var isNoHealthData: Bool { (self as? HKError)?.code == .errorNoData }
}

@MainActor final class FitnessStore {
    static let shared = FitnessStore()
    private let health = HKHealthStore()
    private var work: Task<Void, Error>?
    private var observers: [HKObserverQuery] = []
    static var readTypes: Set<HKObjectType> {
        [HKObjectType.activitySummaryType(), HKObjectType.workoutType(),
         HKObjectType.quantityType(forIdentifier: .stepCount)!,
         HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning)!,
         HKObjectType.quantityType(forIdentifier: .heartRate)!]
    }
    func connect() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw RefreshError.unavailable }
        try await health.requestAuthorization(toShare: [], read: Self.readTypes)
        SharedCalendar.defaults.set(true, forKey: "fitnessRequested")
        startObservers()
        try await refresh()
    }
    func startObservers() {
        guard observers.isEmpty, SharedCalendar.defaults.bool(forKey: "fitnessRequested") else { return }
        for type in Self.readTypes.compactMap({ $0 as? HKSampleType }) {
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                guard error == nil else { completion(); return }
                Task { @MainActor in
                    defer { completion() }
                    try? await self.refresh()
                }
            }
            observers.append(query); health.execute(query)
            health.enableBackgroundDelivery(for: type, frequency: .hourly) { _, _ in }
        }
    }
    func refresh() async throws {
        guard SharedCalendar.defaults.bool(forKey: "fitnessRequested") else { return }
        if let work { return try await work.value }
        let task = Task { @MainActor in try await self.load() }
        work = task
        defer { work = nil }
        try await task.value
    }
    private func samples(_ type: HKSampleType, predicate: NSPredicate, limit: Int = HKObjectQueryNoLimit) async throws -> [HKSample] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: limit, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)]) { _, result, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: result ?? []) }
            }
            health.execute(query)
        }
    }
    private func load() async throws {
        let now = Date.now, calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        var result = FitnessData(updated: now)
        let today = HKQuery.predicateForSamples(withStart: start, end: now, options: .strictStartDate)
        let steps = HKObjectType.quantityType(forIdentifier: .stepCount)!
        result.steps = try await withCheckedThrowingContinuation { continuation in
            health.execute(HKStatisticsQuery(quantityType: steps, quantitySamplePredicate: today, options: .cumulativeSum) { _, statistics, error in
                if let error {
                    if error.isNoHealthData { continuation.resume(returning: nil) } else { continuation.resume(throwing: error) }
                } else {
                    let count = statistics?.sumQuantity()?.doubleValue(for: .count())
                    continuation.resume(returning: count.flatMap { $0.isFinite && $0 >= 0 && $0 < Double(Int.max) ? Int($0.rounded()) : nil })
                }
            })
        }
        let distanceType = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning)!
        // Optional new permission must not prevent existing fitness data from updating.
        result.distanceMeters = try? await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Double?, Error>) in
            health.execute(HKStatisticsQuery(quantityType: distanceType, quantitySamplePredicate: today, options: .cumulativeSum) { _, statistics, error in
                if let error { continuation.resume(throwing: error) }
                else {
                    let meters = statistics?.sumQuantity()?.doubleValue(for: .meter())
                    continuation.resume(returning: meters.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil })
                }
            })
        }
        var components = calendar.dateComponents([.era, .year, .month, .day], from: now)
        components.calendar = calendar
        let summaries: [HKActivitySummary] = try await withCheckedThrowingContinuation { continuation in
            health.execute(HKActivitySummaryQuery(predicate: HKQuery.predicateForActivitySummary(with: components)) { _, values, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: values ?? []) }
            })
        }
        if let summary = summaries.first(where: {
            guard let day = calendar.date(from: $0.dateComponents(for: calendar)) else { return false }
            return calendar.isDate(day, inSameDayAs: now)
        }) {
            let minutes = summary.activityMoveMode == .appleMoveTime
            result.rings = FitnessRings(
                move: minutes ? summary.appleMoveTime.doubleValue(for: .minute()) : summary.activeEnergyBurned.doubleValue(for: .kilocalorie()),
                moveGoal: minutes ? summary.appleMoveTimeGoal.doubleValue(for: .minute()) : summary.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie()),
                moveUnit: minutes ? "min" : "kcal",
                exercise: summary.appleExerciseTime.doubleValue(for: .minute()), exerciseGoal: summary.exerciseTimeGoal?.doubleValue(for: .minute()),
                stand: summary.appleStandHours.doubleValue(for: .count()), standGoal: summary.standHoursGoal?.doubleValue(for: .count()))
        }
        let recent = HKQuery.predicateForSamples(withStart: calendar.date(byAdding: .day, value: -7, to: now)!, end: now)
        let workouts = try await samples(HKObjectType.workoutType(), predicate: recent)
        result.workouts = (workouts as? [HKWorkout] ?? []).map {
            FitnessWorkout(id: $0.uuid.uuidString, name: Self.workoutName($0.workoutActivityType), date: $0.startDate, minutes: $0.duration / 60)
        }
        let heart = try await samples(HKObjectType.quantityType(forIdentifier: .heartRate)!, predicate: recent, limit: 1)
        if let sample = heart.first as? HKQuantitySample {
            result.heartRate = sample.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
            result.heartRateDate = sample.endDate
        }
        try result.save()
        WidgetCenter.shared.reloadTimelines(ofKind: "MonthlightFitness")
    }
    private static func workoutName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .walking: return "Walk"
        case .running: return "Run"
        case .cycling: return "Cycling"
        case .swimming: return "Swim"
        case .hiking: return "Hike"
        case .yoga: return "Yoga"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Strength training"
        case .highIntensityIntervalTraining: return "HIIT"
        case .pilates: return "Pilates"
        case .elliptical: return "Elliptical"
        case .rowing: return "Rowing"
        default: return "Workout"
        }
    }
}
