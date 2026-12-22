import SwiftUI
import SwiftData
import AjandaCore

// MARK: - Cevap bekleyenler

/// Karşı taraftan dönüş beklenen işler, en uzun bekleyen üstte.
struct WaitingScreen: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<AgendaItem> { $0.statusRaw == "waiting" }, sort: [SortDescriptor(\AgendaItem.waitingSinceISO)])
    private var items: [AgendaItem]
    @AppStorage(SettingsKey.waitingDays, store: AppGroup.defaults) private var days = 3
    @State private var openItem: AgendaItem?

    var body: some View {
        List {
            Section {
                if items.isEmpty {
                    Text("Cevap beklediğin iş yok.").foregroundStyle(.secondary)
                }
                ForEach(items) { item in
                    row(item)
                }
            } footer: {
                Text("Bir görevi buraya almak için gün ekranında sağa kaydır ya da görev ayrıntısında “Cevap bekliyorum”u aç.")
            }
            Section {
                Stepper("\(days) günde bir hatırlat", value: $days, in: 1...30)
                    .onChange(of: days) { NotificationScheduler.scheduleRebuild() }
            } footer: {
                Text("Cevap gelmedikçe hatırlatma tekrarlanır. Hafta sonu ve tatile denk gelen hatırlatma sonraki iş gününe kayar.")
            }
        }
        .navigationTitle("Cevap bekleyenler")
        .sheet(item: $openItem) { TaskDetailSheet(item: $0) }
    }

    private func row(_ item: AgendaItem) -> some View {
        let today = CivilDate.today()
        let overdue = WaitingPlanner.isOverdue(since: item.waitingSince, every: days, today: today)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { openItem = item } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).foregroundStyle(.primary).lineLimit(3)
                        Text([item.orgShortName ?? "", item.contactName,
                              WaitingPlanner.durationText(since: item.waitingSince, today: today)]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(overdue ? Color.orange : .secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                ContactButtons(phone: item.contactPhone, email: item.contactEmail)
            }
            HStack {
                Button("Cevap geldi", systemImage: "envelope.open") { WaitingActions.answered(item, context: context) }
                Button("Bitti", systemImage: "checkmark") { WaitingActions.finish(item, context: context) }
            }
            .buttonStyle(.bordered).controlSize(.small)
        }
    }
}

@MainActor
enum WaitingActions {
    static func start(_ item: AgendaItem, context: ModelContext) {
        item.status = .waiting
        saved(context)
    }

    static func answered(_ item: AgendaItem, context: ModelContext) {
        AgendaOps.answerArrived(item)
        saved(context)
    }

    static func finish(_ item: AgendaItem, context: ModelContext) {
        item.status = .done
        saved(context)
    }

    private static func saved(_ context: ModelContext) {
        try? context.save()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
    }
}

/// Bugün sayfasındaki tek satırlık geçiş.
struct WaitingLinkRow: View {
    let items: [AgendaItem]

    var body: some View {
        let today = CivilDate.today()
        let overdue = items.filter { WaitingPlanner.isOverdue(since: $0.waitingSince, every: Prefs.waitingDays, today: today) }.count
        NavigationLink { WaitingScreen() } label: {
            HStack {
                Label("\(items.count) iş cevap bekliyor", systemImage: "hourglass")
                Spacer()
                if overdue > 0 { Text("\(overdue) geciken").font(.caption).foregroundStyle(.orange) }
            }
        }
    }
}

// MARK: - Garanti ve bakım bitişleri

/// "Garanti 12 Mart 2027" satırı; süresi dolan kırmızı, 30 günden az kalan turuncu.
struct AssetExpiryLabels: View {
    let asset: OrgAsset

    var body: some View {
        let today = CivilDate.today()
        ForEach(asset.expiries, id: \.kind) { e in
            let left = today.days(to: e.day)
            Text(left < 0 ? "\(e.kind.title) bitti (\(e.day.dotted))" : "\(e.kind.title) bitişi \(e.day.dotted)")
                .font(.caption)
                .foregroundStyle(left < 0 ? Color.red : (left <= 30 ? .orange : .secondary))
        }
    }
}

/// Düzenleyicide açılıp kapanabilen bitiş tarihi.
struct OptionalDateRow: View {
    let title: String
    @Binding var date: Date?

    var body: some View {
        Toggle(title, isOn: Binding { date != nil } set: { on in
            date = on ? CivilDate.today().addingMonthsClamped(12).noonDate : nil
        })
        if date != nil {
            DatePicker("Bitiş", selection: Binding { date ?? Date() } set: { date = $0 }, displayedComponents: .date)
        }
    }
}

// MARK: - Yıl özeti

struct YearSummaryView: View {
    @Query private var items: [AgendaItem]
    @Query private var logs: [WorkLog]
    @Query private var overtime: [OvertimeEntry]
    @Query private var leaves: [LeaveEntry]
    @Query private var expenses: [Expense]
    @Query private var trips: [DutyTrip]
    @Query private var worked: [WorkedWeekend]
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""
    @AppStorage(SettingsKey.profileName, store: AppGroup.defaults) private var profileName = ""
    @AppStorage(SettingsKey.profileTitle, store: AppGroup.defaults) private var profileTitle = ""
    @AppStorage(SettingsKey.perDiemDaily, store: AppGroup.defaults) private var perDiem = 0
    @State private var year = CivilDate.today().year
    @State private var shared: SharedFile?

    struct Report {
        var from: CivilDate
        var through: CivilDate
        var doneCount: Int
        var logMinutes: Int
        var orgs: [YearOrgRow]
        var months: [YearMonthRow]
        var leave: [LeaveType: Double]
        var overtime: OvertimeSummary
        var overtimeByKind: [OvertimeKind: Int]
        var expense: ExpenseSummary
        var tripDays: Int
        var isEmpty: Bool {
            doneCount == 0 && logMinutes == 0 && leave.isEmpty && overtime.totalMinutes == 0 && expense.total == 0 && tripDays == 0
        }
    }

    private func makeReport() -> Report {
        let from = CivilDate(year, 1, 1)
        // İçinde bulunulan yılda bugüne kadar; ileri tarihli planlar sayılmaz
        let through = max(from, min(CivilDate(year, 12, 31), .today()))
        let f = from.iso, t = through.iso
        let calendar = makeWorkCalendar(disabledCategories: disabledCategories, workedWeekends: worked)
        let done = items.filter { $0.status == .done && $0.dayISO >= f && $0.dayISO <= t }
        let logList = logs.filter { $0.dayISO >= f && $0.dayISO <= t }
            .map { WorkLogRecord(day: $0.day, org: $0.orgShortName, minutes: $0.minutes) }
        let overtimeList = overtime.filter { $0.dayISO >= f && $0.dayISO <= t }.map(\.record)
        let expenseList = expenses.filter { $0.dayISO >= f && $0.dayISO <= t }.map(\.record)
        let leaveList = leaves.filter { !$0.isDraft }.map(\.record)
        let leaveDays = YearReport.leaveDays(leaveList, from: from, through: through, calendar: calendar)
        return Report(
            from: from, through: through, doneCount: done.count,
            logMinutes: logList.reduce(0) { $0 + $1.minutes },
            orgs: YearReport.orgRows(done: done.map(\.orgShortName), logs: logList, expenses: expenseList),
            months: YearReport.monthRows(done: done.map(\.day), overtime: overtimeList, leaves: leaveList,
                                         expenses: expenseList, from: from, through: through, calendar: calendar),
            leave: leaveDays,
            overtime: OvertimeLedger.summary(overtimeList, rules: Prefs.overtimeRules, usedDays: leaveDays[.compensatory] ?? 0),
            overtimeByKind: Dictionary(grouping: overtimeList, by: \.kind).mapValues { $0.reduce(0) { $0 + $1.minutes } },
            expense: ExpenseLedger.summary(expenseList),
            tripDays: ExpenseLedger.perDiemDays(trips.map { (start: $0.start, end: $0.end) }, from: from, through: through))
    }

    var body: some View {
        let r = makeReport()
        List {
            Section {
                Stepper(String(year), value: $year, in: 2020...CivilDate.today().year)
                    .font(.headline)
                LabeledContent("Biten iş", value: "\(r.doneCount)")
                if r.logMinutes > 0 { LabeledContent("İş kaydı süresi", value: DurationText.text(r.logMinutes)) }
                if r.tripDays > 0 { LabeledContent("Görevlendirme", value: "\(r.tripDays) gün") }
            } footer: {
                Text("\(r.from.longTurkish) – \(r.through.longTurkish)")
            }
            if !r.orgs.isEmpty {
                Section("Kurumlara göre") {
                    ForEach(r.orgs) { o in
                        LabeledContent(o.org, value: orgText(o))
                    }
                }
            }
            if r.overtime.totalMinutes > 0 {
                Section("Mesai") {
                    ForEach(OvertimeKind.allCases.filter { r.overtimeByKind[$0] != nil }, id: \.self) { k in
                        LabeledContent(k.title, value: DurationText.text(r.overtimeByKind[k] ?? 0))
                    }
                    LabeledContent("Kazanılan telafi izni", value: "\(DayCount.text(r.overtime.earnedDays)) gün")
                }
            }
            if !r.leave.isEmpty {
                Section("İzin") {
                    ForEach(LeaveType.allCases.filter { r.leave[$0] != nil }, id: \.self) { t in
                        LabeledContent(t.title, value: "\(DayCount.text(r.leave[t] ?? 0)) gün")
                    }
                }
            }
            if r.expense.total > 0 {
                Section("Masraf") {
                    ForEach(ExpenseCategory.allCases.filter { r.expense.byCategory[$0] != nil }, id: \.self) { c in
                        LabeledContent(c.title, value: Money.format(r.expense.byCategory[c] ?? 0))
                    }
                    LabeledContent("Toplam", value: Money.format(r.expense.total)).fontWeight(.semibold)
                }
            }
        }
        .navigationTitle("Yıl özeti")
        .toolbar {
            Button("PDF paylaş", systemImage: "square.and.arrow.up") { export(r) }.disabled(r.isEmpty)
        }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
    }

    private func orgText(_ o: YearOrgRow) -> String {
        ["\(o.done) iş", o.minutes > 0 ? DurationText.text(o.minutes) : "", o.expense > 0 ? Money.format(o.expense) : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func export(_ r: Report) {
        let dash = "-"
        var summary = ["Dönem: \(r.from.dotted) – \(r.through.dotted)", "Biten iş: \(r.doneCount)"]
        if r.logMinutes > 0 { summary.append("İş kaydı süresi: \(DurationText.text(r.logMinutes))") }
        if r.tripDays > 0 {
            summary.append("Görevlendirme: \(r.tripDays) gün" + (perDiem > 0 ? " · Harcırah: \(Money.format(r.tripDays * perDiem))" : ""))
        }
        if r.expense.pendingReimbursement > 0 {
            summary.append("Geri ödenmesi beklenen masraf: \(Money.format(r.expense.pendingReimbursement))")
        }

        var tables: [ReportPDF.Table] = []
        if !r.orgs.isEmpty {
            tables.append(.init(title: "Kurumlara göre", columns: ["Kurum", "Biten iş", "Süre", "Masraf"],
                                widths: [0.4, 0.16, 0.22, 0.22],
                                rows: r.orgs.map { o in
                                    [o.org, "\(o.done)", o.minutes > 0 ? DurationText.text(o.minutes) : dash,
                                     o.expense > 0 ? Money.format(o.expense) : dash]
                                },
                                footer: ["Toplam", "\(r.doneCount)", DurationText.text(r.logMinutes), Money.format(r.expense.total)]))
        }
        tables.append(.init(title: "Aylara göre", columns: ["Ay", "Biten iş", "Mesai", "İzin (gün)", "Masraf"],
                            widths: [0.24, 0.16, 0.2, 0.18, 0.22],
                            rows: r.months.filter { $0.month <= r.through.month }.map { m in
                                [CivilDate.turkishMonths[m.month - 1], "\(m.done)",
                                 m.overtimeMinutes > 0 ? DurationText.text(m.overtimeMinutes) : dash,
                                 m.leaveDays > 0 ? DayCount.text(m.leaveDays) : dash,
                                 m.expense > 0 ? Money.format(m.expense) : dash]
                            }))
        if r.overtime.totalMinutes > 0 {
            tables.append(.init(title: "Mesai", columns: ["Tür", "Süre"], widths: [0.7, 0.3],
                                rows: OvertimeKind.allCases.compactMap { k in
                                    r.overtimeByKind[k].map { [k.title, DurationText.text($0)] }
                                } + [["Kazanılan telafi izni", "\(DayCount.text(r.overtime.earnedDays)) gün"]],
                                footer: ["Toplam mesai", DurationText.text(r.overtime.totalMinutes)]))
        }
        if !r.leave.isEmpty {
            tables.append(.init(title: "İzin", columns: ["Tür", "İş günü"], widths: [0.7, 0.3],
                                rows: LeaveType.allCases.compactMap { t in
                                    r.leave[t].map { [t.title, DayCount.text($0)] }
                                }))
        }
        if r.expense.total > 0 {
            tables.append(.init(title: "Masraf", columns: ["Tür", "Tutar"], widths: [0.7, 0.3],
                                rows: ExpenseCategory.allCases.compactMap { c in
                                    r.expense.byCategory[c].map { [c.title, Money.format($0)] }
                                },
                                footer: ["Toplam", Money.format(r.expense.total)]))
        }
        let subtitle = [profileName, profileTitle].filter { !$0.isEmpty }.joined(separator: " · ")
        if let url = try? ReportPDF.make(fileName: "Yil-ozeti-\(year).pdf", title: "\(year) yıl özeti",
                                         subtitle: subtitle, summary: summary, tables: tables) {
            shared = SharedFile(url: url)
        }
    }
}
