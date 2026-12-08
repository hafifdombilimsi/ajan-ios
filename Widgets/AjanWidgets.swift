import WidgetKit
import SwiftUI
import AjandaCore

struct TodayEntry: TimelineEntry {
    let date: Date
    let day: CivilDate
    let dayType: DayType
}

struct TodayProvider: TimelineProvider {
    private let calendar = WorkCalendar()

    func entry(for date: Date) -> TodayEntry {
        let day = CivilDate(date: date)
        return TodayEntry(date: date, day: day, dayType: calendar.dayType(of: day))
    }

    func placeholder(in context: Context) -> TodayEntry { entry(for: .now) }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(entry(for: .now))
    }

    /// Gece yarısı yenilenir.
    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date.now
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        completion(Timeline(entries: [entry(for: now), entry(for: midnight)], policy: .after(midnight)))
    }
}

struct TodayWidgetView: View {
    let entry: TodayEntry
    @Environment(\.widgetRenderingMode) private var renderingMode

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.day.weekday.turkishName.uppercased())
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
                .widgetAccentable()
            Text("\(entry.day.day)")
                .font(.system(size: 40, weight: .bold, design: .rounded))
            DayBadge(type: entry.dayType)
            Spacer(minLength: 0)
            Text("Görev yok, ajan izinde.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayWidget", provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("Bugün")
        .description("Günün tarihi, gün tipi ve görevleri.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct AjanWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
    }
}
