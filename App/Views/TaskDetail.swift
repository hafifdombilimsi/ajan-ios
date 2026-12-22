import SwiftUI
import SwiftData
import AjandaCore

/// Görev detayı: not, gün/saat, hatırlatmalar, tekrar, öncelik, etiketler, kurum, alt görevler.
struct TaskDetailSheet: View {
    @Bindable var item: AgendaItem
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\OrgEntry.shortName)]) private var orgs: [OrgEntry]
    @Query(sort: [SortDescriptor(\TagEntry.order)]) private var tags: [TagEntry]
    @Query private var subtasks: [SubTask]
    @Query private var allSeries: [RecurringSeries]
    @State private var newSubtask = ""
    @State private var editingSeries: RecurringSeries?
    @State private var makingSeries = false
    @State private var confirmDelete = false
    @Query private var orgContacts: [OrgContact]
    @Query private var orgSites: [OrgSite]
    @State private var savingTemplate = false
    @State private var templateName = ""
    @State private var templateSaved = false

    init(item: AgendaItem) {
        self.item = item
        let uid = item.uid
        _subtasks = Query(filter: #Predicate<SubTask> { $0.parentUID == uid }, sort: [SortDescriptor(\.order)])
    }

    private var series: RecurringSeries? { item.seriesUID.flatMap { s in allSeries.first { $0.uid == s } } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Başlık", text: $item.title, axis: .vertical)
                        .font(.headline)
                    TextField("Not", text: $item.detail, axis: .vertical)
                        .lineLimit(2...8)
                }

                Section {
                    DatePicker("Gün", selection: dayBinding, displayedComponents: .date)
                    Toggle("Saat", isOn: hasTimeBinding)
                    if item.minuteOfDay != nil {
                        DatePicker("Saat", selection: timeBinding, displayedComponents: .hourAndMinute)
                    }
                    Picker("Öncelik", selection: $item.priority) {
                        Text("Yok").tag(0)
                        Text("!").tag(1)
                        Text("!!").tag(2)
                        Text("!!!").tag(3)
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    RemindersEditor(offsets: $item.offsets, timed: item.minuteOfDay != nil)
                    if let s = item.snoozedUntil, s > .now {
                        LabeledContent("Ertelendi", value: s.formatted(date: .abbreviated, time: .shortened))
                    }
                } header: {
                    Text("Hatırlat")
                } footer: {
                    Text(item.minuteOfDay == nil
                         ? "Saatsiz görevde hatırlatma o günün sabahında, gün öncesi seçilirse önceki akşam gelir."
                         : "Birden fazla hatırlatma seçebilirsin.")
                }

                if item.status == .open || item.status == .waiting {
                    Section {
                        Toggle("Cevap bekliyorum", isOn: waitingBinding)
                        if item.status == .waiting {
                            DatePicker("Ne zamandan beri", selection: waitingSinceBinding, in: ...Date(), displayedComponents: .date)
                        }
                    } footer: {
                        if item.status == .waiting {
                            Text("Bu iş açık listenden çıktı. \(Prefs.waitingDays) günde bir “Cevap geldi mi?” diye hatırlatılır.")
                        }
                    }
                }

                Section("Etiketler") {
                    TagPicker(selection: tagsBinding, tags: tags)
                    Picker("Kurum", selection: orgBinding) {
                        Text("Yok").tag(String?.none)
                        ForEach(orgs) { Text($0.shortName).tag(Optional($0.shortName)) }
                    }
                }

                ContactSection(name: $item.contactName, phone: $item.contactPhone, email: $item.contactEmail,
                               orgContacts: orgContacts.filter { $0.orgShortName == item.orgShortName })

                Section {
                    AddressField(address: $item.address, lat: item.latitude, lon: item.longitude)
                    let org = orgs.first { $0.shortName == item.orgShortName }
                    let sites = orgSites.filter { $0.orgShortName == item.orgShortName && !$0.address.isEmpty }
                    if item.address.isEmpty, org.map({ !$0.address.isEmpty }) == true || !sites.isEmpty {
                        Menu("Kurum adresini kullan", systemImage: "building.2") {
                            if let org, !org.address.isEmpty {
                                Button(org.shortName) { item.address = org.address }
                            }
                            ForEach(sites) { site in
                                Button(site.name) {
                                    item.address = site.address
                                    item.latitude = site.latitude
                                    item.longitude = site.longitude
                                }
                            }
                        }
                    }
                } header: {
                    Text("Adres")
                }

                AttachmentsSection(parentUID: item.uid)

                ItemWorkSection(item: item)

                Section {
                    ForEach(subtasks) { sub in
                        SubtaskRow(sub: sub)
                    }
                    .onDelete { idx in idx.map { subtasks[$0] }.forEach { context.delete($0) } }
                    .onMove { from, to in
                        var list = subtasks
                        list.move(fromOffsets: from, toOffset: to)
                        for (i, s) in list.enumerated() { s.order = i }
                    }
                    HStack {
                        TextField("Adım ekle", text: $newSubtask)
                            .onSubmit(addSubtask)
                        Button("Ekle", systemImage: "plus.circle.fill", action: addSubtask)
                            .labelStyle(.iconOnly)
                            .disabled(newSubtask.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("Alt görevler")
                } footer: {
                    if !subtasks.isEmpty {
                        Text("\(subtasks.filter(\.done).count) / \(subtasks.count) tamamlandı")
                    }
                }

                Section("Tekrar") {
                    if let series {
                        LabeledContent("Seri", value: series.rule.summary)
                        Button("Seriyi düzenle", systemImage: "repeat") { editingSeries = series }
                        Button(series.isActive ? "Seriyi durdur" : "Seriyi sürdür",
                               systemImage: series.isActive ? "pause.circle" : "play.circle") {
                            series.isActive.toggle()
                            if series.isActive {
                                SeriesEngine.generate(series, context: context, calendar: AjanCalendar.make(context: context))
                            } else {
                                SeriesEngine.removeFuture(series, context: context, today: CivilDate.today().adding(days: 1))
                            }
                        }
                    } else {
                        Button("Tekrarlayan yap", systemImage: "repeat") { makingSeries = true }
                    }
                }

                Section {
                    Button(templateSaved ? "Şablon kaydedildi" : "Şablon olarak kaydet",
                           systemImage: templateSaved ? "checkmark" : "doc.on.doc") {
                        templateName = item.title
                        savingTemplate = true
                    }
                    .disabled(templateSaved)
                    Button("Görevi sil", systemImage: "trash", role: .destructive) { confirmDelete = true }
                }
            }
            .keyboardDone()
            .alert("Şablon adı", isPresented: $savingTemplate) {
                TextField("ör. Arıza ziyareti", text: $templateName)
                Button("Kaydet") {
                    let name = templateName.trimmingCharacters(in: .whitespaces)
                    guard !name.isEmpty else { return }
                    _ = AgendaOps.makeTemplate(from: item, name: name, context: context)
                    try? context.save()
                    templateSaved = true
                }
                Button("Vazgeç", role: .cancel) {}
            } message: {
                Text("Başlık, not, adımlar, etiketler, kurum ve kişi şablona kaydedilir. Hızlı girişte /ad yazarak kullanabilirsin.")
            }
            .environment(\.locale, Locale(identifier: "tr_TR"))
            .navigationTitle("Görev")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { finish() } }
            }
            .confirmationDialog("Görev silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Sil", role: .destructive) {
                    AgendaOps.delete(item, context: context)
                    try? context.save()
                    AppGroup.reloadWidgets()
                    NotificationScheduler.scheduleRebuild()
                    dismiss()
                }
            }
            .sheet(item: $editingSeries) { SeriesEditor(series: $0) }
            .sheet(isPresented: $makingSeries) {
                RecurrenceStartSheet(day: item.day) { rule in convertToSeries(rule) }
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private func finish() {
        item.snoozedUntil = item.snoozedUntil.flatMap { $0 > .now ? $0 : nil }
        CalendarStore.shared.sync(item)
        try? context.save()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
        dismiss()
    }

    private func addSubtask() {
        let t = newSubtask.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        context.insert(SubTask(parentUID: item.uid, title: t, order: (subtasks.map(\.order).max() ?? -1) + 1))
        newSubtask = ""
    }

    private func convertToSeries(_ rule: RecurrenceRule) {
        let s = RecurringSeries(title: item.title, rule: rule, start: item.day)
        s.minuteOfDay = item.minuteOfDay
        s.orgShortName = item.orgShortName
        s.tagUIDs = item.tagUIDs
        s.reminderOffsets = item.reminderOffsets
        s.priority = item.priority
        s.detail = item.detail
        context.insert(s)
        item.seriesUID = s.uid
        SeriesEngine.generate(s, context: context, calendar: AjanCalendar.make(context: context))
        try? context.save()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
    }

    // MARK: Bağlamalar

    private var dayBinding: Binding<Date> {
        Binding { item.day.noonDate } set: { item.dayISO = CivilDate(date: $0).iso }
    }

    private var hasTimeBinding: Binding<Bool> {
        Binding { item.minuteOfDay != nil } set: { on in
            item.minuteOfDay = on ? (item.minuteOfDay ?? 9 * 60) : nil
            if on, item.offsets.isEmpty { item.offsets = ReminderOffsets.parse(Prefs.defaultReminder) }
        }
    }

    private var timeBinding: Binding<Date> {
        Binding {
            LocalMoment(day: item.day, minute: item.minuteOfDay ?? 540).date()
        } set: {
            item.minuteOfDay = LocalMoment(date: $0).minute
        }
    }

    private var waitingBinding: Binding<Bool> {
        Binding { item.status == .waiting } set: { on in
            if on { item.status = .waiting } else { AgendaOps.answerArrived(item) }
        }
    }

    private var waitingSinceBinding: Binding<Date> {
        Binding { item.waitingSince.noonDate } set: { item.waitingSinceISO = CivilDate(date: $0).iso }
    }

    private var tagsBinding: Binding<[String]> {
        Binding { item.tags } set: { item.tags = $0 }
    }

    private var orgBinding: Binding<String?> {
        Binding { item.orgShortName } set: { item.orgShortName = $0 }
    }
}

struct SubtaskRow: View {
    @Bindable var sub: SubTask

    var body: some View {
        HStack {
            Button {
                withAnimation(.snappy) { sub.done.toggle() }
            } label: {
                Image(systemName: sub.done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(sub.done ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            TextField("Adım", text: $sub.title)
                .strikethrough(sub.done)
                .foregroundStyle(sub.done ? .secondary : .primary)
        }
    }
}

/// Hazır ve özel hatırlatma süreleri, çoklu seçim.
struct RemindersEditor: View {
    @Binding var offsets: [Int]
    let timed: Bool
    @State private var addingCustom = false
    @State private var customValue = 2
    @State private var customUnit = 60

    private var presets: [Int] { timed ? ReminderOffsets.presets : [0, 1440, 2880] }

    var body: some View {
        let all = Array(Set(presets + offsets)).sorted()
        ForEach(all, id: \.self) { m in
            Button {
                if offsets.contains(m) { offsets.removeAll { $0 == m } } else { offsets.append(m) }
            } label: {
                HStack {
                    Text(timed ? ReminderOffsets.title(m) : (m == 0 ? "O gün sabah" : ReminderOffsets.title(m)))
                        .foregroundStyle(.primary)
                    Spacer()
                    if offsets.contains(m) { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                }
            }
        }
        if timed {
            if addingCustom {
                HStack {
                    Stepper("\(customValue)", value: $customValue, in: 1...99)
                    Picker("", selection: $customUnit) {
                        Text("dk").tag(1)
                        Text("saat").tag(60)
                        Text("gün").tag(1440)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                }
                Button("Özel süreyi ekle", systemImage: "plus") {
                    let m = customValue * customUnit
                    if !offsets.contains(m) { offsets.append(m) }
                    addingCustom = false
                }
            } else {
                Button("Özel süre…", systemImage: "slider.horizontal.3") { addingCustom = true }
            }
        }
    }
}

/// Etiket çipleri, çoklu seçim.
struct TagPicker: View {
    @Binding var selection: [String]
    let tags: [TagEntry]

    var body: some View {
        if tags.isEmpty {
            Text("Etiket yok. Ayarlar'dan ekleyebilirsin.").foregroundStyle(.secondary)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags) { tag in
                        let on = selection.contains(tag.uid)
                        Button {
                            if on { selection.removeAll { $0 == tag.uid } } else { selection.append(tag.uid) }
                        } label: {
                            Label(tag.name, systemImage: tag.symbol)
                                .font(.subheadline)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Color(hex: tag.colorHex).opacity(on ? 0.25 : 0.08), in: Capsule())
                                .foregroundStyle(on ? Color(hex: tag.colorHex) : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Tekrar

/// Tekrar kuralı düzenleyici (form bölümleri).
struct RecurrenceEditor: View {
    @Binding var rule: RecurrenceRule
    let start: CivilDate

    var body: some View {
        Section("Tekrar") {
            Picker("Sıklık", selection: kindBinding) {
                Text("Her gün").tag(RecurrenceRule.Kind.daily)
                Text("Her iş günü").tag(RecurrenceRule.Kind.workdays)
                Text("Haftalık").tag(RecurrenceRule.Kind.weekly)
                Text("Ayın günü").tag(RecurrenceRule.Kind.monthlyDay)
                Text("Ayın haftası").tag(RecurrenceRule.Kind.monthlyWeekday)
                Text("Ayın son iş günü").tag(RecurrenceRule.Kind.monthlyLastWorkday)
                Text("Yıllık").tag(RecurrenceRule.Kind.yearly)
            }
            switch rule.kind {
            case .daily:
                Stepper("\(rule.interval) günde bir", value: $rule.interval, in: 1...30)
            case .weekly:
                Stepper(rule.interval == 1 ? "Her hafta" : "\(rule.interval) haftada bir", value: $rule.interval, in: 1...8)
                HStack(spacing: 6) {
                    ForEach(Weekday.mondayFirst, id: \.self) { wd in
                        let on = rule.weekdays.contains(wd)
                        Button(String(wd.turkishName.prefix(2))) {
                            if on { rule.weekdays.removeAll { $0 == wd } } else { rule.weekdays.append(wd) }
                        }
                        .buttonStyle(.bordered)
                        .tint(on ? .accentColor : .secondary)
                        .font(.caption)
                    }
                }
            case .monthlyDay:
                Stepper(rule.interval == 1 ? "Her ay" : "\(rule.interval) ayda bir", value: $rule.interval, in: 1...12)
                Picker("Gün", selection: $rule.dayOfMonth) {
                    ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                    Text("Son gün").tag(-1)
                }
            case .monthlyWeekday:
                Stepper(rule.interval == 1 ? "Her ay" : "\(rule.interval) ayda bir", value: $rule.interval, in: 1...12)
                Picker("Hafta", selection: $rule.ordinal) {
                    Text("İlk").tag(1); Text("İkinci").tag(2); Text("Üçüncü").tag(3); Text("Dördüncü").tag(4); Text("Son").tag(-1)
                }
                Picker("Gün", selection: $rule.weekday) {
                    ForEach(Weekday.mondayFirst, id: \.self) { Text($0.turkishName).tag($0) }
                }
            case .monthlyLastWorkday, .workdays:
                EmptyView()
            case .yearly:
                Picker("Ay", selection: $rule.month) {
                    ForEach(1...12, id: \.self) { Text(CivilDate.turkishMonths[$0 - 1]).tag($0) }
                }
                Picker("Gün", selection: $rule.dayOfMonth) {
                    ForEach(1...31, id: \.self) { Text("\($0)").tag($0) }
                }
            }
            if rule.kind != .workdays && rule.kind != .monthlyLastWorkday {
                Picker("Tatile denk gelirse", selection: $rule.holidayShift) {
                    ForEach(RecurrenceRule.HolidayShift.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
        }
        Section {
            Picker("Bitiş", selection: endBinding) {
                Text("Hiç").tag(0)
                Text("Tarihte").tag(1)
                Text("Tekrar sayısı").tag(2)
            }
            if rule.endDate != nil {
                DatePicker("Son gün", selection: endDateBinding, displayedComponents: .date)
            }
            if let c = rule.count {
                Stepper("\(c) kez", value: Binding { c } set: { rule.count = $0 }, in: 1...500)
            }
        } footer: {
            Text(preview)
        }
    }

    private var preview: String {
        let next = rule.occurrences(start: start, from: max(start, .today()), through: CivilDate.today().adding(days: 120),
                                    calendar: WorkCalendar())
            .prefix(4).map { "\($0.day) \($0.monthName) \($0.weekday.turkishName)" }
        return rule.summary + (next.isEmpty ? "" : ". Sıradaki: " + next.joined(separator: ", "))
    }

    private var kindBinding: Binding<RecurrenceRule.Kind> {
        Binding { rule.kind } set: { k in
            rule.kind = k
            switch k {
            case .weekly where rule.weekdays.isEmpty: rule.weekdays = [start.weekday]
            case .monthlyDay: rule.dayOfMonth = start.day
            case .monthlyWeekday: rule.weekday = start.weekday; rule.ordinal = min(4, (start.day - 1) / 7 + 1)
            case .yearly: rule.month = start.month; rule.dayOfMonth = start.day
            default: break
            }
        }
    }

    private var endBinding: Binding<Int> {
        Binding { rule.endDate != nil ? 1 : (rule.count != nil ? 2 : 0) } set: { v in
            rule.endDate = v == 1 ? (rule.endDate ?? start.adding(days: 90)) : nil
            rule.count = v == 2 ? (rule.count ?? 10) : nil
        }
    }

    private var endDateBinding: Binding<Date> {
        Binding { (rule.endDate ?? start).noonDate } set: { rule.endDate = CivilDate(date: $0) }
    }
}

/// Var olan görevi tekrarlayan yapmak için kural seçimi.
struct RecurrenceStartSheet: View {
    let day: CivilDate
    let onSave: (RecurrenceRule) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rule: RecurrenceRule

    init(day: CivilDate, onSave: @escaping (RecurrenceRule) -> Void) {
        self.day = day
        self.onSave = onSave
        _rule = State(initialValue: .weekly([day.weekday]))
    }

    var body: some View {
        NavigationStack {
            Form { RecurrenceEditor(rule: $rule, start: day) }
                .environment(\.locale, Locale(identifier: "tr_TR"))
                .navigationTitle("Tekrar")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Kaydet") { onSave(rule); dismiss() } }
                }
        }
    }
}

/// Tekrarlayan seri: kural, saat, hatırlatma, öncelik, etiket. Kaydedince ileriki açık görevler yeniden üretilir.
struct SeriesEditor: View {
    @Bindable var series: RecurringSeries
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\TagEntry.order)]) private var tags: [TagEntry]
    @State private var rule: RecurrenceRule = .everyDay
    @State private var offsets: [Int] = []
    @State private var tagSel: [String] = []
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Başlık", text: $series.title)
                    Toggle("Saat", isOn: Binding { series.minuteOfDay != nil } set: { series.minuteOfDay = $0 ? 540 : nil })
                    if let m = series.minuteOfDay {
                        DatePicker("Saat", selection: Binding {
                            LocalMoment(day: .today(), minute: m).date()
                        } set: { series.minuteOfDay = LocalMoment(date: $0).minute }, displayedComponents: .hourAndMinute)
                    }
                    Picker("Öncelik", selection: $series.priority) {
                        Text("Yok").tag(0); Text("!").tag(1); Text("!!").tag(2); Text("!!!").tag(3)
                    }
                    .pickerStyle(.segmented)
                    Toggle("Etkin", isOn: $series.isActive)
                }
                RecurrenceEditor(rule: $rule, start: series.start)
                Section("Hatırlat") { RemindersEditor(offsets: $offsets, timed: series.minuteOfDay != nil) }
                Section("Etiketler") { TagPicker(selection: $tagSel, tags: tags) }
                Section {
                    Button("Seriyi sil", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("Kaydedince bugünden sonraki açık görevler yeni kurala göre yeniden oluşturulur; geçmiş kayıtlar korunur.")
                }
            }
            .environment(\.locale, Locale(identifier: "tr_TR"))
            .navigationTitle("Tekrarlayan iş")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                rule = series.rule
                offsets = ReminderOffsets.parse(series.reminderOffsets)
                tagSel = series.tagUIDs.split(separator: ",").map(String.init)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { context.rollback(); dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet", action: save) }
            }
            .confirmationDialog("Seri silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Seriyi ve ileriki açık görevleri sil", role: .destructive) {
                    SeriesEngine.removeFuture(series, context: context)
                    context.delete(series)
                    try? context.save()
                    AppGroup.reloadWidgets()
                    NotificationScheduler.scheduleRebuild()
                    dismiss()
                }
            }
        }
    }

    private func save() {
        series.rule = rule
        series.reminderOffsets = ReminderOffsets.format(offsets)
        series.tagUIDs = tagSel.isEmpty ? "" : "," + tagSel.joined(separator: ",") + ","
        SeriesEngine.regenerate(series, context: context, calendar: AjanCalendar.make(context: context))
        try? context.save()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
        dismiss()
    }
}
