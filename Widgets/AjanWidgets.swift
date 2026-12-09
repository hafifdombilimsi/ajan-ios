import WidgetKit
import SwiftUI
import AppIntents
import AjandaCore

// MARK: - Bugün / Hafta / Ay sağlayıcıları

struct DaysEntry: TimelineEntry {
    let date: Date
    let days: [DaySnapshot]
}

struct DaysProvider: TimelineProvider {
    /// Hangi günler: bugün, bu hafta veya bu ay
    enum Range { case today, week, month }
    let range: Range

    func dates() -> [CivilDate] {
        let today = CivilDate.today()
        switch range {
        case .today: return [today]
        case .week: return today.weekDays
        case .month: return CivilDate.monthGrid(year: today.year, month: today.month)
        }
    }

    func placeholder(in context: Context) -> DaysEntry {
        DaysEntry(date: .now, days: dates().map { DaySnapshot(day: $0, type: .workday, items: Self.sample) })
    }

    func getSnapshot(in context: Context, completion: @escaping (DaysEntry) -> Void) {
        let real = WidgetData.days(dates(), filter: Prefs.focusFilter)
        completion(context.isPreview && real.allSatisfy { $0.items.isEmpty } ? placeholder(in: context)
                   : DaysEntry(date: .now, days: real))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DaysEntry>) -> Void) {
        let entry = DaysEntry(date: .now, days: WidgetData.days(dates(), filter: Prefs.focusFilter))
        completion(Timeline(entries: [entry], policy: .after(WidgetData.nextRefresh())))
    }

    static let sample: [WidgetItem] = [
        WidgetItem(uid: "1", title: "EGM DWDM arıza", time: nil, done: true, orgColor: "#1E5AFF"),
        WidgetItem(uid: "2", title: "BOTAŞ NTP", time: nil, done: false, orgColor: "#E08A00"),
        WidgetItem(uid: "3", title: "Jandarma storage", time: "19:00", done: false, orgColor: "#7A5AF8"),
        WidgetItem(uid: "4", title: "Kars KOM", time: nil, done: false, orgColor: nil),
    ]
}

/// Etiket filtresi ayarlanabilen sağlayıcı (Bugün, Sıradaki, Hafta).
struct FilteredDaysProvider: AppIntentTimelineProvider {
    let range: DaysProvider.Range

    func placeholder(in context: Context) -> DaysEntry {
        DaysProvider(range: range).placeholder(in: context)
    }

    func snapshot(for configuration: WidgetFilterIntent, in context: Context) async -> DaysEntry {
        let real = WidgetData.days(DaysProvider(range: range).dates(), filter: WidgetData.filter(tagUID: configuration.tag?.id))
        return context.isPreview && real.allSatisfy({ $0.items.isEmpty }) ? placeholder(in: context) : DaysEntry(date: .now, days: real)
    }

    func timeline(for configuration: WidgetFilterIntent, in context: Context) async -> Timeline<DaysEntry> {
        let days = WidgetData.days(DaysProvider(range: range).dates(), filter: WidgetData.filter(tagUID: configuration.tag?.id))
        return Timeline(entries: [DaysEntry(date: .now, days: days)], policy: .after(WidgetData.nextRefresh()))
    }
}

// MARK: - Ortak parçalar

struct CheckRow: View {
    let item: WidgetItem
    var compact = false

    var body: some View {
        Button(intent: ToggleItemIntent(itemUID: item.uid)) {
            HStack(spacing: 6) {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(compact ? .caption : .callout)
                    .foregroundStyle(item.done ? Color.accentColor : .secondary)
                    .widgetAccentable()
                if let t = item.time {
                    Text(t).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                if item.priority > 0, !item.done {
                    Text(String(repeating: "!", count: min(item.priority, 3)))
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(item.priority >= 3 ? Color.red : (item.priority == 2 ? .orange : .yellow))
                }
                Text(item.title)
                    .font(compact ? .caption : .subheadline)
                    .strikethrough(item.done)
                    .foregroundStyle(item.done ? .secondary : .primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let p = item.progress, !compact {
                    Text(p).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                if let c = item.orgColor {
                    Circle().fill(Color(hex: c)).frame(width: 6, height: 6)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

/// Sıradaki takvim etkinliği satırı.
struct NextEventLine: View {
    let snap: DaySnapshot

    var body: some View {
        let now = LocalMoment(date: .now)
        let upcoming = snap.events.first { e in
            guard let m = e.minute else { return false }
            return snap.day != now.day || m >= now.minute - 15
        }
        if let e = upcoming, let m = e.minute {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: e.colorHex)).frame(width: 3, height: 12)
                Text(m.clockText).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Text(e.title).font(.caption2).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
    }
}

struct DayTitle: View {
    let snap: DaySnapshot

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(snap.day.day)")
                .font(.system(.title, design: .rounded).weight(.bold))
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                Text(snap.day.weekday.turkishName.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                Text("\(snap.day.monthName) · H\(snap.day.isoWeek)").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            if let f = snap.filterName {
                Text(f).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
            }
            if snap.total > 0 {
                Text(snap.open == 0 ? "Görev tamam" : "\(snap.open)/\(snap.total)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Doğum günü / fatura / araç satırı.
struct PersonalLine: View {
    let snap: DaySnapshot

    var body: some View {
        if let first = snap.personal.first {
            HStack(spacing: 4) {
                Image(systemName: "gift").font(.caption2).foregroundStyle(.pink)
                Text(first + (snap.personal.count > 1 ? " +\(snap.personal.count - 1)" : ""))
                    .font(.caption2).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - Bugün (orta, büyük)

struct TodayWidgetView: View {
    let entry: DaysEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snap = entry.days[0]
        let limit = family == .systemLarge ? 12 : 4
        let open = snap.items.filter { !$0.done }
        let shown = Array((open + snap.items.filter(\.done)).prefix(limit))
        VStack(alignment: .leading, spacing: family == .systemLarge ? 7 : 4) {
            DayTitle(snap: snap)
            DayBadge(type: snap.type)
            NextEventLine(snap: snap)
            PersonalLine(snap: snap)
            if snap.items.isEmpty {
                Spacer()
                Text("Görev yok, ajan izinde.").font(.callout).foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(shown) { CheckRow(item: $0, compact: family != .systemLarge) }
                Spacer(minLength: 0)
                if snap.items.count > shown.count {
                    Text("+\(snap.items.count - shown.count) görev daha").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .widgetURL(WidgetData.url(snap.day))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TodayWidget", intent: WidgetFilterIntent.self,
                               provider: FilteredDaysProvider(range: .today)) { TodayWidgetView(entry: $0) }
            .configurationDisplayName("Bugün")
            .description("Bugünün tüm görevleri. Dokunarak tamamla.")
            .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: - Sıradaki (küçük)

struct NextWidgetView: View {
    let entry: DaysEntry

    var body: some View {
        let snap = entry.days[0]
        let next = snap.items.filter { !$0.done }.prefix(2)
        VStack(alignment: .leading, spacing: 4) {
            DayTitle(snap: snap)
            Spacer(minLength: 0)
            if next.isEmpty {
                Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(Color.accentColor).widgetAccentable()
                Text(snap.total == 0 ? "Ajan izinde." : "Görev tamam.").font(.caption.weight(.semibold))
                NextEventLine(snap: snap)
            } else {
                ForEach(Array(next)) { CheckRow(item: $0, compact: true) }
                NextEventLine(snap: snap)
            }
            PersonalLine(snap: snap)
        }
        .widgetURL(WidgetData.url(snap.day))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct NextWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "NextWidget", intent: WidgetFilterIntent.self,
                               provider: FilteredDaysProvider(range: .today)) { NextWidgetView(entry: $0) }
            .configurationDisplayName("Sıradaki")
            .description("Sıradaki iş ve kalan görev sayısı.")
            .supportedFamilies([.systemSmall])
    }
}

// MARK: - Hafta (orta, büyük)

struct WeekWidgetView: View {
    let entry: DaysEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let today = CivilDate.today()
        if family == .systemSmall {
            smallBody(today)
        } else {
            wideBody(today)
        }
    }

    private func smallBody(_ today: CivilDate) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("H\(today.isoWeek)").font(.caption.weight(.bold)).widgetAccentable()
                Spacer()
                Text("\(entry.days.reduce(0) { $0 + $1.open }) açık").font(.caption2).foregroundStyle(.secondary)
            }
            ForEach(entry.days, id: \.day) { snap in
                HStack(spacing: 4) {
                    Text(String(snap.day.weekday.turkishName.prefix(3)))
                        .font(.caption2.weight(snap.day == today ? .heavy : .semibold))
                        .foregroundStyle(snap.day == today ? Color.accentColor : (tint(snap) ?? .primary))
                        .frame(width: 26, alignment: .leading)
                    Text("\(snap.day.day)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 16)
                    if snap.isLeave {
                        Text("izin").font(.caption2).foregroundStyle(.green)
                    } else if snap.total > 0 {
                        Text("\(snap.open)/\(snap.total)").font(.caption2.monospacedDigit())
                    }
                    Spacer(minLength: 0)
                    if !snap.personal.isEmpty { Image(systemName: "gift").font(.system(size: 8)).foregroundStyle(.pink) }
                }
            }
        }
        .widgetURL(URL(string: "ajan://week"))
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func wideBody(_ today: CivilDate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Hafta \(today.isoWeek)").font(.headline).widgetAccentable()
                Spacer()
                Text("\(entry.days.reduce(0) { $0 + $1.open }) açık").font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 4) {
                ForEach(entry.days, id: \.day) { snap in
                    Link(destination: WidgetData.url(snap.day)) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(String(snap.day.weekday.turkishName.prefix(3)))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(tint(snap) ?? .secondary)
                            Text("\(snap.day.day)")
                                .font(.callout.weight(snap.day == today ? .heavy : .medium))
                                .foregroundStyle(snap.day == today ? Color.accentColor : .primary)
                            if family == .systemLarge {
                                ForEach(snap.items.prefix(6)) { item in
                                    Text(item.title)
                                        .font(.system(size: 9))
                                        .strikethrough(item.done)
                                        .foregroundStyle(item.done ? .secondary : .primary)
                                        .lineLimit(2)
                                }
                                if snap.items.count > 6 {
                                    Text("+\(snap.items.count - 6)").font(.system(size: 9)).foregroundStyle(.secondary)
                                }
                            } else {
                                Text(snap.total == 0 ? "–" : "\(snap.open)/\(snap.total)")
                                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(4)
                        .background((tint(snap) ?? .clear).opacity(0.12), in: .rect(cornerRadius: 8))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func tint(_ s: DaySnapshot) -> Color? {
        if s.isLeave { return .green }
        return switch s.type {
        case .holiday: .red
        case .halfDayHoliday: .pink
        case .weekend: .teal
        case .workedWeekend: .orange
        case .workday: nil
        }
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WeekWidget", intent: WidgetFilterIntent.self,
                               provider: FilteredDaysProvider(range: .week)) { WeekWidgetView(entry: $0) }
            .configurationDisplayName("Hafta")
            .description("Haftanın 7 günü: görevler, izin ve tatiller. Küçük boyda gün gün açık iş sayısı.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Ay (büyük)

struct MonthWidgetView: View {
    let entry: DaysEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let today = CivilDate.today()
        VStack(spacing: 4) {
            HStack {
                Text("\(today.monthName) \(String(today.year))").font(.headline).widgetAccentable()
                Spacer()
            }
            HStack(spacing: 0) {
                ForEach(["P", "S", "Ç", "P", "C", "C", "P"].indices, id: \.self) { i in
                    Text(["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"][i])
                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { col in
                        let snap = entry.days[row * 7 + col]
                        Link(destination: WidgetData.url(snap.day)) {
                            VStack(spacing: 2) {
                                Text("\(snap.day.day)")
                                    .font(.caption.weight(snap.day == today ? .bold : .regular))
                                    .foregroundStyle(snap.day == today ? Color.white : color(snap))
                                    .frame(width: 22, height: 22)
                                    .background(snap.day == today ? Color.accentColor : (snap.isLeave ? Color.green.opacity(0.25) : .clear), in: Circle())
                                HStack(spacing: 1) {
                                    ForEach(0..<min(snap.open, family == .systemExtraLarge ? 5 : 3), id: \.self) { _ in
                                        Circle().fill(Color.accentColor).frame(width: 4, height: 4)
                                    }
                                    if !snap.personal.isEmpty { Circle().fill(Color.pink).frame(width: 4, height: 4) }
                                    if snap.open == 0 && snap.personal.isEmpty { Circle().fill(.clear).frame(width: 4, height: 4) }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .opacity(snap.day.month == today.month ? 1 : 0.3)
                        }
                    }
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func color(_ s: DaySnapshot) -> Color {
        switch s.type {
        case .holiday: .red
        case .halfDayHoliday: .pink
        case .weekend: .teal
        case .workedWeekend: .orange
        case .workday: .primary
        }
    }
}

struct MonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MonthWidget", provider: DaysProvider(range: .month)) { MonthWidgetView(entry: $0) }
            .configurationDisplayName("Ay")
            .description("Ay takvimi: tatiller, izin günleri (yeşil), görev yoğunluğu ve özel günler (pembe).")
            .supportedFamilies([.systemLarge, .systemExtraLarge])
    }
}

// MARK: - Kilit ekranı

struct LockWidgetView: View {
    let entry: DaysEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let snap = entry.days[0]
        let next = snap.items.first { !$0.done }
        Group {
            switch family {
            case .accessoryCircular:
                Gauge(value: Double(snap.total - snap.open), in: 0...Double(max(snap.total, 1))) {
                    Image(systemName: "checkmark")
                } currentValueLabel: {
                    Text("\(snap.open)")
                }
                .gaugeStyle(.accessoryCircularCapacity)
            case .accessoryInline:
                Text(next.map { "Sıradaki: \($0.title)" } ?? "Görev tamam")
            default:
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(snap.day.weekday.turkishName) · \(snap.open) açık").font(.headline).widgetAccentable()
                    if let next {
                        Text(next.title).lineLimit(1)
                    }
                    if let second = snap.items.filter({ !$0.done }).dropFirst().first {
                        Text(second.title).lineLimit(1).foregroundStyle(.secondary)
                    }
                    if next == nil { Text("Ajan izinde.") }
                }
            }
        }
        .widgetURL(WidgetData.url(snap.day))
        .containerBackground(.clear, for: .widget)
    }
}

struct LockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LockWidget", provider: DaysProvider(range: .today)) { LockWidgetView(entry: $0) }
            .configurationDisplayName("Kilit ekranı")
            .description("Kalan görevler ve sıradaki iş.")
            .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

// MARK: - Yaklaşan özel günler ve izin

struct InfoEntry: TimelineEntry {
    let date: Date
    let holidays: [Holiday]
    let leave: LeaveSummary?
    var bridge: BridgeSuggestion?
    var personal: [PersonalEvent] = []
}

struct InfoProvider: TimelineProvider {
    func placeholder(in context: Context) -> InfoEntry { InfoEntry(date: .now, holidays: [], leave: nil) }
    func getSnapshot(in context: Context, completion: @escaping (InfoEntry) -> Void) { completion(load()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<InfoEntry>) -> Void) {
        completion(Timeline(entries: [load()], policy: .after(WidgetData.nextRefresh())))
    }
    private func load() -> InfoEntry {
        InfoEntry(date: .now, holidays: WidgetData.upcoming(limit: 3), leave: WidgetData.leaveSummary(),
                  bridge: WidgetData.nextBridge(), personal: WidgetData.personalUpcoming(limit: 3))
    }
}

struct UpcomingWidgetView: View {
    let entry: InfoEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Yaklaşan", systemImage: "sparkles").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            let rows = merged.prefix(family == .systemSmall ? 2 : 3)
            ForEach(rows, id: \.id) { r in
                VStack(alignment: .leading, spacing: 0) {
                    Text(r.title).font(.caption.weight(.semibold)).lineLimit(2)
                        .foregroundStyle(r.personal ? Color.pink : .primary)
                    let n = CivilDate.today().days(to: r.day)
                    Text(n == 0 ? "bugün" : "\(n) gün sonra · \(r.day.day) \(r.day.monthName)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

extension UpcomingWidgetView {
    struct Row { var id: String; var title: String; var day: CivilDate; var personal: Bool }
    var merged: [Row] {
        (entry.holidays.map { Row(id: "h-\($0.id)", title: $0.name, day: $0.date, personal: false) }
         + entry.personal.map { Row(id: $0.id, title: $0.title, day: $0.day, personal: true) })
            .sorted { $0.day < $1.day }
    }
}

struct UpcomingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "UpcomingWidget", provider: InfoProvider()) { UpcomingWidgetView(entry: $0) }
            .configurationDisplayName("Yaklaşan")
            .description("Sıradaki tatil ve bayramlar, doğum günleri, fatura ve araç tarihleri.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct LeaveWidgetView: View {
    let entry: InfoEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("İzin", systemImage: "beach.umbrella").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if let l = entry.leave {
                Text(l.balance.formatted(.number.precision(.fractionLength(0...1))))
                    .font(.system(size: 40, weight: .bold, design: .rounded)).widgetAccentable()
                Text("gün kaldı").font(.caption).foregroundStyle(.secondary)
                if l.planned > 0 {
                    Text("\(l.planned.formatted(.number.precision(.fractionLength(0...1)))) gün planlı").font(.caption2)
                }
                if let b = entry.bridge {
                    Text("Köprü: \(b.leaveStart.shortTurkish), \(b.headline)")
                        .font(.caption2).foregroundStyle(.green).lineLimit(2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(URL(string: "ajan://leave"))
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct LeaveWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LeaveWidget", provider: InfoProvider()) { LeaveWidgetView(entry: $0) }
            .configurationDisplayName("İzin durumu")
            .description("Kalan ve planlanan izin günleri.")
            .supportedFamilies([.systemSmall])
    }
}

// MARK: - Kontrol Merkezi

struct QuickAddControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.hafifdombilimsi.ajan.quickadd") {
            ControlWidgetButton(action: OpenQuickAddIntent()) {
                Label("Görev ekle", systemImage: "plus.circle")
            }
        }
        .displayName("Ajan: görev ekle")
        .description("Ajan'ı hızlı ekleme ile açar.")
    }
}

/// Uygulamayı açmadan görev ekler: sistem "Ne ekleyeyim?" diye sorar.
struct AddTaskControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.hafifdombilimsi.ajan.addtask") {
            ControlWidgetButton(action: AddTaskIntent()) {
                Label("Görev ekle (sor)", systemImage: "text.badge.plus")
            }
        }
        .displayName("Ajan: hızlı görev")
        .description("Uygulamayı açmadan görev ekler. \"yarın 9:00 toplantı\" gibi yazabilirsin.")
    }
}

struct StaticEntry: TimelineEntry { let date: Date }

struct StaticProvider: TimelineProvider {
    func placeholder(in context: Context) -> StaticEntry { StaticEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (StaticEntry) -> Void) { completion(StaticEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StaticEntry>) -> Void) {
        completion(Timeline(entries: [StaticEntry(date: .now)], policy: .never))
    }
}

/// Kilit ekranında tek dokunuşla hızlı ekleme.
struct QuickAddLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "QuickAddLockWidget", provider: StaticProvider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "plus").font(.title2.weight(.semibold)).widgetAccentable()
            }
            .widgetURL(URL(string: "ajan://add"))
            .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Hızlı ekle")
        .description("Ajan'ı hızlı ekleme alanıyla açar.")
        .supportedFamilies([.accessoryCircular])
    }
}

// MARK: - Paket

@main
struct AjanWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        NextWidget()
        WeekWidget()
        MonthWidget()
        LockWidget()
        UpcomingWidget()
        LeaveWidget()
        QuickAddControl()
        AddTaskControl()
        QuickAddLockWidget()
    }
}
