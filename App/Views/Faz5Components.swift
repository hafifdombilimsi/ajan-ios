import SwiftUI
import SwiftData
import AjandaCore

/// Bildirim izni kartı (bir kez gösterilir).
struct PermissionCard: View {
    let onAllow: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Hatırlatıcılar ve günlük özet", systemImage: "bell.badge").font(.headline)
            Text("Görev saatinden önce hatırlatma, sabah özeti ve akşam kapanışı için bildirim izni gerekiyor.")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Button("İzin ver", action: onAllow).buttonStyle(.borderedProminent)
                Button("Şimdi değil", action: onDismiss).buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Dünden kalan işler kartı ("Sor" modu).
struct MissedCard: View {
    enum Action { case today, cancel, done }

    let items: [AgendaItem]
    @Binding var expanded: Bool
    let onCarryAll: () -> Void
    let onSingle: (AgendaItem, Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Önceki günlerden \(items.count) iş kaldı", systemImage: "tray.and.arrow.down").font(.headline)
                Spacer()
                Button(expanded ? "Gizle" : "Göster") { withAnimation { expanded.toggle() } }.font(.subheadline)
            }
            if expanded {
                ForEach(items) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).lineLimit(1)
                            Text(item.day.shortTurkish + (item.carriedCount >= 2 ? " · \(item.carriedCount + 1). kez taşınacak" : ""))
                                .font(.caption).foregroundStyle(item.carriedCount >= 2 ? .orange : .secondary)
                        }
                        Spacer()
                        Menu {
                            Button("Bugüne taşı", systemImage: "arrow.uturn.down") { onSingle(item, .today) }
                            Button("Tamamlandı", systemImage: "checkmark") { onSingle(item, .done) }
                            Button("İptal et", systemImage: "xmark") { onSingle(item, .cancel) }
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.title3)
                        }
                    }
                }
            }
            Button("Hepsini bugüne taşı", systemImage: "arrow.uturn.down", action: onCarryAll)
                .buttonStyle(.borderedProminent)
        }
        .padding(.vertical, 4)
    }
}

/// Etiket filtresi çipleri.
struct TagFilterBar: View {
    let tags: [TagEntry]
    @Binding var selection: String
    var focusName: String?
    var onClearFocus: (() -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let focusName {
                    Button { onClearFocus?() } label: {
                        Label("\(focusName) odağı", systemImage: "moon.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color.indigo.opacity(0.2), in: Capsule())
                            .foregroundStyle(.indigo)
                    }
                    .buttonStyle(.plain)
                }
                chip("Tümü", symbol: "square.grid.2x2", color: .accentColor, on: selection.isEmpty) { selection = "" }
                ForEach(tags) { tag in
                    chip(tag.name, symbol: tag.symbol, color: Color(hex: tag.colorHex), on: selection == tag.uid) {
                        selection = selection == tag.uid ? "" : tag.uid
                    }
                }
            }
        }
    }

    private func chip(_ title: String, symbol: String, color: Color, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(color.opacity(on ? 0.25 : 0.08), in: Capsule())
                .foregroundStyle(on ? color : .secondary)
        }
        .buttonStyle(.plain)
    }
}

/// Hızlı eklemede ayrıştırılan bilgilerin önizlemesi.
struct ParsePreview: View {
    let task: ParsedTask
    let count: Int
    let defaultDay: CivilDate
    let tags: [TagEntry]

    static func hasInfo(_ p: ParsedTask, defaultDay: CivilDate) -> Bool {
        (p.day != nil && p.day != defaultDay) || p.minuteOfDay != nil || p.priority > 0 || !p.tags.isEmpty
            || !p.reminderOffsets.isEmpty || p.recurrence != nil || !p.subtasks.isEmpty
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if count > 1 { chip("\(count) görev", "square.stack") }
                if let r = task.recurrence { chip(r.summary, "repeat") }
                if let d = task.day, d != defaultDay { chip(dayText(d), "calendar") }
                if let m = task.minuteOfDay { chip(m.clockText, "clock") }
                if task.priority > 0 { chip(String(repeating: "!", count: task.priority), "exclamationmark") }
                ForEach(task.tags, id: \.self) { name in
                    let known = tags.first { TurkishText.fold($0.name) == name }
                    chip(known?.name ?? "#\(name) (yeni)", known?.symbol ?? "tag")
                }
                ForEach(task.reminderOffsets, id: \.self) { chip(ReminderOffsets.title($0), "bell") }
                if !task.subtasks.isEmpty { chip("\(task.subtasks.count) adım", "checklist") }
            }
        }
    }

    private func dayText(_ d: CivilDate) -> String {
        let today = CivilDate.today()
        if d == today { return "Bugün" }
        if d == today.adding(days: 1) { return "Yarın" }
        return "\(d.shortTurkish) \(d.weekday.turkishName)"
    }

    private func chip(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 4)
            .glassEffect(.regular, in: Capsule())
    }
}

/// Akşam kapanışı: bugün açık kalanları tek tek ya da topluca ileri taşı.
struct EveningReviewSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var todayItems: [AgendaItem]
    @Query private var tomorrowItems: [AgendaItem]
    private let today = CivilDate.today()

    init() {
        let t = CivilDate.today().iso
        let n = CivilDate.today().adding(days: 1).iso
        _todayItems = Query(filter: #Predicate<AgendaItem> { $0.dayISO == t }, sort: [SortDescriptor(\.order)])
        _tomorrowItems = Query(filter: #Predicate<AgendaItem> { $0.dayISO == n }, sort: [SortDescriptor(\.order)])
    }

    var body: some View {
        let open = todayItems.filter { $0.status == .open }
        let done = todayItems.filter { $0.status == .done }.count
        NavigationStack {
            List {
                Section {
                    Text(open.isEmpty ? "Bugünün tüm işleri tamam. \(done) iş bitti." : "\(done) iş bitti, \(open.count) iş açık.")
                        .font(.headline)
                }
                if !open.isEmpty {
                    Section("Açık kalanlar") {
                        ForEach(open) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.title)
                                HStack {
                                    Button("Tamam") { item.status = .done; changed() }.buttonStyle(.bordered).tint(.green)
                                    Button("Yarına") { AgendaOps.move(item, to: today.adding(days: 1), context: context, carried: true); changed() }
                                        .buttonStyle(.bordered)
                                    Button("Pazartesi") { AgendaOps.move(item, to: today.startOfWeek.adding(days: 7), context: context, carried: true); changed() }
                                        .buttonStyle(.bordered)
                                    Button("İptal") { item.status = .cancelled; changed() }.buttonStyle(.bordered).tint(.gray)
                                }
                                .font(.caption)
                            }
                        }
                        Button("Hepsini yarına taşı", systemImage: "arrow.right") {
                            CarryOver.carryTodayToTomorrow(context: context)
                            changed()
                        }
                    }
                }
                Section("Yarın") {
                    let list = tomorrowItems.filter { $0.status == .open }
                    if list.isEmpty { Text("Yarın için plan yok.").foregroundStyle(.secondary) }
                    ForEach(list) { item in
                        HStack {
                            if let t = item.timeText { Text(t).monospacedDigit().foregroundStyle(.secondary) }
                            Text(item.title)
                        }
                    }
                }
            }
            .navigationTitle("Gün kapanışı")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
        }
    }

    private func changed() {
        try? context.save()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
    }
}
