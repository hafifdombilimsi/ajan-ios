import SwiftUI
import SwiftData
import Charts
import AjandaCore

/// Özet sekmesi: tamamlanan işler, kurum dağılımı, seri, yıl görünümü. Ayarlar buradan açılır.
struct SummaryScreen: View {
    enum Range: String, CaseIterable, Identifiable {
        case week = "Hafta", month = "Ay", year = "Yıl"
        var id: String { rawValue }
    }

    @Environment(Navigator.self) private var nav
    @Query private var items: [AgendaItem]
    @Query private var orgs: [OrgEntry]
    @Query private var habits: [Habit]
    @Query private var checks: [HabitCheck]
    @State private var range: Range = .month
    @State private var showSettings = false
    @State private var reviewing = false

    private var today: CivilDate { .today() }

    private var rangeStart: CivilDate {
        switch range {
        case .week: today.startOfWeek
        case .month: CivilDate(today.year, today.month, 1)
        case .year: CivilDate(today.year, 1, 1)
        }
    }

    private var rangeItems: [AgendaItem] {
        let from = rangeStart.iso, to = today.iso
        return items.filter { $0.dayISO >= from && $0.dayISO <= to }
    }

    private var doneCount: Int { rangeItems.filter { $0.status == .done }.count }
    private var openCount: Int { rangeItems.filter { $0.status == .open }.count }
    private var movedCount: Int { rangeItems.filter { $0.status == .moved }.count }

    /// Bugüne kadar art arda en az bir iş bitirilen gün sayısı (bugün henüz boşsa dünden sayar).
    private var streak: Int {
        let doneDays = Set(items.filter { $0.status == .done }.map(\.dayISO))
        var day = doneDays.contains(today.iso) ? today : today.adding(days: -1)
        var n = 0
        while doneDays.contains(day.iso) {
            n += 1
            day = day.adding(days: -1)
        }
        return n
    }

    struct Bucket: Identifiable {
        let id: String
        let label: String
        let count: Int
    }

    private var chartBuckets: [Bucket] {
        let done = rangeItems.filter { $0.status == .done }
        switch range {
        case .week:
            return today.startOfWeek.weekDays.map { d in
                Bucket(id: d.iso, label: String(d.weekday.turkishName.prefix(3)),
                       count: done.filter { $0.dayISO == d.iso }.count)
            }
        case .month:
            let start = rangeStart
            return start.through(today).map { d in
                Bucket(id: d.iso, label: "\(d.day)", count: done.filter { $0.dayISO == d.iso }.count)
            }
        case .year:
            return (1...12).map { m in
                let prefix = String(format: "%04d-%02d", today.year, m)
                return Bucket(id: prefix, label: String(CivilDate.turkishMonths[m - 1].prefix(3)),
                              count: done.filter { $0.dayISO.hasPrefix(prefix) }.count)
            }
        }
    }

    private var orgBuckets: [Bucket] {
        Dictionary(grouping: rangeItems.compactMap(\.orgShortName), by: { $0 })
            .map { Bucket(id: $0.key, label: $0.key, count: $0.value.count) }
            .sorted { $0.count > $1.count }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Aralık", selection: $range) {
                        ForEach(Range.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 12) {
                        StatTile(value: "\(doneCount)", label: "Biten", symbol: "checkmark.circle.fill", tint: .green)
                        StatTile(value: "\(openCount)", label: "Açık", symbol: "circle", tint: .orange)
                        StatTile(value: "\(streak)", label: "Gün seri", symbol: "flame.fill", tint: .red)
                    }

                    card("Tamamlanan işler") {
                        Chart(chartBuckets) { b in
                            BarMark(x: .value("Gün", b.label), y: .value("Biten", b.count))
                                .foregroundStyle(Color.accentColor.gradient)
                                .cornerRadius(4)
                        }
                        .chartXAxis {
                            AxisMarks { _ in AxisValueLabel().font(.caption2) }
                        }
                        .frame(height: 180)
                        if rangeItems.isEmpty {
                            Text("Bu aralıkta kayıt yok.").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            let total = max(rangeItems.count, 1)
                            Text("Tamamlama oranı %\(Int((Double(doneCount) / Double(total) * 100).rounded())) · \(movedCount) iş ertelendi")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }

                    if !orgBuckets.isEmpty {
                        card("Kurumlara göre") {
                            Chart(orgBuckets) { b in
                                BarMark(x: .value("İş", b.count), y: .value("Kurum", b.label))
                                    .foregroundStyle(color(for: b.label))
                                    .cornerRadius(4)
                                    .annotation(position: .trailing) {
                                        Text("\(b.count)").font(.caption2).foregroundStyle(.secondary)
                                    }
                            }
                            .frame(height: CGFloat(orgBuckets.count) * 30 + 20)
                            NavigationLink { OrgReportView(from: rangeStart, through: today) } label: {
                                Label("Kurum raporu (PDF)", systemImage: "chart.bar.doc.horizontal").font(.subheadline)
                            }
                        }
                    }

                    if !habits.isEmpty {
                        card("Alışkanlıklar (son 30 gün)") {
                            ForEach(habits.sorted { $0.order < $1.order }) { h in
                                HabitStrip(habit: h, checks: checks, today: today)
                            }
                        }
                    }

                    card("Araçlar") {
                        toolRow("Haftayı gözden geçir", "calendar.badge.checkmark") { reviewing = true }
                        toolLink("Cevap bekleyenler", "hourglass") { WaitingScreen() }
                        toolLink("Yıl özeti (PDF)", "calendar.badge.clock") { YearSummaryView() }
                        toolLink("Faaliyet raporu", "doc.text.magnifyingglass") { ActivityReportView() }
                        toolLink("Masraflar ve harcırah", "turkishlirasign.circle") { ExpensesScreen() }
                        toolLink("Mesai kayıtları", "clock.badge.checkmark") { OvertimeListView() }
                        toolLink("Yıllık izin planı", "calendar") { YearPlanScreen() }
                        toolLink("Kişisel: özel günler, faturalar, araç", "person.crop.circle") { PersonalScreen() }
                        toolLink("Kurum dosyaları", "building.2") { OrgsScreen() }
                    }

                    card("\(today.year) yılı") {
                        YearGrid(year: today.year, items: items) { nav.open($0) }
                    }
                }
                .padding()
            }
            .navigationTitle("Özet")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Ayarlar", systemImage: "gearshape") { showSettings = true }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsScreen() }
            .sheet(isPresented: $reviewing) { WeeklyReviewSheet() }
            .navigationDestination(isPresented: Binding { nav.summaryDestination != nil } set: { if !$0 { nav.summaryDestination = nil } }) {
                switch nav.summaryDestination {
                case .report: ActivityReportView()
                case .personal: PersonalScreen()
                case .expenses: ExpensesScreen()
                case .orgs: OrgsScreen()
                case .waiting: WaitingScreen()
                case .year: YearSummaryView()
                case .none: EmptyView()
                }
            }
        }
    }

    private func toolRow(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }

    private func toolLink<D: View>(_ title: String, _ symbol: String, @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink {
            destination()
        } label: {
            HStack {
                Label(title, systemImage: symbol)
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
    }

    private func color(for short: String) -> Color {
        orgs.first { $0.shortName == short }.map { Color(hex: $0.colorHex) } ?? .accentColor
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

struct StatTile: View {
    let value: String
    let label: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(value).font(.title.weight(.bold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}

struct HabitStrip: View {
    let habit: Habit
    let checks: [HabitCheck]
    let today: CivilDate

    var body: some View {
        let done = Set(checks.filter { $0.habitUID == habit.uid }.map(\.dayISO))
        let days = today.adding(days: -29).through(today)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(habit.name, systemImage: habit.symbol)
                    .font(.subheadline)
                Spacer()
                Text("\(days.filter { done.contains($0.iso) }.count)/30")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            HStack(spacing: 2) {
                ForEach(days, id: \.self) { d in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(done.contains(d.iso) ? Color(hex: habit.colorHex) : Color.secondary.opacity(0.15))
                        .frame(height: 12)
                }
            }
        }
    }
}

/// 12 ayın minik ısı haritası: her kare bir gün, koyuluk o gün biten iş sayısı.
struct YearGrid: View {
    let year: Int
    let items: [AgendaItem]
    let onTap: (CivilDate) -> Void

    var body: some View {
        let prefix = String(format: "%04d-", year)
        let counts = Dictionary(grouping: items.filter { $0.status == .done && $0.dayISO.hasPrefix(prefix) }, by: \.dayISO)
            .mapValues(\.count)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
            ForEach(1...12, id: \.self) { m in
                let first = CivilDate(year, m, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(first.monthName).font(.caption2.weight(.semibold))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1.5), count: 7), spacing: 1.5) {
                        ForEach(CivilDate.monthGrid(year: year, month: m), id: \.self) { day in
                            if day.month == m {
                                let c = counts[day.iso] ?? 0
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(c == 0 ? Color.secondary.opacity(0.12) : Color.accentColor.opacity(min(0.3 + Double(c) * 0.2, 1)))
                                    .overlay {
                                        if day == .today() {
                                            RoundedRectangle(cornerRadius: 1.5).stroke(Color.primary, lineWidth: 1)
                                        }
                                    }
                                    .aspectRatio(1, contentMode: .fit)
                                    .onTapGesture { onTap(day) }
                            } else {
                                Color.clear.aspectRatio(1, contentMode: .fit)
                            }
                        }
                    }
                }
            }
        }
    }
}
