import SwiftUI
import SwiftData
import UIKit
import EventKit
import AjandaCore

// MARK: - Su takibi

struct WaterRow: View {
    @Binding var glasses: Int
    let goal: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<goal, id: \.self) { i in
                Button {
                    withAnimation(.snappy) { glasses = glasses == i + 1 ? i : i + 1 }
                } label: {
                    Image(systemName: i < glasses ? "cup.and.saucer.fill" : "cup.and.saucer")
                        .font(.title3)
                        .foregroundStyle(i < glasses ? Color.cyan : .secondary)
                        .symbolEffect(.bounce, value: glasses == i + 1)
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text("\(glasses)/\(goal)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Su: \(glasses) / \(goal) bardak")
        .accessibilityAdjustableAction { dir in
            glasses = max(0, min(goal, glasses + (dir == .increment ? 1 : -1)))
        }
    }
}

// MARK: - Alışkanlıklar

struct HabitRow: View {
    let habits: [Habit]
    let checks: [HabitCheck]
    let day: CivilDate
    @Environment(\.modelContext) private var context

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(habits) { habit in
                    let done = checks.contains { $0.habitUID == habit.uid }
                    Button {
                        if done {
                            for c in checks where c.habitUID == habit.uid { context.delete(c) }
                        } else {
                            context.insert(HabitCheck(habitUID: habit.uid, day: day))
                        }
                    } label: {
                        Label(habit.name, systemImage: habit.symbol)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color(hex: habit.colorHex).opacity(done ? 0.25 : 0.08), in: Capsule())
                            .foregroundStyle(done ? Color(hex: habit.colorHex) : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - iOS Takvim (salt okunur)

@Observable
@MainActor
final class CalendarStore {
    static let shared = CalendarStore()
    let store = EKEventStore()
    var authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess
    /// Takvim değişince görünümler yenilensin
    var revision = 0
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated {
                CalendarStore.shared.revision += 1
                CalendarStore.shared.writeWidgetSnapshot()
                NotificationScheduler.scheduleRebuild()
            }
        }
    }

    var enabled: Bool { authorized && AppGroup.defaults.bool(forKey: SettingsKey.calendarEnabled) }

    func requestAccess() async -> Bool {
        authorized = (try? await store.requestFullAccessToEvents()) ?? false
        return authorized
    }

    // MARK: Takvim seçimi

    var hiddenIDs: Set<String> {
        get { Set((AppGroup.defaults.string(forKey: SettingsKey.hiddenCalendars) ?? "").split(separator: ",").map(String.init)) }
        set { AppGroup.defaults.set(newValue.sorted().joined(separator: ","), forKey: SettingsKey.hiddenCalendars); revision += 1 }
    }

    var calendars: [EKCalendar] {
        guard authorized else { return [] }
        return store.calendars(for: .event).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private var visibleCalendars: [EKCalendar]? {
        let hidden = hiddenIDs
        let list = store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) }
        return list.isEmpty ? nil : list
    }

    // MARK: Okuma

    func events(on day: CivilDate) -> [EKEvent] {
        events(from: day, through: day)
    }

    func events(from start: CivilDate, through end: CivilDate) -> [EKEvent] {
        _ = revision
        guard enabled, let cals = visibleCalendars else { return [] }
        let s = LocalMoment(day: start, minute: 0).date()
        let e = LocalMoment(day: end.adding(days: 1), minute: 0).date()
        let predicate = store.predicateForEvents(withStart: s, end: e, calendars: cals)
        return store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
    }

    /// Gün başlangıcından itibaren dakika (önceki günden taşan etkinlik 0).
    func startMinute(_ e: EKEvent, on day: CivilDate) -> Int? {
        guard !e.isAllDay else { return nil }
        let m = LocalMoment(date: e.startDate)
        return m.day < day ? 0 : m.minute
    }

    func endMinute(_ e: EKEvent, on day: CivilDate) -> Int {
        let m = LocalMoment(date: e.endDate)
        return m.day > day ? 1440 : m.minute
    }

    func digestLines(on day: CivilDate) -> [DigestComposer.Line] {
        events(on: day).map { DigestComposer.Line(title: $0.title ?? "Etkinlik", minute: startMinute($0, on: day)) }
    }

    /// Saatli görev bir etkinlikle çakışıyor mu?
    func conflict(minute: Int, on day: CivilDate, events: [EKEvent]) -> EKEvent? {
        events.first { e in
            guard let s = startMinute(e, on: day) else { return false }
            return minute >= s && minute < endMinute(e, on: day)
        }
    }

    /// Widget'lar EventKit'e erişmeden sıradaki toplantıyı gösterebilsin diye bugünün ve yarının özeti.
    func writeWidgetSnapshot() {
        let today = CivilDate.today()
        let list = events(from: today, through: today.adding(days: 1)).compactMap { e -> WidgetEvent? in
            let start = LocalMoment(date: e.startDate)
            return WidgetEvent(title: e.title ?? "Etkinlik", dayISO: max(start.day, today).iso,
                               minute: e.isAllDay ? nil : start.minute,
                               colorHex: e.calendar.cgColor.map { Color(cgColor: $0).hexString } ?? "#8E8E93")
        }
        AppGroup.defaults.set(try? JSONEncoder().encode(list), forKey: SettingsKey.calendarSnapshot)
    }

    // MARK: Yazma

    var writeEnabled: Bool { enabled && AppGroup.defaults.bool(forKey: SettingsKey.calendarWrite) }

    /// Saatli görevi seçili takvime etkinlik olarak yazar ya da günceller (alarm eklenmez, bildirim Ajan'dan gelir).
    func sync(_ item: AgendaItem) {
        guard writeEnabled else { return }
        let existing = item.calendarEventID.flatMap { $0.hasPrefix("out:") ? store.event(withIdentifier: String($0.dropFirst(4))) : nil }
        guard let minute = item.minuteOfDay, item.status == .open || item.status == .done else {
            if let existing { try? store.remove(existing, span: .thisEvent) ; item.calendarEventID = nil }
            return
        }
        let target = AppGroup.defaults.string(forKey: SettingsKey.calendarWriteTarget).flatMap { store.calendar(withIdentifier: $0) }
            ?? store.defaultCalendarForNewEvents
        guard let cal = target else { return }
        let event = existing ?? EKEvent(eventStore: store)
        event.calendar = existing?.calendar ?? cal
        event.title = item.title
        event.notes = item.detail.isEmpty ? nil : item.detail
        event.startDate = LocalMoment(day: item.day, minute: minute).date()
        event.endDate = event.startDate.addingTimeInterval(3600)
        try? store.save(event, span: .thisEvent)
        if let id = event.eventIdentifier { item.calendarEventID = "out:" + id }
    }
}

struct CalendarEventsSection: View {
    let day: CivilDate
    var allDayOnly = false
    var onConvert: ((EKEvent) -> Void)?
    private let store = CalendarStore.shared

    var body: some View {
        let events = store.events(on: day).filter { !allDayOnly || $0.isAllDay }
        if !events.isEmpty {
            Section(allDayOnly ? "Tüm gün" : "Takvim") {
                ForEach(events, id: \.eventIdentifier) { e in
                    EventRow(event: e, onConvert: onConvert)
                }
            }
        }
    }
}

/// Takvim etkinliği satırı; uzun basınca göreve çevrilebilir.
struct EventRow: View {
    let event: EKEvent
    var conflict = false
    var onConvert: ((EKEvent) -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(cgColor: event.calendar.cgColor))
                .frame(width: 4, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title ?? "Etkinlik")
                Text(timeText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "calendar").font(.caption).foregroundStyle(.tertiary)
        }
        .contextMenu {
            if let onConvert {
                Button("Göreve çevir", systemImage: "checklist") { onConvert(event) }
            }
        }
    }

    private var timeText: String {
        if event.isAllDay { return "Tüm gün" }
        let s = event.startDate.formatted(date: .omitted, time: .shortened)
        let e = event.endDate.formatted(date: .omitted, time: .shortened)
        return "\(s) – \(e)" + (event.calendar.map { " · \($0.title)" } ?? "")
    }
}

// MARK: - Taramalar

struct ScanThumbnailRow: View {
    let scan: PageScan

    var body: some View {
        HStack(spacing: 12) {
            if let data = scan.imageData, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: 44, height: 58).clipShape(.rect(cornerRadius: 6))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Taranan sayfa").font(.subheadline.weight(.medium))
                Text(scan.ocrText.isEmpty ? "Metin bulunamadı" : scan.ocrText.replacingOccurrences(of: "\n", with: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}

/// Tarama sonucu: satırları seç, göreve dönüştür.
struct ScanReviewSheet: View {
    let scan: PageScan
    let day: CivilDate
    let orgs: [OrgEntry]
    let nextOrder: Int
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [String] = []
    @State private var selected: Set<Int> = []
    @State private var showImage = false

    var body: some View {
        NavigationStack {
            List {
                if let data = scan.imageData, let img = UIImage(data: data) {
                    Section {
                        Image(uiImage: img).resizable().scaledToFit()
                            .frame(maxHeight: showImage ? 600 : 160)
                            .clipShape(.rect(cornerRadius: 10))
                            .onTapGesture { withAnimation { showImage.toggle() } }
                    }
                }
                Section {
                    if lines.isEmpty {
                        Text("Okunabilir satır bulunamadı.").foregroundStyle(.secondary)
                    }
                    ForEach(lines.indices, id: \.self) { i in
                        HStack {
                            Image(systemName: selected.contains(i) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected.contains(i) ? Color.accentColor : .secondary)
                            TextField("Satır", text: $lines[i])
                        }
                        .contentShape(.rect)
                        .onTapGesture {
                            if selected.contains(i) { selected.remove(i) } else { selected.insert(i) }
                        }
                    }
                } header: {
                    Text("Görev adayları")
                } footer: {
                    Text("Yanlış okunan satırı düzeltebilirsin. Seçtiklerin \(day.day) \(day.monthName) gününe eklenir.")
                }
            }
            .navigationTitle("Tarama")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("\(selected.count) görev ekle", action: addSelected).disabled(selected.isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(selected.count == lines.count ? "Hiçbiri" : "Tümünü seç") {
                        selected = selected.count == lines.count ? [] : Set(lines.indices)
                    }
                }
            }
            .onAppear { lines = TextRecognizer.candidates(from: scan.ocrText) }
        }
    }

    private func addSelected() {
        let matcher = OrganizationMatcher(organizations: orgs.map(\.organization))
        for (n, i) in selected.sorted().enumerated() {
            let title = lines[i]
            context.insert(AgendaItem(title: title, day: day, minuteOfDay: QuickEntryParser.timeOfDay(in: title),
                                      orgShortName: matcher.match(title: title)?.shortName, order: nextOrder + n))
        }
        try? context.save()
        AppGroup.reloadWidgets()
        dismiss()
    }
}
