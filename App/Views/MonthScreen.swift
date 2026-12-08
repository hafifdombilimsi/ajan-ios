import SwiftUI
import SwiftData
import EventKit
import AjandaCore

struct MonthScreen: View {
    @State private var month: CivilDate = CivilDate.today().addingMonths(0)

    var body: some View {
        NavigationStack {
            ScrollView {
                MonthGrid(month: month)
                    .id(month)
                    .padding(.horizontal, 12)
                UpcomingDays(from: .today())
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            .navigationTitle("\(month.monthName) \(String(month.year))")
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button("Önceki ay", systemImage: "chevron.left") { month = month.addingMonths(-1) }
                    Button("Sonraki ay", systemImage: "chevron.right") { month = month.addingMonths(1) }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if month != CivilDate.today().addingMonths(0) {
                        Button("Bu ay") { month = CivilDate.today().addingMonths(0) }
                    }
                }
            }
        }
    }
}

struct MonthGrid: View {
    let month: CivilDate
    @Environment(Navigator.self) private var nav
    @Query private var items: [AgendaItem]
    @Query private var leaves: [LeaveEntry]
    @Query private var worked: [WorkedWeekend]
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""
    @AppStorage(SettingsKey.tagFilter, store: AppGroup.defaults) private var tagFilter = ""
    @AppStorage(SettingsKey.focusActive, store: AppGroup.defaults) private var focusActive = false
    @AppStorage(SettingsKey.calendarEnabled, store: AppGroup.defaults) private var calendarEnabled = false
    @Query(sort: [SortDescriptor(\TagEntry.order)]) private var tags: [TagEntry]

    private let grid: [CivilDate]

    init(month: CivilDate) {
        self.month = month
        let grid = CivilDate.monthGrid(year: month.year, month: month.month)
        self.grid = grid
        let isos = grid.map(\.iso)
        _items = Query(filter: #Predicate<AgendaItem> { isos.contains($0.dayISO) })
    }

    private var calendar: WorkCalendar { makeWorkCalendar(disabledCategories: disabledCategories, workedWeekends: worked) }
    private let headers = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]

    private func isOnLeave(_ day: CivilDate) -> Bool {
        leaves.contains { day >= $0.start && day <= $0.end }
    }

    var body: some View {
        let filter: TagFilter? = !tagFilter.isEmpty ? TagFilter(tagUIDs: [tagFilter]) : (focusActive ? Prefs.focusFilter : nil)
        let counts = Dictionary(grouping: items.filter { ($0.status == .open || $0.status == .done) && (filter?.allows($0) ?? true) },
                                by: \.dayISO)
        let eventDays: Set<String> = calendarEnabled
            ? Set(CalendarStore.shared.events(from: grid[0], through: grid[41]).map { LocalMoment(date: $0.startDate).day.iso })
            : []
        VStack(spacing: 6) {
            if !tags.isEmpty {
                TagFilterBar(tags: tags, selection: $tagFilter).padding(.bottom, 4)
            }
            HStack {
                Text("H").frame(width: 22).foregroundStyle(.tertiary)
                ForEach(headers, id: \.self) { Text($0).frame(maxWidth: .infinity) }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)

            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 4) {
                    Text("\(grid[row * 7].isoWeek)")
                        .font(.caption2).foregroundStyle(.tertiary).frame(width: 22)
                    ForEach(0..<7, id: \.self) { col in
                        let day = grid[row * 7 + col]
                        DayCell(day: day,
                                inMonth: day.month == month.month,
                                type: calendar.dayType(of: day),
                                onLeave: isOnLeave(day),
                                open: counts[day.iso]?.filter { $0.status == .open }.count ?? 0,
                                total: counts[day.iso]?.count ?? 0,
                                hasEvent: eventDays.contains(day.iso))
                            .onTapGesture { nav.open(day) }
                    }
                }
            }
            Legend().padding(.top, 6)
        }
    }
}

struct DayCell: View {
    let day: CivilDate
    let inMonth: Bool
    let type: DayType
    let onLeave: Bool
    let open: Int
    let total: Int
    var hasEvent = false

    private var tint: Color? {
        if onLeave { return .purple }
        switch type {
        case .holiday: return .red
        case .halfDayHoliday: return .pink
        case .weekend: return .teal
        case .workedWeekend: return .orange
        case .workday: return nil
        }
    }

    var body: some View {
        VStack(spacing: 3) {
            Text("\(day.day)")
                .font(.callout.weight(day == .today() ? .bold : .regular))
                .foregroundStyle(day == .today() ? Color.white : (tint ?? .primary))
                .frame(width: 30, height: 30)
                .background(day == .today() ? Color.accentColor : .clear, in: Circle())
            HStack(spacing: 2) {
                if hasEvent {
                    RoundedRectangle(cornerRadius: 1).fill(Color.orange).frame(width: 6, height: 4)
                }
                ForEach(0..<min(total, 4), id: \.self) { i in
                    Circle()
                        .fill(i < open ? Color.accentColor : Color.secondary.opacity(0.4))
                        .frame(width: 4, height: 4)
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .background((tint ?? .clear).opacity(0.10), in: .rect(cornerRadius: 10))
        .opacity(inMonth ? 1 : 0.35)
        .contentShape(.rect)
    }
}

struct Legend: View {
    var body: some View {
        HStack(spacing: 12) {
            item(.red, "Tatil")
            item(.pink, "Yarım gün")
            item(.teal, "Hafta sonu")
            item(.purple, "İzin")
            item(.orange, "Çalışılan")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func item(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { Circle().fill(c).frame(width: 7, height: 7); Text(t) }
    }
}

/// Ay ekranının altında: yaklaşan tatil ve özel günler.
struct UpcomingDays: View {
    let from: CivilDate
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""

    var body: some View {
        let engine = makeWorkCalendar(disabledCategories: disabledCategories, workedWeekends: []).holidays
        VStack(alignment: .leading, spacing: 10) {
            Text("Yaklaşan özel günler").font(.headline)
            ForEach(engine.upcoming(after: from, limit: 6)) { h in
                HStack {
                    VStack(alignment: .leading) {
                        Text(h.name + (h.isEstimated ? " (tahmini)" : ""))
                        Text("\(h.date.day) \(h.date.monthName) \(h.date.weekday.turkishName)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    let n = CivilDate.today().days(to: h.date)
                    Text(n == 0 ? "bugün" : "\(n) gün").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                Divider()
            }
        }
        .padding()
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }
}
