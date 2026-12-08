import SwiftUI
import SwiftData
import UIKit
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
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""

    @Environment(Navigator.self) private var nav
    @Query(sort: [SortDescriptor(\Habit.order)]) private var habits: [Habit]
    @Query private var habitChecks: [HabitCheck]
    @Query private var scans: [PageScan]
    @AppStorage(SettingsKey.calendarEnabled, store: AppGroup.defaults) private var calendarEnabled = false
    @AppStorage(SettingsKey.waterGoal, store: AppGroup.defaults) private var waterGoal = 7

    @State private var entry = ""
    @State private var noteText = ""
    @State private var showingScanner = false
    @State private var reviewingScan: PageScan?
    @FocusState private var entryFocused: Bool

    init(day: CivilDate) {
        self.day = day
        let iso = day.iso
        _items = Query(filter: #Predicate<AgendaItem> { $0.dayISO == iso }, sort: [SortDescriptor(\.order)])
        _notes = Query(filter: #Predicate<DayNote> { $0.dayISO == iso })
        _habitChecks = Query(filter: #Predicate<HabitCheck> { $0.dayISO == iso })
        _scans = Query(filter: #Predicate<PageScan> { $0.dayISO == iso }, sort: [SortDescriptor(\.createdAt)])
    }

    private var calendar: WorkCalendar { makeWorkCalendar(disabledCategories: disabledCategories, workedWeekends: worked) }
    private var timed: [AgendaItem] { items.filter { $0.minuteOfDay != nil }.sorted { ($0.minuteOfDay ?? 0) < ($1.minuteOfDay ?? 0) } }
    private var untimed: [AgendaItem] { items.filter { $0.minuteOfDay == nil } }
    private var openCount: Int { items.filter { $0.status == .open }.count }

    var body: some View {
        List {
            Section {
                DayHeader(day: day, calendar: calendar, openCount: openCount, total: items.count)
                if calendar.isWeekend(day) {
                    Toggle("Bu gün çalıştım", isOn: workedBinding)
                }
            }

            if !timed.isEmpty {
                Section("Saatli") {
                    ForEach(timed) { ItemRow(item: $0, orgs: orgs) }
                }
            }

            Section(timed.isEmpty ? "Yapılacaklar" : "Saatsiz") {
                if untimed.isEmpty && timed.isEmpty {
                    Text(day < .today() ? "Bu gün kayıt yok." : "Görev yok, ajan izinde.")
                        .foregroundStyle(.secondary)
                }
                ForEach(untimed) { ItemRow(item: $0, orgs: orgs) }
                    .onMove(perform: move)
            }

            if calendarEnabled {
                CalendarEventsSection(day: day)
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
        .safeAreaInset(edge: .bottom) { quickEntryBar }
        .onAppear {
            noteText = notes.first?.text ?? ""
            if nav.focusQuickAdd {
                nav.focusQuickAdd = false
                entryFocused = true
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
    }

    // MARK: Hızlı giriş

    private var quickEntryBar: some View {
        HStack(spacing: 8) {
            TextField("Görev ekle  ·  KOM: Kars, Ardahan", text: $entry, axis: .vertical)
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
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }

    private func addEntries() {
        let titles = QuickEntryParser.titles(from: entry)
        guard !titles.isEmpty else { return }
        let matcher = OrganizationMatcher(organizations: orgs.map(\.organization))
        var order = (items.map(\.order).max() ?? 0) + 1
        for title in titles {
            let item = AgendaItem(title: title, day: day,
                                  minuteOfDay: QuickEntryParser.timeOfDay(in: title),
                                  orgShortName: matcher.match(title: title)?.shortName,
                                  order: order)
            context.insert(item)
            order += 1
        }
        entry = ""
        try? context.save()
        AppGroup.reloadWidgets()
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

/// Tek görev satırı: dokun → tamamla; kaydır → taşı / iptal / sil.
struct ItemRow: View {
    @Bindable var item: AgendaItem
    let orgs: [OrgEntry]
    @Environment(\.modelContext) private var context

    private var org: OrgEntry? { orgs.first { $0.shortName == item.orgShortName } }

    var body: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.snappy) { item.status = item.status == .done ? .open : .done }
                AppGroup.reloadWidgets()
            } label: {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(item.status == .done ? Color.accentColor : .secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .strikethrough(item.status == .cancelled || item.status == .moved)
                    .foregroundStyle(item.status == .open ? .primary : .secondary)
                HStack(spacing: 6) {
                    if let t = item.timeText { Text(t).monospacedDigit() }
                    if let org {
                        Text(org.shortName)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Color(hex: org.colorHex).opacity(0.18), in: Capsule())
                            .foregroundStyle(Color(hex: org.colorHex))
                    }
                    if let from = item.movedFromISO, let d = CivilDate(iso: from) {
                        Label("\(d.day) \(d.monthName)'dan", systemImage: "arrow.turn.down.right")
                    }
                    if item.status == .moved { Text("ertelendi") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .swipeActions(edge: .trailing) {
            Button("Sil", systemImage: "trash", role: .destructive) { context.delete(item) }
            Button("İptal", systemImage: "xmark") { item.status = .cancelled }.tint(.gray)
        }
        .swipeActions(edge: .leading) {
            Button("Yarına taşı", systemImage: "arrow.right") { moveToTomorrow() }.tint(.orange)
        }
        .contextMenu {
            Button("Yarına taşı", systemImage: "arrow.right") { moveToTomorrow() }
            Button("Pazartesiye taşı", systemImage: "calendar") { move(to: item.day.startOfWeek.adding(days: 7)) }
            Button("İptal et", systemImage: "xmark") { item.status = .cancelled }
            Button("Sil", systemImage: "trash", role: .destructive) { context.delete(item) }
        }
    }

    private var icon: String {
        switch item.status {
        case .open: "circle"
        case .done: "checkmark.circle.fill"
        case .moved: "arrow.right.circle"
        case .cancelled: "xmark.circle"
        }
    }

    private func moveToTomorrow() { move(to: item.day.adding(days: 1)) }

    /// Fiziksel ajandadaki gibi: eski günde "ertelendi" izi kalır, yeni günde kopya açılır.
    private func move(to target: CivilDate) {
        let copy = AgendaItem(title: item.title, day: target, minuteOfDay: item.minuteOfDay,
                              orgShortName: item.orgShortName, order: -1)
        copy.movedFromISO = item.dayISO
        context.insert(copy)
        item.status = .moved
        AppGroup.reloadWidgets()
    }
}
