import SwiftUI
import SwiftData
import AjandaCore

/// Hafta sekmesi. Dikeyde günler alt alta; telefon yan çevrilince ajandadaki gibi 7 sütun.
struct WeekScreen: View {
    @Environment(Navigator.self) private var nav
    @Environment(\.modelContext) private var context
    @Query private var worked: [WorkedWeekend]
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""
    @State private var weekStart: CivilDate = CivilDate.today().startOfWeek
    @State private var shared: SharedFile?
    @State private var exportError: String?

    var body: some View {
        NavigationStack {
            WeekContent(weekStart: weekStart)
                .id(weekStart)
                .navigationTitle("Hafta \(weekStart.isoWeek)")
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("Önceki hafta", systemImage: "chevron.left") { weekStart = weekStart.adding(days: -7) }
                        Button("Sonraki hafta", systemImage: "chevron.right") { weekStart = weekStart.adding(days: 7) }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if weekStart != CivilDate.today().startOfWeek {
                            Button("Bu hafta") { weekStart = CivilDate.today().startOfWeek }
                        }
                        Button("PDF olarak paylaş", systemImage: "square.and.arrow.up", action: exportPDF)
                    }
                }
                .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
                .alert("PDF oluşturulamadı", isPresented: Binding { exportError != nil } set: { if !$0 { exportError = nil } }) {
                    Button("Tamam", role: .cancel) {}
                } message: {
                    Text(exportError ?? "")
                }
        }
    }
}

extension WeekScreen {
    private func exportPDF() {
        do {
            let cal = makeWorkCalendar(disabledCategories: disabledCategories, workedWeekends: worked)
            shared = SharedFile(url: try WeekPDF.make(weekStart: weekStart, context: context, calendar: cal))
        } catch {
            exportError = error.localizedDescription
        }
    }
}

struct WeekContent: View {
    let weekStart: CivilDate
    @Environment(Navigator.self) private var nav
    @Environment(\.verticalSizeClass) private var vSize
    @Query private var items: [AgendaItem]
    @Query private var orgs: [OrgEntry]
    @Query private var worked: [WorkedWeekend]
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""

    init(weekStart: CivilDate) {
        self.weekStart = weekStart
        let isos = weekStart.weekDays.map(\.iso)
        _items = Query(filter: #Predicate<AgendaItem> { isos.contains($0.dayISO) }, sort: [SortDescriptor(\.order)])
    }

    private var days: [CivilDate] { weekStart.weekDays }
    private var calendar: WorkCalendar { makeWorkCalendar(disabledCategories: disabledCategories, workedWeekends: worked) }

    private func items(on day: CivilDate) -> [AgendaItem] {
        items.filter { $0.dayISO == day.iso }
            .sorted { ($0.minuteOfDay ?? Int.max, $0.order) < ($1.minuteOfDay ?? Int.max, $1.order) }
    }

    var body: some View {
        if vSize == .compact {
            columns
        } else {
            list
        }
    }

    /// Dikey: gün blokları
    private var list: some View {
        List {
            Text("\(days[0].day) \(days[0].monthName) – \(days[6].day) \(days[6].monthName) \(days[6].year)")
                .font(.subheadline).foregroundStyle(.secondary)
                .listRowBackground(Color.clear)
            ForEach(days, id: \.self) { day in
                Section {
                    let list = items(on: day)
                    if list.isEmpty {
                        Text("—").foregroundStyle(.tertiary)
                    }
                    ForEach(list) { item in
                        CompactItemRow(item: item, orgs: orgs)
                    }
                } header: {
                    Button { nav.open(day) } label: {
                        HStack {
                            Text("\(day.weekday.turkishName) \(day.day)")
                                .font(.headline)
                                .foregroundStyle(day == .today() ? Color.accentColor : .primary)
                            DayBadge(type: calendar.dayType(of: day))
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .textCase(nil)
                }
                .listRowBackground(calendar.isWeekend(day) ? Color.teal.opacity(0.08) : nil)
            }
        }
    }

    /// Yatay: 7 sütun, fiziksel ajandanın açık sayfası gibi
    private var columns: some View {
        ScrollView(.vertical) {
            HStack(alignment: .top, spacing: 6) {
                ForEach(days, id: \.self) { day in
                    VStack(alignment: .leading, spacing: 4) {
                        Button { nav.open(day) } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(String(day.weekday.turkishName.prefix(3)).uppercased())
                                    .font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                                Text("\(day.day)").font(.title3.weight(.semibold))
                                    .foregroundStyle(day == .today() ? Color.accentColor : .primary)
                            }
                        }
                        .buttonStyle(.plain)
                        Divider()
                        ForEach(items(on: day)) { item in
                            HStack(alignment: .top, spacing: 3) {
                                Image(systemName: item.status == .done ? "checkmark" : "circle")
                                    .font(.system(size: 8, weight: .bold)).padding(.top, 4)
                                Text(item.title)
                                    .font(.caption2)
                                    .strikethrough(item.status == .cancelled || item.status == .moved)
                                    .lineLimit(3)
                            }
                            .foregroundStyle(item.status == .open ? .primary : .secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .padding(6)
                    .background(calendar.isWeekend(day) ? Color.teal.opacity(0.08) : Color.clear,
                                in: .rect(cornerRadius: 10))
                }
            }
            .padding(.horizontal, 8)
        }
    }
}

struct CompactItemRow: View {
    @Bindable var item: AgendaItem
    let orgs: [OrgEntry]

    var body: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.snappy) { item.status = item.status == .done ? .open : .done }
            } label: {
                Image(systemName: item.status == .done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(item.status == .done ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            if let t = item.timeText { Text(t).font(.caption).monospacedDigit().foregroundStyle(.secondary) }
            Text(item.title)
                .strikethrough(item.status == .cancelled || item.status == .moved)
                .foregroundStyle(item.status == .open ? .primary : .secondary)
            Spacer(minLength: 0)
            if let org = orgs.first(where: { $0.shortName == item.orgShortName }) {
                Circle().fill(Color(hex: org.colorHex)).frame(width: 8, height: 8)
            }
        }
    }
}
