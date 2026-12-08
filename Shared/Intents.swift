import AppIntents
import SwiftData
import WidgetKit
import AjandaCore

/// Widget'taki onay kutusu: görevi uygulamayı açmadan tamamlar / geri alır.
struct ToggleItemIntent: AppIntent {
    static var title: LocalizedStringResource { "Görevi tamamla" }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Görev") var itemUID: String

    init() {}
    init(itemUID: String) { self.itemUID = itemUID }

    @MainActor
    func perform() async throws -> some IntentResult {
        let context = AjanStore.shared.mainContext
        let uid = itemUID
        let items = try context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.uid == uid }))
        if let item = items.first {
            item.status = item.status == .done ? .open : .done
            try context.save()
            if item.status == .done { await NotificationScheduler.removeItem(uid) }
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Siri / Kısayollar: "Ajan'a görev ekle"
struct AddTaskIntent: AppIntent {
    static var title: LocalizedStringResource { "Görev ekle" }
    static var description: IntentDescription { IntentDescription("Ajanda'ya görev ekler. \"KOM: Kars, Ardahan\" gibi toplu giriş de olur.") }

    @Parameter(title: "Görev", requestValueDialog: "Ne ekleyeyim?") var text: String
    @Parameter(title: "Gün", description: "Boş bırakılırsa bugün") var date: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$text) ekle") { \.$date }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = AjanStore.shared.mainContext
        let day = date.map { CivilDate(date: $0) } ?? .today()
        var parsed = NaturalEntry.parse(text, today: .today())
        // Kısayolda gün seçildiyse metindeki günden önce gelir
        if date != nil { for i in parsed.indices { parsed[i].day = day } }
        let created = AgendaOps.create(parsed, defaultDay: day, context: context)
        try context.save()
        WidgetCenter.shared.reloadAllTimelines()
        await NotificationScheduler.rebuild(context: context)
        let titles = parsed.map(\.title)
        guard !titles.isEmpty else { return .result(dialog: IntentDialog(stringLiteral: "Eklenecek bir şey bulamadım.")) }
        let first = created.first?.day ?? parsed.first?.day ?? day
        let day2 = first
        let when = day2 == .today() ? "bugüne" : "\(day2.day) \(day2.monthName) gününe"
        let message = titles.count == 1 ? "Eklendi: \(titles[0]), \(when)." : "\(titles.count) görev \(when) eklendi."
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

/// Siri / Kısayollar: "Bugün ne var?"
struct TodaySummaryIntent: AppIntent {
    static var title: LocalizedStringResource { "Bugün ne var?" }
    static var description: IntentDescription { IntentDescription("Bugünün açık görevlerini okur.") }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<[String]> {
        let context = AjanStore.shared.mainContext
        let iso = CivilDate.today().iso
        let items = try context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.dayISO == iso },
                                                                 sortBy: [SortDescriptor(\.order)]))
        let open = items.filter { $0.status == .open }.map(\.title)
        let message = open.isEmpty
            ? "Bugün açık görev yok. Ajan izinde."
            : "Bugün \(open.count) açık görev var: \(open.prefix(5).joined(separator: ", "))\(open.count > 5 ? " ve diğerleri" : "")."
        return .result(value: open, dialog: IntentDialog(stringLiteral: message))
    }
}

/// Kontrol Merkezi ve kilit ekranı düğmesi: uygulamayı hızlı ekleme ile açar.
struct OpenQuickAddIntent: AppIntent {
    static var title: LocalizedStringResource { "Hızlı ekle" }
    static var openAppWhenRun: Bool { true }
    static var isDiscoverable: Bool { true }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        AppGroup.defaults.set(true, forKey: SettingsKey.pendingQuickAdd)
        return .result()
    }
}

// MARK: - Etiket varlığı (widget ayarı ve odak filtresi)

struct TagAppEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Etiket" }
    static var defaultQuery: TagQuery { TagQuery() }

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct TagQuery: EntityQuery {
    init() {}

    @MainActor
    private func all() -> [TagAppEntity] {
        let tags = (try? AjanStore.shared.mainContext.fetch(FetchDescriptor<TagEntry>(sortBy: [SortDescriptor(\.order)]))) ?? []
        return tags.map { TagAppEntity(id: $0.uid, name: $0.name) }
    }

    @MainActor
    func entities(for identifiers: [String]) async throws -> [TagAppEntity] {
        all().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [TagAppEntity] { all() }
}

/// Widget ayarı: hangi etiketin görevleri gösterilsin.
struct WidgetFilterIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource { "Etiket filtresi" }
    static var description: IntentDescription { IntentDescription("Widget'ta yalnızca seçili etiketin görevleri görünür.") }

    @Parameter(title: "Etiket") var tag: TagAppEntity?

    init() {}
}

/// Siri / Kısayollar ve bildirim: dünden kalan açık işleri bugüne taşır.
struct CarryOverIntent: AppIntent {
    static var title: LocalizedStringResource { "Kalan işleri bugüne taşı" }
    static var description: IntentDescription { IntentDescription("Son günlerde açık kalan işleri bugüne taşır.") }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let n = CarryOver.carryMissed(context: AjanStore.shared.mainContext)
        WidgetCenter.shared.reloadAllTimelines()
        await NotificationScheduler.rebuild()
        return .result(dialog: IntentDialog(stringLiteral: n == 0 ? "Taşınacak iş yok." : "\(n) iş bugüne taşındı."))
    }
}

/// Kaçırılan işler.
@MainActor
enum CarryOver {
    static func missed(context: ModelContext, today: CivilDate = .today()) -> [AgendaItem] {
        let open = ItemStatus.open.rawValue
        let items = (try? context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.statusRaw == open }))) ?? []
        let byUID = Dictionary(items.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        let candidates = items.map {
            CarryOverPlanner.Candidate(uid: $0.uid, day: $0.day, isOpen: true, isRecurring: $0.seriesUID != nil)
        }
        return CarryOverPlanner.missed(candidates, today: today, lookback: Prefs.carryLookback).compactMap { byUID[$0.uid] }
    }

    /// Kalanları hedef güne taşır; taşınan sayısını döndürür.
    @discardableResult
    static func carryMissed(context: ModelContext, today: CivilDate = .today()) -> Int {
        let list = missed(context: context, today: today)
        let target = CarryOverPlanner.target(today: today, calendar: AjanCalendar.make(context: context),
                                             skipNonWorkdays: Prefs.carrySkipNonWorkdays)
        for item in list { AgendaOps.move(item, to: target, context: context, carried: true) }
        try? context.save()
        return list.count
    }

    /// Bugün açık kalanları yarına taşır.
    @discardableResult
    static func carryTodayToTomorrow(context: ModelContext, today: CivilDate = .today()) -> Int {
        let iso = today.iso
        let open = ItemStatus.open.rawValue
        let items = (try? context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate {
            $0.dayISO == iso && $0.statusRaw == open
        }))) ?? []
        let list = items.filter { $0.seriesUID == nil }
        for item in list { AgendaOps.move(item, to: today.adding(days: 1), context: context, carried: true) }
        try? context.save()
        return list.count
    }
}
