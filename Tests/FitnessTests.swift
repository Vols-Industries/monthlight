import XCTest
import HealthKit
@testable import Monthlight

final class FitnessTests: XCTestCase {
    func testDistanceUnitsAndMissingData() {
        XCTAssertEqual(FitnessData.distanceText(1), "1 m")
        XCTAssertEqual(FitnessData.distanceText(nil), "—")
        XCTAssertEqual(FitnessData.distanceText(-1), "—")
        XCTAssertTrue(FitnessData.distanceText(2400).hasSuffix(" km"))
    }
    func testActivitySummaryGroupsOnlyTodaysWorkouts() {
        let now = Date.now
        var data = FitnessData(updated: now)
        data.distanceMeters = 2400
        data.workouts = [FitnessWorkout(id: "1", name: "Yoga", date: now, minutes: 30), FitnessWorkout(id: "2", name: "Yoga", date: now, minutes: 30), FitnessWorkout(id: "3", name: "Run", date: now.addingTimeInterval(-86400), minutes: 20)]
        let rows = data.activities(on: now)
        XCTAssertTrue(rows.contains { $0.title == "Yoga · 60 min" })
        XCTAssertFalse(rows.contains { $0.title.hasPrefix("Run") })
        XCTAssertTrue(data.activities(on: now.addingTimeInterval(86400)).isEmpty)
    }
    func testDailyMetricsExpireAtMidnightAndWhenTimeZoneChanges() {
        let now = Date.now
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
        var data = FitnessData(updated: now)
        XCTAssertTrue(data.isToday(on: now))
        XCTAssertFalse(data.isToday(on: midnight))
        data.timeZoneID = "different-zone"
        XCTAssertFalse(data.isToday(on: now))
    }
    func testRingProgressHandlesUnavailableAndInvalidGoals() {
        XCTAssertEqual(FitnessPanel.progress(value: 300, goal: 600), 0.5)
        XCTAssertEqual(FitnessPanel.progress(value: 900, goal: 600), 1)
        XCTAssertEqual(FitnessPanel.progress(value: nil, goal: 600), 0)
        XCTAssertEqual(FitnessPanel.progress(value: 200, goal: 0), 0)
        XCTAssertEqual(FitnessPanel.progress(value: .infinity, goal: 600), 0)
        XCTAssertEqual(FitnessPanel.progress(value: -10, goal: 600), 0)
    }
    func testMissingReadingsStayMissingAcrossCacheEncoding() throws {
        let data = FitnessData()
        let decoded = try JSONDecoder().decode(FitnessData.self, from: JSONEncoder().encode(data))
        XCTAssertNil(decoded.rings)
        XCTAssertNil(decoded.steps)
        XCTAssertNil(decoded.distanceMeters)
        XCTAssertNil(decoded.heartRate)
        XCTAssertFalse(decoded.isToday())
    }
    func testWidgetSnapshotsStayOutOfBackups() throws {
        // Saved twice: the atomic write replaces the file, so the flag must be set again each time.
        let fitness = FitnessData()
        try fitness.save(); try fitness.save()
        let dashboard = DashboardData.read()
        try dashboard.save()
        try SharedCalendar.write(SharedCalendar.read())
        for file in [FitnessData.file, DashboardData.file, SharedCalendar.file] {
            let url = try XCTUnwrap(file)
            XCTAssertEqual(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true, url.lastPathComponent)
        }
    }
    @MainActor func testPermissionsIncludeFitnessButExcludeSleep() {
        XCTAssertTrue(FitnessStore.readTypes.contains(HKObjectType.activitySummaryType()))
        XCTAssertTrue(FitnessStore.readTypes.contains(HKObjectType.workoutType()))
        XCTAssertTrue(FitnessStore.readTypes.contains(HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning)!))
        XCTAssertTrue(FitnessStore.readTypes.contains(HKObjectType.quantityType(forIdentifier: .stepCount)!))
        XCTAssertTrue(FitnessStore.readTypes.contains(HKObjectType.quantityType(forIdentifier: .heartRate)!))
        XCTAssertFalse(FitnessStore.readTypes.contains(HKObjectType.categoryType(forIdentifier: .sleepAnalysis)!))
    }
}

final class NoHealthDataTests: XCTestCase {
    /// A day without steps, or a phone without Health data, is "nothing to show", not a failed refresh.
    func testNoDataIsNotAFailure() {
        XCTAssertTrue(HKError(.errorNoData).isNoHealthData)
        XCTAssertFalse(HKError(.errorDatabaseInaccessible).isNoHealthData)
        XCTAssertFalse(CancellationError().isNoHealthData)
    }
}
