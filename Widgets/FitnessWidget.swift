import SwiftUI
import WidgetKit

struct FitnessEntry: TimelineEntry {
    var date: Date
    var data: FitnessData
}
struct FitnessProvider: TimelineProvider {
    func placeholder(in context: Context) -> FitnessEntry { FitnessEntry(date: .now, data: FitnessData()) }
    func getSnapshot(in context: Context, completion: @escaping (FitnessEntry) -> Void) {
        completion(FitnessEntry(date: .now, data: FitnessData.read()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FitnessEntry>) -> Void) {
        let now = Date.now, data = FitnessData.read()
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
        completion(Timeline(entries: [FitnessEntry(date: now, data: data), FitnessEntry(date: midnight, data: data)], policy: .after(now.addingTimeInterval(3600))))
    }
}
struct FitnessWidgetView: View {
    let entry: FitnessEntry
    @Environment(\.widgetFamily) private var family
    private var compact: Bool { family == .systemMedium }
    var body: some View {
        FitnessPanel(data: entry.data, date: entry.date, expanded: !compact,
                     compact: compact, showsActivities: false)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(URL(string: "monthlight://fitness-sharing")!)
    }
}
struct FitnessWidget: Widget {
    private var families: [WidgetFamily] {
        if #available(iOS 27.0, *) { return [.systemMedium, .systemLarge, .systemExtraLargePortrait, .systemExtraLarge] }
        return [.systemMedium, .systemLarge, .systemExtraLarge]
    }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MonthlightFitness", provider: FitnessProvider()) { FitnessWidgetView(entry: $0) }
            .configurationDisplayName("Fitness dashboard")
            .description("Activity rings, steps, walking distance and your latest heart rate.")
            .supportedFamilies(families)
    }
}
@main struct MonthlightWidgets: WidgetBundle {
    var body: some Widget { MonthWidget(); FitnessWidget() }
}
