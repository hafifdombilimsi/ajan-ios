import AppIntents
import SwiftData
import WidgetKit
import AjandaCore

// MARK: - Siri: yarın, bu hafta, izin, sıradaki, şablon

/// "Ajan yarın ne var?"
struct TomorrowIntent: AppIntent {
    static var title: LocalizedStringResource { "Yarın ne var?" }
    static var description: IntentDescription { IntentDescription("Yarının görevlerini okur.") }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<[String]> {
        let context = AjanStore.shared.mainContext
        let day = CivilDate.today().adding(days: 1)
        let iso = day.iso
        let items = try context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.dayISO == iso },
                                                                 sortBy: [SortDescriptor(\.order)]))
        let open = items.filter { $0.status == .open }
            .sorted { ($0.minuteOfDay ?? 10_000) < ($1.minuteOfDay ?? 10_000) }
            .map { [$0.timeText, $0.title].compactMap { $0 }.joined(separator: " ") }
        let cal = AjanCalendar.make(context: context)
        let personal = PersonalAgenda.events(from: day, through: day, context: context, calendar: cal).map(\.title)
        var message = open.isEmpty ? "Yarın için görev yok." :
            "Yarın \(open.count) görev var: \(open.prefix(5).joined(separator: ", "))\(open.count > 5 ? " ve diğerleri" : "")."
        if !cal.isWorkday(day) { message = "Yarın tatil. " + message }
        if !personal.isEmpty { message += " Ayrıca: \(personal.prefix(3).joined(separator: ", "))." }
        return .result(value: open, dialog: IntentDialog(stringLiteral: message))
    }
}

/// "Ajan bu hafta ne var?"
struct WeekSummaryIntent: AppIntent {
    static var title: LocalizedStringResource { "Bu hafta ne var?" }
    static var description: IntentDescription { IntentDescription("Haftanın kalan günlerindeki açık işleri özetler.") }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = AjanStore.shared.mainContext
        let today = CivilDate.today()
        let end = today.startOfWeek.adding(days: 6)
        let open = ItemStatus.open.rawValue
        let f = today.iso, t = end.iso
        let items = (try context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.statusRaw == open })))
            .filter { $0.dayISO >= f && $0.dayISO <= t }
        guard !items.isEmpty else {
            return .result(dialog: IntentDialog(stringLiteral: "Bu haftanın kalanında açık iş yok."))
        }
        let byDay = Dictionary(grouping: items, by: \.dayISO)
        let parts = byDay.keys.sorted().compactMap { iso -> String? in
            guard let d = CivilDate(iso: iso), let list = byDay[iso] else { return nil }
            let name = d == today ? "Bugün" : d.weekday.turkishName
            return "\(name) \(list.count)"
        }
        let busiest = byDay.max { $0.value.count < $1.value.count }.flatMap { CivilDate(iso: $0.key) }
        var message = "Bu hafta \(items.count) açık iş var. \(parts.joined(separator: ", "))."
        if let b = busiest, byDay.count > 1 { message += " En yoğun gün \(b.weekday.turkishName)." }
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

/// "Ajan kaç gün iznim kaldı?"
struct LeaveBalanceIntent: AppIntent {
    static var title: LocalizedStringResource { "Kaç gün iznim kaldı?" }
    static var description: IntentDescription { IntentDescription("Yıllık izin ve telafi izni bakiyesini söyler.") }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        let context = AjanStore.shared.mainContext
        let s = LeaveData.summary(context: context)
        let entries = (try? context.fetch(FetchDescriptor<OvertimeEntry>())) ?? []
        let comp = OvertimeLedger.summary(entries.map(\.record), rules: Prefs.overtimeRules,
                                          usedDays: OvertimeData.usedCompensatory(context: context)).balance
        var message = "\(DayCount.text(s.balance)) gün yıllık iznin kaldı."
        if s.planned > 0 { message += " \(DayCount.text(s.planned)) günü planlı." }
        if comp > 0 { message += " Ayrıca \(DayCount.text(comp)) gün telafi iznin var." }
        return .result(value: s.balance, dialog: IntentDialog(stringLiteral: message))
    }
}

/// "Ajan sıradaki iş ne?"
struct NextTaskIntent: AppIntent {
    static var title: LocalizedStringResource { "Sıradaki iş" }
    static var description: IntentDescription { IntentDescription("Bugünün sıradaki açık işini söyler.") }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = AjanStore.shared.mainContext
        let iso = CivilDate.today().iso
        let now = LocalMoment(date: .now).minute
        let items = try context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.dayISO == iso },
                                                                 sortBy: [SortDescriptor(\.order)]))
            .filter { $0.status == .open }
        let timed = items.filter { ($0.minuteOfDay ?? -1) >= now - 15 }.sorted { ($0.minuteOfDay ?? 0) < ($1.minuteOfDay ?? 0) }
        let next = timed.first ?? items.sorted { $0.priority > $1.priority }.first
        guard let next else { return .result(dialog: "Bugün açık iş kalmadı.") }
        let rest = items.count - 1
        let when = next.timeText.map { "\($0)'da " } ?? ""
        let message = "Sıradaki: \(when)\(next.title)." + (rest > 0 ? " Ondan sonra \(rest) iş daha var." : "")
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

// MARK: - Şablon varlığı

struct TemplateAppEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Şablon" }
    static var defaultQuery: TemplateQuery { TemplateQuery() }

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct TemplateQuery: EntityStringQuery {
    init() {}

    @MainActor
    private func all() -> [TemplateAppEntity] {
        let list = (try? AjanStore.shared.mainContext.fetch(FetchDescriptor<TaskTemplate>(
            sortBy: [SortDescriptor(\.useCount, order: .reverse), SortDescriptor(\.order)]))) ?? []
        return list.map { TemplateAppEntity(id: $0.uid, name: $0.name) }
    }

    @MainActor
    func entities(for identifiers: [String]) async throws -> [TemplateAppEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [TemplateAppEntity] {
        let list = all()
        guard let i = TemplateEntry.match(string, names: list.map(\.name)) else { return [] }
        return [list[i]]
    }

    @MainActor
    func suggestedEntities() async throws -> [TemplateAppEntity] { all() }
}

/// "Ajan şablondan ekle"
struct AddFromTemplateIntent: AppIntent {
    static var title: LocalizedStringResource { "Şablondan görev ekle" }
    static var description: IntentDescription { IntentDescription("Seçilen şablondan adımlarıyla birlikte görev ekler.") }

    @Parameter(title: "Şablon", requestValueDialog: "Hangi şablon?") var template: TemplateAppEntity
    @Parameter(title: "Ek bilgi", description: "Kurum, gün, saat. Ör. \"EGM yarın 9:00\"") var text: String?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$template) şablonundan ekle") { \.$text }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = AjanStore.shared.mainContext
        let uid = template.id
        guard let t = try context.fetch(FetchDescriptor<TaskTemplate>(predicate: #Predicate { $0.uid == uid })).first,
              let item = AgendaOps.create(template: t, rest: text ?? "", defaultDay: .today(), context: context) else {
            return .result(dialog: "Şablon bulunamadı.")
        }
        try context.save()
        WidgetCenter.shared.reloadAllTimelines()
        await NotificationScheduler.rebuild(context: context)
        let when = item.day == .today() ? "bugüne" : "\(item.day.day) \(item.day.monthName) gününe"
        return .result(dialog: IntentDialog(stringLiteral: "Eklendi: \(item.title), \(when)."))
    }
}
