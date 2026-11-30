import SwiftUI

struct FitnessPanel: View {
    let data: FitnessData
    var date: Date = .now
    var expanded = false
    var compact = false
    var showsActivities = true
    var squareProgress = false
    private var today: Bool { data.isToday(on: date) }
    private var rings: FitnessRings? { today ? data.rings : nil }
    private func number(_ value: Double?) -> String { value.map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—" }
    var body: some View {
        VStack(alignment: .leading, spacing: expanded ? 20 : 6) {
            HStack {
                Label("ACTIVITY", systemImage: "figure.run").font(.system(size: 12, weight: .bold))
                Spacer()
                Text(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            HStack(spacing: compact ? 10 : 18) {
                progressTracks
                if compact {
                    VStack(alignment: .leading, spacing: 0) {
                        compactMetric("Steps", value: stepsText, symbol: "figure.walk", color: .teal)
                        compactMetric("Distance", value: distanceText, symbol: "point.topleft.down.to.point.bottomright.curvepath", color: .blue)
                        compactMetric("Heart rate", value: heartRateText, symbol: "heart.fill", color: .pink)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    progressValues
                }
            }
            if !compact {
                HStack(spacing: 10) {
                    metric("STEPS", value: stepsText, symbol: "figure.walk", color: .teal, detail: "Today")
                    metric("DISTANCE", value: distanceText, symbol: "point.topleft.down.to.point.bottomright.curvepath", color: .blue, detail: "Walk + run today")
                    metric("HEART RATE", value: heartRateText, symbol: "heart.fill", color: .pink,
                           detail: data.heartRateDate.map { $0.formatted(.dateTime.month(.abbreviated).day().hour().minute()) } ?? "No reading available")
                }
            }
            if showsActivities {
                VStack(alignment: .leading, spacing: expanded ? 12 : 6) {
                    Text("TODAY’S ACTIVITY").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                    let activities = data.activities(on: date)
                    if activities.isEmpty {
                        Text("No activity available today").font(.system(size: 12)).foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(activities.prefix(expanded ? 8 : 4).enumerated()), id: \.offset) { _, activity in
                            Label(activity.title, systemImage: activity.symbol)
                                .font(.system(size: expanded ? 15 : 12, weight: .medium))
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        let remaining = activities.count - (expanded ? 8 : 4)
                        if remaining > 0 { Text("+\(remaining) more activities").font(.system(size: 9)).foregroundStyle(.secondary) }
                    }
                }
            }
            if compact {
                compactProgressSummary
            } else {
                HStack {
                    Text(data.updated == .distantPast ? "Connect Health in Monthlight" : "Updated \(data.updated.formatted(.dateTime.month(.abbreviated).day().hour().minute()))")
                        .font(.system(size: 8)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "arrow.up.right").font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
        }
        .privacySensitive()
    }
    private var stepsText: String { today ? data.steps?.formatted() ?? "—" : "—" }
    private var distanceText: String { today ? FitnessData.distanceText(data.distanceMeters) : "—" }
    private var heartRateText: String { number(data.heartRate) + (data.heartRate == nil ? "" : " bpm") }
    private var progressTracks: some View {
        let size: CGFloat = expanded ? 150 : 80
        let gap: CGFloat = squareProgress ? (expanded ? 18 : 11) : 14
        return ZStack {
            ring(value: rings?.move, goal: rings?.moveGoal, color: .pink, inset: 0)
            ring(value: rings?.exercise, goal: rings?.exerciseGoal, color: .green, inset: gap)
            ring(value: rings?.stand, goal: rings?.standGoal, color: .cyan, inset: gap * 2)
        }.frame(width: size, height: size)
            .accessibilityHidden(true)
    }
    private var progressValues: some View {
        VStack(alignment: .leading, spacing: expanded ? 14 : 7) {
            progress(rings?.moveUnit == "min" ? "Active minutes" : "Active calories", value: rings?.move, goal: rings?.moveGoal, unit: rings?.moveUnit ?? "kcal", color: .pink)
            progress("Exercise minutes", value: rings?.exercise, goal: rings?.exerciseGoal, unit: "min", color: .green)
            progress("Hours with standing", value: rings?.stand, goal: rings?.standGoal, unit: "hr", color: .cyan)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func ring(value: Double?, goal: Double?, color: Color, inset: CGFloat) -> some View {
        let progress = FitnessPanel.progress(value: value, goal: goal)
        let width: CGFloat = squareProgress && !expanded ? 6 : 10
        let track = ActivityTrack(square: squareProgress)
        return ZStack {
            track.stroke(color.opacity(0.15), lineWidth: width)
            track.trim(from: 0, to: progress).stroke(color.gradient, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
        }.padding(inset + width / 2)
    }

    private func compactMetric(_ title: String, value: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(color).frame(width: 14)
            Text(title).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
            Spacer(minLength: 5)
            Text(compactReading(value)).font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit().layoutPriority(1)
        }.lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityElement(children: .combine)
    }
    private func compactReading(_ value: String) -> AttributedString {
        var result = AttributedString(value)
        if let unit = [" km", " m", " bpm"].first(where: { value.hasSuffix($0) }),
           let range = result.range(of: unit, options: .backwards) {
            result[range].font = .system(size: 18, weight: .medium, design: .rounded)
        }
        return result
    }
    private var compactProgressSummary: some View {
        HStack(spacing: 6) {
            Text("\(number(rings?.move)) \(rings?.moveUnit ?? "kcal")").foregroundStyle(.pink)
            Text("·").foregroundStyle(.secondary)
            Text("\(number(rings?.exercise)) min").foregroundStyle(.green)
            Text("·").foregroundStyle(.secondary)
            Text("\(number(rings?.stand)) hr").foregroundStyle(.cyan)
            Spacer(minLength: 2)
            Text(data.updated == .distantPast ? "Connect Health" : data.updated.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 8)).foregroundStyle(.secondary)
            Image(systemName: "arrow.up.right").foregroundStyle(.secondary)
        }.font(.system(size: 9, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(rings?.moveUnit == "min" ? "Active minutes" : "Active calories"): \(number(rings?.move)) of \(number(rings?.moveGoal)) \(rings?.moveUnit ?? "kcal"). Exercise: \(number(rings?.exercise)) of \(number(rings?.exerciseGoal)) minutes. Standing: \(number(rings?.stand)) of \(number(rings?.standGoal)) hours.")
            .accessibilityHint(data.updated == .distantPast ? "Connect Health in Monthlight" : "Updated \(data.updated.formatted(date: .abbreviated, time: .shortened))")
    }
    static func progress(value: Double?, goal: Double?) -> Double {
        guard let value, let goal, value.isFinite, goal.isFinite, goal > 0 else { return 0 }
        return min(1, max(0, value / goal))
    }
    private func progress(_ name: String, value: Double?, goal: Double?, unit: String, color: Color) -> some View {
        Text("\(number(value)) / \(number(goal)) \(unit)")
            .font(.system(size: expanded ? 16 : 12, weight: .semibold))
            .foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityLabel("\(name): \(number(value)) of \(number(goal)) \(unit)")
    }

    private func metric(_ title: String, value: String, symbol: String, color: Color, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.75)
            Text(value).font(.system(size: expanded ? 24 : 18, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            Text(detail).font(.system(size: 8)).foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(expanded ? 10 : 6)
            .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct ActivityTrack: Shape {
    var square: Bool
    func path(in rect: CGRect) -> Path {
        if square {
            return RoundedRectangle(cornerRadius: min(8, rect.width * 0.18)).path(in: rect)
        }
        return Circle().path(in: rect)
    }
}
