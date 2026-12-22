import Foundation
import SwiftData
import AjandaCore

/// Görevler üzerinde uygulama, widget, Siri ve bildirim eylemlerinin ortak işlemleri.
@MainActor
enum AgendaOps {
    // MARK: Okuma

    static func item(uid: String, context: ModelContext) -> AgendaItem? {
        let u = uid
        return try? context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.uid == u })).first
    }

    static func subtasks(of uid: String, context: ModelContext) -> [SubTask] {
        let u = uid
        return (try? context.fetch(FetchDescriptor<SubTask>(predicate: #Predicate { $0.parentUID == u },
                                                             sortBy: [SortDescriptor(\.order)]))) ?? []
    }

    static func series(uid: String, context: ModelContext) -> RecurringSeries? {
        let u = uid
        return try? context.fetch(FetchDescriptor<RecurringSeries>(predicate: #Predicate { $0.uid == u })).first
    }

    // MARK: Taşıma

    /// Fiziksel ajandadaki gibi: eski günde "ertelendi" izi kalır, yeni günde kopya açılır.
    /// Alt görevler, etiketler, öncelik ve hatırlatmalar da taşınır.
    @discardableResult
    static func move(_ item: AgendaItem, to target: CivilDate, context: ModelContext, carried: Bool = false) -> AgendaItem {
        let copy = AgendaItem(title: item.title, day: target, minuteOfDay: item.minuteOfDay,
                              orgShortName: item.orgShortName, order: -1)
        copy.movedFromISO = item.dayISO
        copy.detail = item.detail
        copy.priority = item.priority
        copy.reminderOffsets = item.reminderOffsets
        copy.tagUIDs = item.tagUIDs
        copy.carriedCount = item.carriedCount + (carried ? 1 : 0)
        context.insert(copy)
        for (i, s) in subtasks(of: item.uid, context: context).enumerated() {
            let n = SubTask(parentUID: copy.uid, title: s.title, order: i)
            n.done = s.done
            context.insert(n)
        }
        item.status = .moved
        return copy
    }

    /// Görevi siler; tekrarlayan serideyse o gün atlanmış sayılır.
    static func delete(_ item: AgendaItem, context: ModelContext) {
        if let s = item.seriesUID, let series = series(uid: s, context: context) {
            series.skip(item.day)
        }
        for sub in subtasks(of: item.uid, context: context) { context.delete(sub) }
        context.delete(item)
    }

    static func toggle(_ item: AgendaItem) {
        item.status = item.status == .done ? .open : .done
    }

    /// Beklenen cevap geldi: iş yeniden açılır. Günü geçmişse bugüne alınır, geldiği gün iz olarak kalır.
    static func answerArrived(_ item: AgendaItem, today: CivilDate = .today()) {
        item.status = .open
        guard item.day < today else { return }
        item.movedFromISO = item.dayISO
        item.dayISO = today.iso
        // Serinin bugünkü göreviyle aynı güne düşüp çift sayılmasın
        item.seriesUID = nil
    }

    static func waiting(context: ModelContext) -> [AgendaItem] {
        let raw = ItemStatus.waiting.rawValue
        return ((try? context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.statusRaw == raw }))) ?? [])
            .sorted { ($0.waitingSince, $0.createdAt) < ($1.waitingSince, $1.createdAt) }
    }

    // MARK: Oluşturma

    /// Doğal dil girişinden görev(ler) oluşturur. Tekrar varsa seri açılır ve ilk günler üretilir.
    @discardableResult
    static func create(_ parsed: [ParsedTask], defaultDay: CivilDate, context: ModelContext,
                       startOrder: Int = 10_000) -> [AgendaItem] {
        let orgs = (try? context.fetch(FetchDescriptor<OrgEntry>())) ?? []
        let matcher = OrganizationMatcher(organizations: orgs.map(\.organization))
        var tags = (try? context.fetch(FetchDescriptor<TagEntry>(sortBy: [SortDescriptor(\.order)]))) ?? []
        let workTag = tags.first { TurkishText.fold($0.name) == "iş" }
        var created: [AgendaItem] = []
        var order = startOrder

        func tagUIDs(for names: [String]) -> [String] {
            names.map { name in
                if let t = tags.first(where: { TurkishText.fold($0.name) == name || SearchText.fold($0.name) == SearchText.fold(name) }) {
                    return t.uid
                }
                let t = TagEntry(name: name.prefix(1).uppercased() + name.dropFirst(), colorHex: "#5C6B7A",
                                 symbol: "tag", order: tags.count)
                context.insert(t)
                tags.append(t)
                return t.uid
            }
        }

        for p in parsed {
            let org = matcher.match(title: p.title)?.shortName
            var uids = tagUIDs(for: p.tags)
            if org != nil, Prefs.orgAutoTag, let w = workTag, uids.isEmpty { uids.append(w.uid) }
            var offsets = p.reminderOffsets
            if offsets.isEmpty, p.minuteOfDay != nil { offsets = ReminderOffsets.parse(Prefs.defaultReminder) }

            if let rule = p.recurrence {
                let series = RecurringSeries(title: p.title, rule: rule, start: p.day ?? defaultDay)
                series.minuteOfDay = p.minuteOfDay
                series.orgShortName = org
                series.priority = p.priority
                series.reminderOffsets = ReminderOffsets.format(offsets)
                series.tagUIDs = uids.isEmpty ? "" : "," + uids.joined(separator: ",") + ","
                context.insert(series)
                created += SeriesEngine.generate(series, context: context, calendar: AjanCalendar.make(context: context))
                continue
            }

            let item = AgendaItem(title: p.title, day: p.day ?? defaultDay, minuteOfDay: p.minuteOfDay,
                                  orgShortName: org, order: order)
            order += 1
            item.priority = p.priority
            item.offsets = offsets
            item.tags = uids
            context.insert(item)
            for (i, s) in p.subtasks.enumerated() {
                context.insert(SubTask(parentUID: item.uid, title: s, order: i))
            }
            created.append(item)
        }
        return created
    }
}

/// Tekrarlayan serilerden görev üretimi.
@MainActor
enum SeriesEngine {
    static let horizonDays = 60

    /// Serinin önümüzdeki günler için eksik görevlerini üretir.
    @discardableResult
    static func generate(_ s: RecurringSeries, context: ModelContext, calendar: WorkCalendar,
                         today: CivilDate = .today()) -> [AgendaItem] {
        guard s.isActive else { return [] }
        let through = today.adding(days: horizonDays)
        var from = max(s.start, today)
        if let g = CivilDate(iso: s.generatedThroughISO), g.adding(days: 1) > from { from = g.adding(days: 1) }
        guard from <= through else { return [] }
        let days = s.rule.occurrences(start: s.start, from: from, through: through, calendar: calendar)
        let uid: String? = s.uid
        let existing = Set(((try? context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.seriesUID == uid })))
                            ?? []).map(\.dayISO))
        var out: [AgendaItem] = []
        for d in days where !existing.contains(d.iso) && !s.isSkipped(d) {
            let item = AgendaItem(title: s.title, day: d, minuteOfDay: s.minuteOfDay, orgShortName: s.orgShortName, order: -2)
            item.uid = "\(s.uid)-\(d.iso)"
            item.seriesUID = s.uid
            item.priority = s.priority
            item.reminderOffsets = s.reminderOffsets
            item.tagUIDs = s.tagUIDs
            item.detail = s.detail
            context.insert(item)
            out.append(item)
        }
        s.generatedThroughISO = through.iso
        return out
    }

    static func generateAll(context: ModelContext, calendar: WorkCalendar) {
        let all = (try? context.fetch(FetchDescriptor<RecurringSeries>())) ?? []
        for s in all where s.isActive { generate(s, context: context, calendar: calendar) }
    }

    /// Seri değişince: bugünden sonraki açık görevleri silip yeniden üretir.
    static func regenerate(_ s: RecurringSeries, context: ModelContext, calendar: WorkCalendar) {
        removeFuture(s, context: context)
        s.generatedThroughISO = ""
        generate(s, context: context, calendar: calendar)
    }

    static func removeFuture(_ s: RecurringSeries, context: ModelContext, today: CivilDate = .today()) {
        let uid: String? = s.uid
        let items = (try? context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.seriesUID == uid }))) ?? []
        for item in items where item.day >= today && item.status == .open {
            for sub in AgendaOps.subtasks(of: item.uid, context: context) { context.delete(sub) }
            context.delete(item)
        }
    }

    /// İki cihaz aynı günü üretmişse (iCloud birleşmesi) fazlalığı siler.
    static func removeDuplicates(context: ModelContext) {
        let items = (try? context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.seriesUID != nil },
                                                                    sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        var seen = Set<String>()
        // Önce dokunulmuş (tamamlanmış, taşınmış) kayıtlar kalsın
        for item in items.sorted(by: { ($0.status == .open ? 1 : 0) < ($1.status == .open ? 1 : 0) }) {
            let key = "\(item.seriesUID ?? "")|\(item.dayISO)"
            if seen.contains(key) {
                if item.status == .open { context.delete(item) }
            } else {
                seen.insert(key)
            }
        }
    }
}

enum AjanCalendar {
    /// Ayarlardaki tatil kategorileri ve çalışılan hafta sonlarıyla iş takvimi.
    static func make(context: ModelContext) -> WorkCalendar {
        let worked = (try? context.fetch(FetchDescriptor<WorkedWeekend>())) ?? []
        let disabled = AppGroup.defaults.string(forKey: SettingsKey.disabledHolidayCategories) ?? ""
        return makeWorkCalendar(disabledCategories: disabled, workedWeekends: worked)
    }
}

/// Widget için takvim etkinliği özeti (uygulama yazar, widget okur).
struct WidgetEvent: Codable, Hashable {
    var title: String
    var dayISO: String
    var minute: Int?
    var colorHex: String

    static func load() -> [WidgetEvent] {
        guard let data = AppGroup.defaults.data(forKey: SettingsKey.calendarSnapshot) else { return [] }
        return (try? JSONDecoder().decode([WidgetEvent].self, from: data)) ?? []
    }
}
