import SwiftUI
import SwiftData
import Charts
import AjandaCore

// MARK: - Şablondan görev

extension AgendaOps {
    /// Şablondan görev: "/arıza EGM yarın 9:00" → rest = "EGM yarın 9:00".
    @discardableResult
    static func create(template t: TaskTemplate, rest: String, defaultDay: CivilDate, context: ModelContext,
                       startOrder: Int = 10_000) -> AgendaItem? {
        let parsed = NaturalEntry.parse(rest, today: defaultDay).first ?? ParsedTask(title: "")
        var p = parsed
        let extra = parsed.title.trimmingCharacters(in: .whitespaces)
        p.title = extra.isEmpty ? t.title : "\(extra) \(t.title)"
        p.minuteOfDay = parsed.minuteOfDay ?? t.minuteOfDay
        p.priority = max(parsed.priority, t.priority)
        p.subtasks = t.steps + parsed.subtasks
        if p.reminderOffsets.isEmpty, !t.reminderOffsets.isEmpty { p.reminderOffsets = ReminderOffsets.parse(t.reminderOffsets) }
        p.recurrence = nil
        guard let item = create([p], defaultDay: defaultDay, context: context, startOrder: startOrder).first else { return nil }
        if item.orgShortName == nil { item.orgShortName = t.orgShortName }
        let tplTags = t.tagUIDs.split(separator: ",").map(String.init)
        if !tplTags.isEmpty { item.tags = item.tags + tplTags }
        item.detail = t.detail
        item.contactName = t.contactName
        item.contactPhone = t.contactPhone
        item.address = t.address
        t.useCount += 1
        return item
    }

    /// Görevden şablon.
    static func makeTemplate(from item: AgendaItem, name: String, context: ModelContext) -> TaskTemplate {
        let count = (try? context.fetchCount(FetchDescriptor<TaskTemplate>())) ?? 0
        var title = item.title
        if let org = item.orgShortName, title.hasPrefix(org + " ") { title = String(title.dropFirst(org.count + 1)) }
        let t = TaskTemplate(name: name, title: title, order: count)
        t.detail = item.detail
        t.stepsText = subtasks(of: item.uid, context: context).map(\.title).joined(separator: "\n")
        t.tagUIDs = item.tagUIDs
        t.orgShortName = item.orgShortName
        t.priority = item.priority
        t.minuteOfDay = item.minuteOfDay
        t.reminderOffsets = item.reminderOffsets
        t.contactName = item.contactName
        t.contactPhone = item.contactPhone
        t.address = item.address
        context.insert(t)
        return t
    }

    /// İki cihaz da başlangıç şablonlarını eklemişse fazlalığı siler.
    static func removeDuplicateTemplates(context: ModelContext) {
        guard let list = try? context.fetch(FetchDescriptor<TaskTemplate>(sortBy: [SortDescriptor(\.createdAt)])) else { return }
        var seen = Set<String>()
        for t in list {
            let key = SearchText.fold(t.name)
            if seen.contains(key) { context.delete(t) } else { seen.insert(key) }
        }
    }
}

// MARK: - Şablon ayarları

struct TemplatesSettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\TaskTemplate.order)]) private var templates: [TaskTemplate]
    @State private var editing: TaskTemplate?
    @State private var adding = false

    var body: some View {
        Form {
            Section {
                ForEach(templates) { t in
                    Button { editing = t } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name).foregroundStyle(.primary)
                            Text("\(t.steps.count) adım" + (t.orgShortName.map { " · \($0)" } ?? "") + (t.useCount > 0 ? " · \(t.useCount) kez kullanıldı" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in idx.map { templates[$0] }.forEach { context.delete($0) } }
                .onMove { from, to in
                    var list = templates
                    list.move(fromOffsets: from, toOffset: to)
                    for (i, t) in list.enumerated() { t.order = i }
                }
                Button("Şablon ekle", systemImage: "plus") { adding = true }
            } footer: {
                Text("Hızlı eklemede / yazınca şablonlar çıkar: \"/arıza EGM yarın 9:00\" Arıza ziyareti şablonunu EGM ile yarına ekler. Görev ayrıntısından \"Şablon olarak kaydet\" de olur.")
            }
        }
        .navigationTitle("Şablonlar")
        .toolbar { EditButton() }
        .sheet(item: $editing) { TemplateEditor(template: $0) }
        .sheet(isPresented: $adding) { TemplateEditor(template: nil) }
    }
}

struct TemplateEditor: View {
    let template: TaskTemplate?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\OrgEntry.shortName)]) private var orgs: [OrgEntry]
    @Query(sort: [SortDescriptor(\TagEntry.order)]) private var tags: [TagEntry]
    @State private var name = ""
    @State private var title = ""
    @State private var detail = ""
    @State private var steps = ""
    @State private var org: String?
    @State private var priority = 0
    @State private var hasTime = false
    @State private var minute = 540
    @State private var tagSel: [String] = []
    @State private var contactName = ""
    @State private var contactPhone = ""
    @State private var address = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Şablon adı (Arıza ziyareti)", text: $name)
                    TextField("Görev başlığı", text: $title)
                    TextField("Not", text: $detail, axis: .vertical).lineLimit(1...5)
                }
                Section {
                    TextField("Her satır bir adım", text: $steps, axis: .vertical).lineLimit(3...12)
                } header: {
                    Text("Adımlar")
                } footer: {
                    Text("Görev açılınca adımlar alt görev olarak gelir.")
                }
                Section {
                    Picker("Kurum", selection: $org) {
                        Text("Yok").tag(String?.none)
                        ForEach(orgs) { Text($0.shortName).tag(Optional($0.shortName)) }
                    }
                    Picker("Öncelik", selection: $priority) {
                        Text("Yok").tag(0); Text("!").tag(1); Text("!!").tag(2); Text("!!!").tag(3)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Saat", isOn: $hasTime)
                    if hasTime {
                        DatePicker("Saat", selection: Binding {
                            LocalMoment(day: .today(), minute: minute).date()
                        } set: { minute = LocalMoment(date: $0).minute }, displayedComponents: .hourAndMinute)
                    }
                    TagPicker(selection: $tagSel, tags: tags)
                }
                Section("Kişi ve adres") {
                    TextField("Kişi", text: $contactName)
                    TextField("Telefon", text: $contactPhone).keyboardType(.phonePad)
                    TextField("Adres", text: $address, axis: .vertical)
                }
            }
            .keyboardDone()
            .environment(\.locale, Locale(identifier: "tr_TR"))
            .navigationTitle(template == nil ? "Yeni şablon" : "Şablon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let t = template else { return }
        name = t.name; title = t.title; detail = t.detail; steps = t.stepsText; org = t.orgShortName
        priority = t.priority; hasTime = t.minuteOfDay != nil; minute = t.minuteOfDay ?? 540
        tagSel = t.tagUIDs.split(separator: ",").map(String.init)
        contactName = t.contactName; contactPhone = t.contactPhone; address = t.address
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        let t = template ?? {
            let count = (try? context.fetchCount(FetchDescriptor<TaskTemplate>())) ?? 0
            let new = TaskTemplate(name: n, title: n, order: count)
            context.insert(new)
            return new
        }()
        t.name = n
        t.title = title.trimmingCharacters(in: .whitespaces).isEmpty ? n : title
        t.detail = detail
        t.stepsText = steps
        t.orgShortName = org
        t.priority = priority
        t.minuteOfDay = hasTime ? minute : nil
        t.tagUIDs = tagSel.isEmpty ? "" : "," + tagSel.joined(separator: ",") + ","
        t.contactName = contactName
        t.contactPhone = contactPhone
        t.address = address
        try? context.save()
        dismiss()
    }
}

/// "Şablondan ekle": şablon seç, görev o güne eklenir ve ayrıntısı açılır.
struct TemplatePickerSheet: View {
    let day: CivilDate
    let onCreate: (AgendaItem) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\TaskTemplate.useCount, order: .reverse), SortDescriptor(\TaskTemplate.order)])
    private var templates: [TaskTemplate]

    var body: some View {
        NavigationStack {
            List {
                if templates.isEmpty {
                    Text("Henüz şablon yok. Ayarlar > Şablonlar'dan ekleyebilirsin.").foregroundStyle(.secondary)
                }
                ForEach(templates) { t in
                    Button {
                        if let item = AgendaOps.create(template: t, rest: "", defaultDay: day, context: context) {
                            try? context.save()
                            AppGroup.reloadWidgets()
                            NotificationScheduler.scheduleRebuild()
                            dismiss()
                            onCreate(item)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name).foregroundStyle(.primary)
                            Text(t.steps.prefix(3).joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            .navigationTitle("Şablondan ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Mesai

enum OvertimeData {
    @MainActor
    static func usedCompensatory(context: ModelContext) -> Double {
        let leaves = ((try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? [])
            .filter { $0.type == .compensatory && !$0.isDraft }
        let cal = AjanCalendar.make(context: context)
        return leaves.reduce(0) { sum, l in sum + l.start.through(l.end).reduce(0) { $0 + cal.workdayFraction(of: $1) } }
    }
}

/// Gün ekranındaki mesai satırları.
struct OvertimeDaySection: View {
    let day: CivilDate
    let entries: [OvertimeEntry]
    @Binding var editing: OvertimeEntry?
    @Binding var adding: Bool

    var body: some View {
        ForEach(entries) { e in
            Button { editing = e } label: {
                HStack {
                    Label(e.kind.title, systemImage: "clock.badge.checkmark").foregroundStyle(.primary)
                    Spacer()
                    Text(DurationText.text(e.minutes)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
        Button("Mesai ekle", systemImage: "plus.circle") { adding = true }
            .font(.subheadline)
    }
}

struct OvertimeEditor: View {
    let day: CivilDate
    let entry: OvertimeEntry?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var hours: Double = 8
    @State private var kind: OvertimeKind = .weekday
    @State private var note = ""
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Gün", selection: $date, displayedComponents: .date)
                    Picker("Tür", selection: $kind) {
                        ForEach(OvertimeKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Stepper(value: $hours, in: 0.5...24, step: 0.5) {
                        LabeledContent("Süre", value: DurationText.text(Int(hours * 60)))
                    }
                    HStack {
                        ForEach([1.0, 2.0, 4.0, 8.0], id: \.self) { h in
                            Button("\(Int(h)) sa") { hours = h }.buttonStyle(.bordered).tint(hours == h ? .accentColor : .secondary)
                        }
                    }
                    TextField("Not", text: $note)
                } footer: {
                    Text(footer)
                }
                if entry != nil {
                    Section {
                        Button("Sil", systemImage: "trash", role: .destructive) {
                            if let entry { context.delete(entry) }
                            try? context.save()
                            dismiss()
                        }
                    }
                }
            }
            .keyboardDone()
            .environment(\.locale, Locale(identifier: "tr_TR"))
            .navigationTitle("Mesai")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save) }
            }
            .onAppear {
                date = (entry?.day ?? day).noonDate
                if let entry {
                    hours = Double(entry.minutes) / 60
                    kind = entry.kind
                    note = entry.note
                } else {
                    kind = OvertimeKind.of(day, calendar: AjanCalendar.make(context: context))
                    hours = kind == .weekday ? 2 : 8
                }
            }
            .onChange(of: date) { _, d in
                if entry == nil { kind = OvertimeKind.of(CivilDate(date: d), calendar: AjanCalendar.make(context: context)) }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var footer: String {
        switch kind {
        case .sunday, .holiday: "Pazar ve resmi tatilde çalışılan gün 1 gün telafi izni kazandırır."
        case .saturday: "Cumartesi mesai günü sayıldığı için izin kazandırmaz, yalnızca kaydedilir."
        case .weekday: Prefs.overtimeRules.convertWeekdayHours
            ? "Hafta içi saatler izne çevrilir (\(DayCount.text(Prefs.overtimeRules.hoursPerDay)) saat = 1 gün)."
            : "Hafta içi fazla mesai kaydedilir; izne çevrilmez (Ayarlar > Mesai)."
        }
    }

    private func save() {
        let d = CivilDate(date: date)
        let minutes = Int((hours * 60).rounded())
        if let entry {
            entry.dayISO = d.iso
            entry.minutes = minutes
            entry.kindRaw = kind.rawValue
            entry.note = note
        } else {
            context.insert(OvertimeEntry(day: d, minutes: minutes, kind: kind, note: note))
        }
        try? context.save()
        dismiss()
    }
}

/// İzin ekranındaki mesai kartı.
struct OvertimeCard: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\OvertimeEntry.dayISO, order: .reverse)]) private var entries: [OvertimeEntry]
    @Query private var leaves: [LeaveEntry]

    var body: some View {
        let today = CivilDate.today()
        let rules = Prefs.overtimeRules
        let used = OvertimeData.usedCompensatory(context: context)
        let all = OvertimeLedger.summary(entries.map(\.record), rules: rules, usedDays: used)
        let month = OvertimeLedger.summary(entries.map(\.record), rules: rules, usedDays: 0,
                                           from: CivilDate(today.year, today.month, 1), through: today.lastDayOfMonth)
        let year = OvertimeLedger.summary(entries.map(\.record), rules: rules, usedDays: 0,
                                          from: CivilDate(today.year, 1, 1), through: CivilDate(today.year, 12, 31))
        Section {
            HStack(alignment: .firstTextBaseline) {
                Text(DayCount.text(all.balance)).font(.system(size: 34, weight: .bold, design: .rounded))
                Text("gün telafi izni").foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                stat("Bu ay", DurationText.text(month.totalMinutes))
                stat("Bu yıl", DurationText.text(year.totalMinutes))
                stat("Tatil/Pazar", "\(year.offDaysWorked - entries.filter { $0.kind == .saturday && $0.day.year == today.year }.count) gün")
                stat("Kullanılan", DayCount.text(used))
            }
            NavigationLink("Mesai kayıtları") { OvertimeListView() }
        } header: {
            Text("Mesai")
        } footer: {
            Text("Kazanılan: \(DayCount.text(all.earnedDays)) gün. Pazar ve tatil çalışması 1:1 izin kazandırır, Cumartesi kazandırmaz. Telafi izni süresiz birikir; izin eklerken \"Telafi izni\" seç.")
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct OvertimeListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\OvertimeEntry.dayISO, order: .reverse)]) private var entries: [OvertimeEntry]
    @State private var editing: OvertimeEntry?
    @State private var adding = false
    @State private var shared: SharedFile?

    var body: some View {
        let groups = Dictionary(grouping: entries, by: { String($0.dayISO.prefix(7)) })
        List {
            if entries.isEmpty {
                Text("Henüz mesai kaydı yok. Gün ekranından ya da + ile ekle.").foregroundStyle(.secondary)
            }
            ForEach(groups.keys.sorted(by: >), id: \.self) { key in
                let list = groups[key] ?? []
                Section {
                    ForEach(list) { e in
                        Button { editing = e } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(e.day.shortTurkish) \(e.day.weekday.turkishName)").foregroundStyle(.primary)
                                    Text(e.kind.title + (e.note.isEmpty ? "" : " · \(e.note)")).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(DurationText.text(e.minutes)).monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { idx in idx.map { list[$0] }.forEach { context.delete($0) } }
                } header: {
                    HStack {
                        Text(OrgReport.monthTitle(key))
                        Spacer()
                        Button("PDF", systemImage: "doc.richtext") { export(key, list) }.font(.caption).textCase(nil)
                    }
                }
            }
        }
        .navigationTitle("Mesai kayıtları")
        .toolbar { Button("Ekle", systemImage: "plus") { adding = true } }
        .sheet(item: $editing) { OvertimeEditor(day: $0.day, entry: $0) }
        .sheet(isPresented: $adding) { OvertimeEditor(day: .today(), entry: nil) }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
    }

    private func export(_ key: String, _ list: [OvertimeEntry]) {
        let rules = Prefs.overtimeRules
        let s = OvertimeLedger.summary(list.map(\.record), rules: rules, usedDays: 0)
        let rows = list.sorted { $0.dayISO < $1.dayISO }.map {
            [$0.day.dotted, $0.day.weekday.turkishName, $0.kind.title, DurationText.text($0.minutes), $0.note]
        }
        let name = AppGroup.defaults.string(forKey: SettingsKey.profileName) ?? ""
        if let url = try? ReportPDF.make(
            fileName: "Mesai-\(key).pdf", title: "Mesai dökümü", subtitle: [name, OrgReport.monthTitle(key)].filter { !$0.isEmpty }.joined(separator: " · "),
            summary: ["Toplam: \(DurationText.text(s.totalMinutes))", "Pazar/tatil çalışılan gün: \(list.filter { $0.kind == .sunday || $0.kind == .holiday }.count)",
                      "Kazanılan telafi izni: \(DayCount.text(s.earnedDays)) gün"],
            tables: [.init(columns: ["Tarih", "Gün", "Tür", "Süre", "Not"], widths: [0.14, 0.14, 0.26, 0.12, 0.34], rows: rows)]) {
            shared = SharedFile(url: url)
        }
    }
}

struct OvertimeSettingsView: View {
    @AppStorage(SettingsKey.overtimeHoursPerDay, store: AppGroup.defaults) private var hoursPerDay = 8.0
    @AppStorage(SettingsKey.overtimeConvertWeekday, store: AppGroup.defaults) private var convert = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Pazar çalışması", value: "1 gün = 1 gün izin")
                LabeledContent("Resmi tatil çalışması", value: "1 gün = 1 gün izin")
                LabeledContent("Cumartesi çalışması", value: "İzin kazandırmaz")
            } header: {
                Text("Kurum kuralı")
            } footer: {
                Text("Cumartesi kurumda mesai günü sayıldığı için çalışılsa da ek izin doğmaz. Telafi izninin son kullanma süresi yok.")
            }
            Section {
                Toggle("Hafta içi fazla mesaiyi izne çevir", isOn: $convert)
                if convert {
                    Stepper(value: $hoursPerDay, in: 4...12, step: 0.5) {
                        LabeledContent("1 gün izin", value: "\(DayCount.text(hoursPerDay)) saat")
                    }
                }
            } footer: {
                Text("Kapalıyken hafta içi fazla mesai yalnızca kaydedilir ve raporlanır.")
            }
        }
        .navigationTitle("Mesai")
    }
}

// MARK: - Kurum raporu

struct OrgReportView: View {
    let from: CivilDate
    let through: CivilDate
    @Query private var items: [AgendaItem]
    @Query private var orgs: [OrgEntry]
    @Query(sort: [SortDescriptor(\TagEntry.order)]) private var tags: [TagEntry]
    @State private var tagUID = ""
    @State private var shared: SharedFile?

    private var rangeItems: [AgendaItem] {
        let f = from.iso, t = through.iso
        return items.filter { $0.dayISO >= f && $0.dayISO <= t && $0.orgShortName != nil && (tagUID.isEmpty || $0.hasTag(tagUID)) }
    }

    private var rows: [OrgReportRow] {
        OrgReport.rows(rangeItems.map {
            OrgReportItem(org: $0.orgShortName ?? "", day: $0.day,
                          status: OrgReportItem.Status(rawValue: $0.statusRaw) ?? .open)
        })
    }

    var body: some View {
        List {
            Section {
                Text("\(from.longTurkish) – \(through.longTurkish)").font(.subheadline).foregroundStyle(.secondary)
                if !tags.isEmpty {
                    Picker("Etiket", selection: $tagUID) {
                        Text("Tümü").tag("")
                        ForEach(tags) { Text($0.name).tag($0.uid) }
                    }
                }
            }
            if rows.isEmpty {
                Text("Bu aralıkta kurumlu iş yok.").foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                NavigationLink {
                    OrgItemsView(org: row.org, items: rangeItems.filter { $0.orgShortName == row.org })
                } label: {
                    HStack {
                        Circle().fill(color(row.org)).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.org).font(.headline)
                            Text("\(row.done) biten · \(row.open) açık · \(row.moved) ertelenen"
                                 + (row.busiestMonth.map { " · en yoğun: \(OrgReport.monthTitle($0))" } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(row.total)").font(.title3.weight(.bold)).monospacedDigit()
                    }
                }
            }
        }
        .navigationTitle("Kurum raporu")
        .toolbar {
            Menu("Paylaş", systemImage: "square.and.arrow.up") {
                Button("PDF (tüm kurumlar)", systemImage: "doc.richtext") { exportPDF(nil) }
                ForEach(rows) { r in Button("PDF · \(r.org)") { exportPDF(r.org) } }
            }
        }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
    }

    private func color(_ org: String) -> Color {
        orgs.first { $0.shortName == org }.map { Color(hex: $0.colorHex) } ?? .accentColor
    }

    private func exportPDF(_ only: String?) {
        let list = rows.filter { only == nil || $0.org == only }
        let summary = OrgReportSummaryTable.table(list)
        var tables = [summary]
        for r in list {
            let rowItems = rangeItems.filter { $0.orgShortName == r.org && $0.status != .moved }.sorted { $0.dayISO < $1.dayISO }
            tables.append(.init(title: r.org, columns: ["Tarih", "İş", "Durum"], widths: [0.16, 0.64, 0.2],
                                rows: rowItems.map { [$0.day.dotted, $0.title, $0.status.title] }))
        }
        let name = AppGroup.defaults.string(forKey: SettingsKey.profileName) ?? ""
        if let url = try? ReportPDF.make(fileName: "Kurum-raporu-\(only ?? "tum")-\(from.iso).pdf", title: "Kurum raporu",
                                         subtitle: [name, "\(from.dotted) – \(through.dotted)"].filter { !$0.isEmpty }.joined(separator: " · "),
                                         tables: tables) {
            shared = SharedFile(url: url)
        }
    }
}

enum OrgReportSummaryTable {
    @MainActor
    static func table(_ rows: [OrgReportRow]) -> ReportPDF.Table {
        .init(title: "Özet", columns: ["Kurum", "Toplam", "Biten", "Açık", "Ertelenen", "En yoğun ay"],
              widths: [0.24, 0.12, 0.12, 0.12, 0.14, 0.26],
              rows: rows.map { [$0.org, "\($0.total)", "\($0.done)", "\($0.open)", "\($0.moved)",
                                $0.busiestMonth.map(OrgReport.monthTitle) ?? "-"] })
    }
}

struct OrgItemsView: View {
    let org: String
    let items: [AgendaItem]
    @State private var openItem: AgendaItem?

    var body: some View {
        List {
            ForEach(items.sorted { $0.dayISO > $1.dayISO }) { item in
                Button { openItem = item } label: {
                    HStack {
                        Image(systemName: item.status == .done ? "checkmark.circle.fill" : (item.status == .moved ? "arrow.right.circle" : "circle"))
                            .foregroundStyle(item.status == .done ? Color.accentColor : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).foregroundStyle(.primary)
                            Text(item.day.longTurkish).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle(org)
        .sheet(item: $openItem) { TaskDetailSheet(item: $0) }
    }
}

// MARK: - Haftalık gözden geçirme

struct WeeklyReviewSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var items: [AgendaItem]
    @Query private var leaves: [LeaveEntry]
    @Query private var orgs: [OrgEntry]
    @State private var note = ""
    @State private var personal: [PersonalEvent] = []
    private let today = CivilDate.today()

    private var weekStart: CivilDate { today.startOfWeek }
    private var nextStart: CivilDate { weekStart.adding(days: 7) }

    var body: some View {
        let calendar = AjanCalendar.make(context: context)
        let thisWeek = items.filter { $0.day >= weekStart && $0.day <= today }
        let done = thisWeek.filter { $0.status == .done }
        let open = thisWeek.filter { $0.status == .open && $0.seriesUID == nil }
        let total = thisWeek.filter { $0.status != .moved }.count
        let nextItems = items.filter { $0.day >= nextStart && $0.day <= nextStart.adding(days: 6) && $0.status == .open }
        let byOrg = Dictionary(grouping: done.compactMap(\.orgShortName), by: { $0 }).mapValues(\.count)
            .sorted { $0.value > $1.value }
        NavigationStack {
            List {
                Section("Bu hafta") {
                    HStack(spacing: 12) {
                        StatTile(value: "\(done.count)", label: "Biten", symbol: "checkmark.circle.fill", tint: .green)
                        StatTile(value: "\(open.count)", label: "Açık", symbol: "circle", tint: .orange)
                        StatTile(value: total == 0 ? "-" : "%\(Int(Double(done.count) / Double(total) * 100))", label: "Oran",
                                 symbol: "chart.pie", tint: .accentColor)
                    }
                    .listRowBackground(Color.clear)
                    if !byOrg.isEmpty {
                        Text(byOrg.prefix(5).map { "\($0.key) \($0.value)" }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if !open.isEmpty {
                    Section {
                        ForEach(open) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.title)
                                Text(item.day.shortTurkish + " " + item.day.weekday.turkishName).font(.caption).foregroundStyle(.secondary)
                                HStack {
                                    Button("Pazartesi") { move(item, nextStart) }.buttonStyle(.bordered)
                                    Menu("Gün seç") {
                                        ForEach(0..<7, id: \.self) { i in
                                            let d = nextStart.adding(days: i)
                                            Button("\(d.weekday.turkishName) \(d.shortTurkish)") { move(item, d) }
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    Button("Tamam") { item.status = .done; changed() }.buttonStyle(.bordered).tint(.green)
                                    Button("İptal") { item.status = .cancelled; changed() }.buttonStyle(.bordered).tint(.gray)
                                }
                                .font(.caption)
                            }
                        }
                        Button("Hepsini pazartesiye taşı", systemImage: "arrow.right") {
                            let target = calendar.workdayOnOrAfter(nextStart)
                            for item in open { AgendaOps.move(item, to: target, context: context, carried: true) }
                            changed()
                        }
                    } header: {
                        Text("Kalanlar")
                    }
                }
                Section("Gelecek hafta") {
                    ForEach(0..<7, id: \.self) { i in
                        let d = nextStart.adding(days: i)
                        let dayItems = nextItems.filter { $0.dayISO == d.iso }
                        let onLeave = leaves.contains { $0.start <= d && $0.end >= d }
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(d.weekday.turkishName) \(d.shortTurkish)").font(.subheadline.weight(.semibold))
                                HStack(spacing: 6) {
                                    DayBadge(type: calendar.dayType(of: d))
                                    if onLeave { Text("İzin").font(.caption.weight(.semibold)).foregroundStyle(.green) }
                                }
                                ForEach(dayItems.filter { $0.minuteOfDay != nil }.sorted { ($0.minuteOfDay ?? 0) < ($1.minuteOfDay ?? 0) }) { item in
                                    Text("\(item.timeText ?? "") \(item.title)").font(.caption).foregroundStyle(.secondary)
                                }
                                ForEach(personal.filter { $0.day == d }) { p in
                                    Label(p.title, systemImage: p.symbol).font(.caption).foregroundStyle(Color(hex: p.colorHex))
                                }
                            }
                            Spacer()
                            if !dayItems.isEmpty {
                                Text("\(dayItems.count) iş").font(.caption.weight(.semibold))
                                    .foregroundStyle(dayItems.count >= 6 ? .orange : .secondary)
                            }
                        }
                    }
                }
                Section {
                    TextField("Bu hafta neler öğrendim, neyi farklı yaparım?", text: $note, axis: .vertical)
                        .lineLimit(2...6)
                } header: {
                    Text("Not")
                } footer: {
                    Text("Not bugünün gün notuna eklenir.")
                }
            }
            .keyboardDone()
            .navigationTitle("Haftalık gözden geçirme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti", action: finish) } }
            .onAppear {
                personal = PersonalAgenda.events(from: nextStart, through: nextStart.adding(days: 6), context: context,
                                                 calendar: calendar)
            }
        }
    }

    private func move(_ item: AgendaItem, _ day: CivilDate) {
        AgendaOps.move(item, to: day, context: context, carried: true)
        changed()
    }

    private func changed() {
        try? context.save()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
    }

    private func finish() {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            let iso = today.iso
            let existing = try? context.fetch(FetchDescriptor<DayNote>(predicate: #Predicate { $0.dayISO == iso })).first
            let line = "Haftalık gözden geçirme: " + text
            if let existing {
                existing.text = existing.text.isEmpty ? line : existing.text + "\n\n" + line
                existing.updatedAt = Date()
            } else {
                context.insert(DayNote(day: today, text: line))
            }
            try? context.save()
        }
        dismiss()
    }
}

// MARK: - Yıllık izin planı

struct YearPlanScreen: View {
    @Environment(\.modelContext) private var context
    @Query private var leaves: [LeaveEntry]
    @Query private var worked: [WorkedWeekend]
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""
    @State private var year = CivilDate.today().year
    @State private var shared: SharedFile?
    @State private var selectedBridge: BridgeSuggestion?

    private var calendar: WorkCalendar { makeWorkCalendar(disabledCategories: disabledCategories, workedWeekends: worked) }

    var body: some View {
        let cal = calendar
        let calc = LeaveCalculator(policy: LeaveData.policy(), calendar: cal)
        let real = leaves.filter { !$0.isDraft }
        let drafts = leaves.filter(\.isDraft)
        let summary = calc.summary(on: .today(), records: real.map(\.record))
        let draftDays = drafts.filter { $0.type == .annual }.reduce(0.0) { $0 + calc.chargeableDays($1.record) }
        let bridges = BridgeAdvisor(calendar: cal).suggestions(from: max(.today(), CivilDate(year, 1, 1)),
                                                               days: max(0, CivilDate(year, 1, 1).days(to: CivilDate(year, 12, 31))))
            .filter { b in b.leaveStart.year == year && !leaves.contains { $0.start <= b.leaveEnd && $0.end >= b.leaveStart } }
        List {
            Section {
                HStack(spacing: 14) {
                    stat("Kalan", summary.balance)
                    stat("Planlı", summary.planned)
                    stat("Taslak", draftDays)
                    stat("Sonra", summary.balanceAfterPlanned - draftDays)
                }
                Label("Yenileme: \(summary.nextRenewal.shortTurkish) \(String(summary.nextRenewal.year))", systemImage: "arrow.clockwise")
                    .font(.footnote).foregroundStyle(.secondary)
                if cal.holidays.holidays(on: CivilDate(year, 1, 1)).isEmpty {
                    Label("\(year) için resmi tatil verisi yok; dini bayramlar eksik olabilir.", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.orange)
                }
            }
            Section {
                YearPlanGrid(year: year, calendar: cal, leaves: leaves, bridges: bridges)
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                HStack(spacing: 10) {
                    legend(.red, "Tatil"); legend(.teal, "Hafta sonu"); legend(.green, "İzin")
                    legend(.green.opacity(0.4), "Taslak"); legend(.yellow, "Köprü")
                }
                .font(.caption2)
            }
            if !bridges.isEmpty {
                Section("Köprü fırsatları") {
                    ForEach(bridges.prefix(12)) { b in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.holidayName).font(.subheadline.weight(.semibold))
                                Text("\(b.headline) · \(b.leaveStart.shortTurkish) – \(b.leaveEnd.shortTurkish)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Menu("Ekle") {
                                Button("Taslak olarak", systemImage: "pencil.and.outline") { add(b, draft: true) }
                                Button("İzin olarak", systemImage: "checkmark") { add(b, draft: false) }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            if !drafts.isEmpty {
                Section("Taslak izinler") {
                    ForEach(drafts) { l in
                        HStack {
                            VStack(alignment: .leading) {
                                Text("\(l.start.shortTurkish) – \(l.end.shortTurkish)")
                                Text("\(DayCount.text(calc.chargeableDays(l.record))) gün · \(l.note)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Kesinleştir") { l.isDraft = false; try? context.save() }.buttonStyle(.bordered)
                        }
                    }
                    .onDelete { idx in idx.map { drafts[$0] }.forEach { context.delete($0) } }
                }
            }
        }
        .navigationTitle("Yıl planı \(String(year))")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Önceki yıl", systemImage: "chevron.left") { year -= 1 }
                Button("Sonraki yıl", systemImage: "chevron.right") { year += 1 }
                Button("PDF", systemImage: "square.and.arrow.up") { exportPDF(cal, bridges: bridges) }
            }
        }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
    }

    private func stat(_ title: String, _ v: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(DayCount.text(v)).font(.headline.monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 3) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 9, height: 9); Text(t) }
    }

    private func add(_ b: BridgeSuggestion, draft: Bool) {
        let l = LeaveEntry(start: b.leaveStart, end: b.leaveEnd, type: .annual, note: "Köprü: \(b.holidayName)")
        l.isDraft = draft
        context.insert(l)
        try? context.save()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
    }

    private func exportPDF(_ cal: WorkCalendar, bridges: [BridgeSuggestion]) {
        let grid = YearPlanGrid(year: year, calendar: cal, leaves: leaves, bridges: bridges)
            .frame(width: 520).padding(8).background(Color.white).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: grid)
        renderer.scale = 2
        let calc = LeaveCalculator(policy: LeaveData.policy(), calendar: cal)
        let rows = leaves.filter { $0.start.year == year || $0.end.year == year }.sorted { $0.startISO < $1.startISO }.map {
            ["\($0.start.dotted) – \($0.end.dotted)", $0.type.title + ($0.isDraft ? " (taslak)" : ""),
             DayCount.text(calc.chargeableDays($0.record)), $0.note]
        }
        let name = AppGroup.defaults.string(forKey: SettingsKey.profileName) ?? ""
        if let url = try? ReportPDF.make(fileName: "Izin-plani-\(year).pdf", title: "İzin planı \(year)", subtitle: name,
                                         tables: [.init(columns: ["Tarih", "Tür", "Gün", "Not"], widths: [0.32, 0.22, 0.1, 0.36], rows: rows)],
                                         images: renderer.uiImage.map { [$0] } ?? []) {
            shared = SharedFile(url: url)
        }
    }
}

struct YearPlanGrid: View {
    let year: Int
    let calendar: WorkCalendar
    let leaves: [LeaveEntry]
    let bridges: [BridgeSuggestion]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 12) {
            ForEach(1...12, id: \.self) { m in
                VStack(alignment: .leading, spacing: 3) {
                    Text(CivilDate.turkishMonths[m - 1]).font(.caption2.weight(.semibold))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1.5), count: 7), spacing: 1.5) {
                        ForEach(CivilDate.monthGrid(year: year, month: m), id: \.self) { day in
                            if day.month == m {
                                cell(day)
                            } else {
                                Color.clear.aspectRatio(1, contentMode: .fit)
                            }
                        }
                    }
                }
            }
        }
    }

    private func cell(_ day: CivilDate) -> some View {
        let leave = leaves.first { $0.start <= day && $0.end >= day }
        let bridge = bridges.contains { $0.leaveStart <= day && $0.leaveEnd >= day }
        let color: Color = {
            if let leave { return leave.isDraft ? Color.green.opacity(0.4) : .green }
            switch calendar.dayType(of: day) {
            case .holiday: return .red
            case .halfDayHoliday: return .pink
            case .weekend: return .teal.opacity(0.35)
            case .workedWeekend: return .orange
            case .workday: return Color.secondary.opacity(0.12)
            }
        }()
        return RoundedRectangle(cornerRadius: 1.5)
            .fill(color)
            .overlay {
                if bridge { RoundedRectangle(cornerRadius: 1.5).stroke(Color.yellow, lineWidth: 1.5) }
                if day == .today() { RoundedRectangle(cornerRadius: 1.5).stroke(Color.primary, lineWidth: 1) }
            }
            .aspectRatio(1, contentMode: .fit)
    }
}
