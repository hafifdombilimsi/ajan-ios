import SwiftUI
import SwiftData
import UIKit
import EventKit
import AjandaCore

/// Gün sekmesi: üstte gün gezinmesi, altında seçili günün sayfası.
struct DayScreen: View {
    @Environment(Navigator.self) private var nav

    var body: some View {
        NavigationStack {
            DayPage(day: nav.selectedDay)
                .id(nav.selectedDay)
                .environment(nav)
                .navigationTitle(nav.selectedDay == .today() ? "Bugün" : "\(nav.selectedDay.day) \(nav.selectedDay.monthName)")
                .navigationBarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        Button("Önceki gün", systemImage: "chevron.left") { nav.selectedDay = nav.selectedDay.adding(days: -1) }
                        Button("Sonraki gün", systemImage: "chevron.right") { nav.selectedDay = nav.selectedDay.adding(days: 1) }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if nav.selectedDay != .today() {
                            Button("Bugün") { nav.selectedDay = .today() }
                        }
                    }
                }
        }
    }
}

/// Bir günün ajanda sayfası. Hafta/Ay ekranlarından da açılır.
struct DayPage: View {
    let day: CivilDate

    @Environment(\.modelContext) private var context
    @Query private var items: [AgendaItem]
    @Query private var notes: [DayNote]
    @Query private var orgs: [OrgEntry]
    @Query private var worked: [WorkedWeekend]
    @Query(sort: [SortDescriptor(\TagEntry.order)]) private var tags: [TagEntry]
    @Query private var subtasks: [SubTask]
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""

    @Environment(Navigator.self) private var nav
    @Query(sort: [SortDescriptor(\Habit.order)]) private var habits: [Habit]
    @Query private var habitChecks: [HabitCheck]
    @Query private var scans: [PageScan]
    @Query private var overtime: [OvertimeEntry]
    @Query(sort: [SortDescriptor(\TaskTemplate.useCount, order: .reverse), SortDescriptor(\TaskTemplate.order)])
    private var templates: [TaskTemplate]
    @Query private var personalDates: [PersonalDate]
    @Query private var bills: [Bill]
    @Query private var billPayments: [BillPayment]
    @Query private var vehicleDates: [VehicleDate]
    @Query private var orgAssets: [OrgAsset]
    @Query(filter: #Predicate<AgendaItem> { $0.statusRaw == "waiting" }) private var waiting: [AgendaItem]
    @AppStorage(SettingsKey.personalStrip, store: AppGroup.defaults) private var personalStrip = true
    @AppStorage(SettingsKey.calendarEnabled, store: AppGroup.defaults) private var calendarEnabled = false
    @AppStorage(SettingsKey.waterGoal, store: AppGroup.defaults) private var waterGoal = 7
    @AppStorage(SettingsKey.tagFilter, store: AppGroup.defaults) private var tagFilter = ""
    @AppStorage(SettingsKey.focusActive, store: AppGroup.defaults) private var focusActive = false
    @AppStorage(SettingsKey.carryMode, store: AppGroup.defaults) private var carryModeRaw = CarryMode.ask.rawValue
    @AppStorage(SettingsKey.askedNotificationPermission, store: AppGroup.defaults) private var askedPermission = false

    @State private var entry = ""
    @State private var noteText = ""
    @State private var showingScanner = false
    @State private var reviewingScan: PageScan?
    @State private var openItem: AgendaItem?
    @State private var missed: [AgendaItem] = []
    @State private var showMissed = false
    @State private var focusOverride = false
    @State private var needsPermission = false
    @State private var editingOvertime: OvertimeEntry?
    @State private var addingOvertime = false
    @State private var pickingTemplate = false
    @State private var addingExpense = false
    @State private var workLogFor: AgendaItem?
    @FocusState private var entryFocused: Bool
    private let calendarStore = CalendarStore.shared

    init(day: CivilDate) {
        self.day = day
        let iso = day.iso
        _items = Query(filter: #Predicate<AgendaItem> { $0.dayISO == iso }, sort: [SortDescriptor(\.order)])
        _notes = Query(filter: #Predicate<DayNote> { $0.dayISO == iso })
        _habitChecks = Query(filter: #Predicate<HabitCheck> { $0.dayISO == iso })
        _scans = Query(filter: #Predicate<PageScan> { $0.dayISO == iso }, sort: [SortDescriptor(\.createdAt)])
        _overtime = Query(filter: #Predicate<OvertimeEntry> { $0.dayISO == iso }, sort: [SortDescriptor(\.createdAt)])
    }

    private var calendar: WorkCalendar { makeWorkCalendar(disabledCategories: disabledCategories, workedWeekends: worked) }

    /// Etiket çipi ve odak modu filtresi
    private var activeFilter: TagFilter? {
        if !tagFilter.isEmpty { return TagFilter(tagUIDs: [tagFilter], includeUntagged: false) }
        if focusActive, !focusOverride { return Prefs.focusFilter }
        return nil
    }

    private var visible: [AgendaItem] {
        guard let f = activeFilter else { return items }
        return items.filter { f.allows($0) }
    }

    private var untimed: [AgendaItem] {
        visible.filter { $0.minuteOfDay == nil }
            .sorted { a, b in
                let pa = a.status == .open ? a.priority : -1, pb = b.status == .open ? b.priority : -1
                return pa != pb ? pa > pb : a.order < b.order
            }
    }
    private var openCount: Int { items.filter { $0.status == .open }.count }
    private var progress: [String: (Int, Int)] {
        var d: [String: (Int, Int)] = [:]
        let uids = Set(items.map(\.uid))
        for s in subtasks where uids.contains(s.parentUID) {
            let v = d[s.parentUID] ?? (0, 0)
            d[s.parentUID] = (v.0 + (s.done ? 1 : 0), v.1 + 1)
        }
        return d
    }

    private enum Slot: Identifiable {
        case item(AgendaItem)
        case event(EKEvent, Int)
        var id: String {
            switch self {
            case .item(let i): "i-" + i.uid
            case .event(let e, _): "e-" + (e.eventIdentifier ?? UUID().uuidString)
            }
        }
        var minute: Int {
            switch self {
            case .item(let i): i.minuteOfDay ?? 0
            case .event(_, let m): m
            }
        }
    }

    var body: some View {
        let events = calendarEnabled ? calendarStore.events(on: day) : []
        let timedEvents = events.filter { !$0.isAllDay }
        let slots: [Slot] = (visible.filter { $0.minuteOfDay != nil }.map { Slot.item($0) }
            + timedEvents.compactMap { e in calendarStore.startMinute(e, on: day).map { Slot.event(e, $0) } })
            .sorted { $0.minute < $1.minute }
        let prog = progress
        let tagMap = Dictionary(tags.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        let cal = calendar
        let _ = (personalDates.count, bills.count, billPayments.count, vehicleDates.count, orgAssets.count)
        let personal = personalStrip ? PersonalAgenda.events(from: day, through: day, context: context, calendar: cal) : []
        let workedToday = worked.contains { $0.dayISO == day.iso }
        List {
            Section {
                DayHeader(day: day, calendar: cal, openCount: openCount, total: items.count)
                if cal.isWeekend(day) {
                    Toggle("Bu gün çalıştım", isOn: workedBinding)
                }
            }

            if !personal.isEmpty {
                Section {
                    ForEach(personal) { PersonalEventRow(event: $0) }
                }
            }

            if !overtime.isEmpty || workedToday || (!cal.isWorkday(day) && !cal.holidays.holidays(on: day).filter { $0.kind != .observance }.isEmpty) {
                Section("Mesai") {
                    OvertimeDaySection(day: day, entries: overtime, editing: $editingOvertime, adding: $addingOvertime)
                }
            }

            if needsPermission {
                Section {
                    PermissionCard {
                        Task {
                            await NotificationScheduler.requestAuthorization()
                            needsPermission = false
                        }
                    } onDismiss: {
                        askedPermission = true
                        needsPermission = false
                    }
                }
            }

            if day == .today(), !missed.isEmpty, carryModeRaw == CarryMode.ask.rawValue {
                Section {
                    MissedCard(items: missed, expanded: $showMissed) {
                        CarryOver.carryMissed(context: context)
                        refreshMissed()
                        AppGroup.reloadWidgets()
                        NotificationScheduler.scheduleRebuild()
                    } onSingle: { item, action in
                        handleMissed(item, action)
                    }
                }
            }

            if day == .today(), !waiting.isEmpty {
                Section { WaitingLinkRow(items: waiting) }
            }

            if !tags.isEmpty {
                Section {
                    TagFilterBar(tags: tags, selection: $tagFilter, focusName: focusActive && !focusOverride ? Prefs.focusFilter?.name : nil) {
                        focusOverride = true
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }

            if !slots.isEmpty {
                Section("Saatli") {
                    ForEach(slots) { slot in
                        switch slot {
                        case .item(let item):
                            ItemRow(item: item, orgs: orgs, tags: tagMap, progress: prog[item.uid],
                                    conflict: item.minuteOfDay.flatMap { calendarStore.conflict(minute: $0, on: day, events: timedEvents) }?.title,
                                    onOpen: { openItem = item }, onCompleted: suggestWorkLog)
                        case .event(let e, _):
                            EventRow(event: e) { convert($0) }
                        }
                    }
                }
            }

            Section(slots.isEmpty ? "Yapılacaklar" : "Saatsiz") {
                if untimed.isEmpty && slots.isEmpty {
                    Text(day < .today() ? "Bu gün kayıt yok." : (activeFilter != nil ? "Bu filtrede görev yok." : "Görev yok, ajan izinde."))
                        .foregroundStyle(.secondary)
                }
                ForEach(untimed) { item in
                    ItemRow(item: item, orgs: orgs, tags: tagMap, progress: prog[item.uid],
                            onOpen: { openItem = item }, onCompleted: suggestWorkLog)
                }
                .onMove(perform: move)
            }

            if calendarEnabled {
                CalendarEventsSection(day: day, allDayOnly: true) { convert($0) }
            }

            Section("Günün notu") {
                TextField("Not yaz…", text: $noteText, axis: .vertical)
                    .lineLimit(3...12)
                    .onChange(of: noteText) { saveNote() }
            }

            Section {
                WaterRow(glasses: waterBinding, goal: waterGoal)
                if !habits.isEmpty {
                    HabitRow(habits: habits, checks: habitChecks, day: day)
                }
            } header: {
                Text("Su ve alışkanlıklar")
            }

            Section {
                ForEach(scans) { scan in
                    Button { reviewingScan = scan } label: { ScanThumbnailRow(scan: scan) }
                        .buttonStyle(.plain)
                }
                .onDelete { idx in idx.map { scans[$0] }.forEach { context.delete($0) } }
                Button("Ajanda sayfasını tara", systemImage: "doc.viewfinder") { showingScanner = true }
                    .disabled(!DocumentScanner.isSupported)
            } header: {
                Text("Fiziksel ajanda")
            } footer: {
                Text("Sayfayı tara, el yazısı metne çevrilsin, istediğin satırları göreve dönüştür.")
            }
        }
        .listStyle(.insetGrouped)
        .keyboardDone()
        .safeAreaInset(edge: .bottom) { quickEntryBar }
        .onAppear {
            noteText = notes.first?.text ?? ""
            refreshMissed()
            if nav.focusQuickAdd {
                nav.focusQuickAdd = false
                entryFocused = true
            }
        }
        .task {
            if !askedPermission {
                needsPermission = await NotificationScheduler.authorizationStatus() == .notDetermined
            }
        }
        .onChange(of: nav.focusQuickAdd) { _, on in
            if on { nav.focusQuickAdd = false; entryFocused = true }
        }
        .fullScreenCover(isPresented: $showingScanner) {
            DocumentScanner { images in
                showingScanner = false
                Task { await importScans(images) }
            } onCancel: {
                showingScanner = false
            }
            .ignoresSafeArea()
        }
        .sheet(item: $reviewingScan) { scan in
            ScanReviewSheet(scan: scan, day: day, orgs: orgs, nextOrder: (items.map(\.order).max() ?? 0) + 1)
        }
        .sheet(item: $openItem) { TaskDetailSheet(item: $0) }
        .sheet(item: $editingOvertime) { OvertimeEditor(day: day, entry: $0) }
        .sheet(isPresented: $addingOvertime) { OvertimeEditor(day: day, entry: nil) }
        .sheet(isPresented: $pickingTemplate) {
            TemplatePickerSheet(day: day) { item in
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    openItem = item
                }
            }
        }
        .sheet(isPresented: $addingExpense) { ExpenseEditor(expense: nil, preset: ExpensePreset(day: day)) }
        .sheet(item: $workLogFor) { WorkLogSheet(item: $0, log: nil) }
    }

    /// Görev bitince iş kaydı öner (ayara göre).
    private func suggestWorkLog(_ item: AgendaItem) {
        switch Prefs.workLogPrompt {
        case .never: return
        case .orgOnly: guard item.orgShortName != nil else { return }
        case .always: break
        }
        let uid = item.uid
        let has = ((try? context.fetchCount(FetchDescriptor<WorkLog>(predicate: #Predicate { $0.itemUID == uid }))) ?? 0) > 0
        if !has { workLogFor = item }
    }

    /// "/arıza EGM yarın" → eşleşen şablon
    private var templateMatch: (TaskTemplate, String)? {
        guard let parts = TemplateEntry.split(entry),
              let i = TemplateEntry.match(parts.name, names: templates.map(\.name)) else { return nil }
        return (templates[i], parts.rest)
    }

    // MARK: Hızlı giriş

    private var parsed: [ParsedTask] { NaturalEntry.parse(entry, today: day) }

    private var quickEntryBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if entryFocused, entry.hasPrefix("/") {
                templateHint.padding(.horizontal, 16)
            } else if entryFocused, let p = parsed.first, ParsePreview.hasInfo(p, defaultDay: day) {
                ParsePreview(task: p, count: parsed.count, defaultDay: day, tags: tags)
                    .padding(.horizontal, 16)
            }
            HStack(spacing: 8) {
                Menu {
                    Button("Şablondan ekle", systemImage: "doc.on.doc") { pickingTemplate = true }
                    Button("Mesai ekle", systemImage: "clock.badge.checkmark") { addingOvertime = true }
                    Button("Masraf ekle", systemImage: "turkishlirasign.circle") { addingExpense = true }
                } label: {
                    Image(systemName: "plus.circle").font(.title3)
                }
                TextField("Görev ekle  ·  yarın 9:00 toplantı !! #iş  ·  /şablon", text: $entry, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($entryFocused)
                    .submitLabel(.done)
                    .onSubmit(addEntries)
                Button("Ekle", systemImage: "arrow.up.circle.fill", action: addEntries)
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .disabled(entry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private var templateHint: some View {
        if case let (t, rest)? = templateMatch {
            Label("Şablon: \(t.name)" + (rest.isEmpty ? "" : " · \(rest)") + (t.steps.isEmpty ? "" : " · \(t.steps.count) adım"),
                  systemImage: "doc.on.doc")
                .font(.caption).padding(8).glassEffect(.regular, in: .rect(cornerRadius: 12))
        } else if !templates.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(templates.prefix(8)) { t in
                        Button(t.name) { entry = "/" + (t.name.split(separator: " ").first.map(String.init) ?? t.name) + " " }
                            .font(.caption).buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private func addEntries() {
        if case let (t, rest)? = templateMatch {
            if let item = AgendaOps.create(template: t, rest: rest, defaultDay: day, context: context,
                                           startOrder: (items.map(\.order).max() ?? 0) + 1) {
                if item.minuteOfDay != nil { calendarStore.sync(item) }
                entry = ""
                try? context.save()
                AppGroup.reloadWidgets()
                NotificationScheduler.scheduleRebuild()
                if item.day != day { nav.toast = "\(item.title) → \(item.day.shortTurkish)" }
            }
            return
        }
        let list = parsed
        guard !list.isEmpty else { return }
        let created = AgendaOps.create(list, defaultDay: day, context: context,
                                       startOrder: (items.map(\.order).max() ?? 0) + 1)
        for item in created where item.minuteOfDay != nil { calendarStore.sync(item) }
        entry = ""
        try? context.save()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
        if let other = created.first?.day, other != day, created.allSatisfy({ $0.day == other }) {
            nav.toast = "\(created.count == 1 ? created[0].title : "\(created.count) görev") → \(other.shortTurkish)"
        }
        if created.contains(where: { $0.minuteOfDay != nil || !$0.reminderOffsets.isEmpty }), !askedPermission {
            Task { await NotificationScheduler.requestAuthorization() }
        }
    }

    /// Takvim etkinliğinden hazırlık görevi.
    private func convert(_ e: EKEvent) {
        let minute = e.isAllDay ? nil : calendarStore.startMinute(e, on: day)
        let item = AgendaItem(title: e.title ?? "Etkinlik", day: day, minuteOfDay: minute, order: (items.map(\.order).max() ?? 0) + 1)
        item.calendarEventID = e.eventIdentifier.map { "in:" + $0 }
        if minute != nil { item.offsets = ReminderOffsets.parse(Prefs.defaultReminder) }
        context.insert(item)
        try? context.save()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
        openItem = item
    }

    private func refreshMissed() {
        missed = day == .today() ? CarryOver.missed(context: context) : []
    }

    private func handleMissed(_ item: AgendaItem, _ action: MissedCard.Action) {
        switch action {
        case .today: AgendaOps.move(item, to: day, context: context, carried: true)
        case .cancel: item.status = .cancelled
        case .done: item.status = .done
        }
        try? context.save()
        refreshMissed()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
    }

    private func importScans(_ images: [UIImage]) async {
        let words = orgs.map(\.shortName) + ["KOM", "arıza", "keşif", "upgrade", "müdahale"]
        for image in images {
            let text = await TextRecognizer.recognize(image, customWords: words)
            let data = image.jpegData(compressionQuality: 0.6)
            let scan = PageScan(day: day, imageData: data, ocrText: text)
            context.insert(scan)
            reviewingScan = scan
        }
    }

    private var waterBinding: Binding<Int> {
        Binding {
            notes.first?.water ?? 0
        } set: { value in
            if let note = notes.first {
                note.water = value
            } else {
                let note = DayNote(day: day)
                note.water = value
                context.insert(note)
            }
        }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var list = untimed
        list.move(fromOffsets: source, toOffset: destination)
        for (i, item) in list.enumerated() { item.order = i }
    }

    // MARK: Not ve çalışılan gün

    private func saveNote() {
        if let note = notes.first {
            note.text = noteText
            note.updatedAt = Date()
        } else if !noteText.isEmpty {
            context.insert(DayNote(day: day, text: noteText))
        }
    }

    private var workedBinding: Binding<Bool> {
        Binding {
            worked.contains { $0.dayISO == day.iso }
        } set: { on in
            if on {
                context.insert(WorkedWeekend(day: day))
                if overtime.isEmpty { addingOvertime = true }
            } else {
                for w in worked where w.dayISO == day.iso { context.delete(w) }
            }
        }
    }
}

struct DayHeader: View {
    let day: CivilDate
    let calendar: WorkCalendar
    let openCount: Int
    let total: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.weekday.turkishName).font(.title3.weight(.semibold))
                Spacer()
                Text("Hafta \(day.isoWeek)").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                DayBadge(type: calendar.dayType(of: day))
                if total > 0 {
                    Text(openCount == 0 ? "Görev tamam." : "\(openCount) / \(total) açık")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(calendar.holidays.holidays(on: day).filter { $0.kind == .observance }) { h in
                Label(h.name, systemImage: "sparkles").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Tek görev satırı: daire → tamamla; metne dokun → detay; kaydır → taşı / iptal / sil.
struct ItemRow: View {
    @Bindable var item: AgendaItem
    let orgs: [OrgEntry]
    var tags: [String: TagEntry] = [:]
    var progress: (Int, Int)?
    var conflict: String?
    var onOpen: (() -> Void)?
    var onCompleted: ((AgendaItem) -> Void)? = nil
    @Environment(\.modelContext) private var context

    private var org: OrgEntry? { orgs.first { $0.shortName == item.orgShortName } }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.snappy) { AgendaOps.toggle(item) }
                AppGroup.reloadWidgets()
                NotificationScheduler.scheduleRebuild()
                if item.status == .done { onCompleted?(item) }
            } label: {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(item.status == .done ? Color.accentColor : (item.priority >= 3 && item.status == .open ? .red : .secondary))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)

            Button { onOpen?() } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if let mark = item.priorityMark, item.status == .open {
                            Text(mark).fontWeight(.heavy).foregroundStyle(PriorityStyle.color(item.priority))
                        }
                        Text(item.title)
                            .strikethrough(item.status == .cancelled || item.status == .moved)
                            .foregroundStyle(item.status == .open ? .primary : .secondary)
                    }
                    meta
                    if let p = progress, p.1 > 0 {
                        ProgressView(value: Double(p.0), total: Double(p.1))
                            .tint(p.0 == p.1 ? .green : .accentColor)
                            .frame(maxWidth: 120)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .swipeActions(edge: .trailing) {
            Button("Sil", systemImage: "trash", role: .destructive) {
                AgendaOps.delete(item, context: context)
                NotificationScheduler.scheduleRebuild()
            }
            Button("İptal", systemImage: "xmark") { item.status = .cancelled; NotificationScheduler.scheduleRebuild() }.tint(.gray)
        }
        .swipeActions(edge: .leading) {
            Button("Yarına taşı", systemImage: "arrow.right") { move(to: item.day.adding(days: 1)) }.tint(.orange)
            waitingButton.tint(.indigo)
        }
        .contextMenu {
            Button("Ayrıntılar", systemImage: "info.circle") { onOpen?() }
            Button("Yarına taşı", systemImage: "arrow.right") { move(to: item.day.adding(days: 1)) }
            waitingButton
            Button("Pazartesiye taşı", systemImage: "calendar") { move(to: item.day.startOfWeek.adding(days: 7)) }
            Menu("Öncelik", systemImage: "exclamationmark") {
                Button("Yok") { item.priority = 0 }
                Button("!") { item.priority = 1 }
                Button("!!") { item.priority = 2 }
                Button("!!!") { item.priority = 3 }
            }
            Button("İptal et", systemImage: "xmark") { item.status = .cancelled; NotificationScheduler.scheduleRebuild() }
            Button("Sil", systemImage: "trash", role: .destructive) {
                AgendaOps.delete(item, context: context)
                NotificationScheduler.scheduleRebuild()
            }
        }
    }

    @ViewBuilder
    private var waitingButton: some View {
        if item.status == .waiting {
            Button("Cevap geldi", systemImage: "envelope.open") { WaitingActions.answered(item, context: context) }
        } else if item.status == .open {
            Button("Cevap bekliyorum", systemImage: "hourglass") { WaitingActions.start(item, context: context) }
        }
    }

    private var meta: some View {
        HStack(spacing: 6) {
            if let t = item.timeText { Text(t).monospacedDigit() }
            if let org {
                Text(org.shortName)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Color(hex: org.colorHex).opacity(0.18), in: Capsule())
                    .foregroundStyle(Color(hex: org.colorHex))
            }
            ForEach(item.tags.compactMap { tags[$0] }) { tag in
                Image(systemName: tag.symbol).foregroundStyle(Color(hex: tag.colorHex))
            }
            if !item.reminderOffsets.isEmpty && item.status == .open {
                Label("\(item.offsets.count)", systemImage: "bell.fill").labelStyle(.titleAndIcon)
            }
            if item.seriesUID != nil { Image(systemName: "repeat") }
            if !item.contactName.isEmpty || !item.contactPhone.isEmpty { Image(systemName: "person.crop.circle") }
            if !item.address.isEmpty { Image(systemName: "mappin.and.ellipse") }
            if let p = progress, p.1 > 0 { Text("\(p.0)/\(p.1)").monospacedDigit() }
            if let from = item.movedFromISO, let d = CivilDate(iso: from) {
                Label("\(d.day) \(d.monthName)'dan", systemImage: "arrow.turn.down.right")
            }
            if item.carriedCount >= 3 && item.status == .open {
                Text("\(item.carriedCount) kez taşındı").foregroundStyle(.orange)
            }
            if item.status == .moved { Text("ertelendi") }
            if item.status == .waiting {
                Text("\(WaitingPlanner.durationText(since: item.waitingSince, today: .today())) cevap bekliyor").foregroundStyle(.indigo)
            }
            if let conflict, item.status == .open {
                Label(conflict, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).lineLimit(1)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var icon: String {
        switch item.status {
        case .open: "circle"
        case .done: "checkmark.circle.fill"
        case .moved: "arrow.right.circle"
        case .cancelled: "xmark.circle"
        case .waiting: "hourglass"
        }
    }

    private func move(to target: CivilDate) {
        AgendaOps.move(item, to: target, context: context)
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
    }
}

enum PriorityStyle {
    static func color(_ p: Int) -> Color {
        switch p {
        case 3: .red
        case 2: .orange
        case 1: .yellow
        default: .secondary
        }
    }
}
