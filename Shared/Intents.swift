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
        let orgs = try context.fetch(FetchDescriptor<OrgEntry>())
        let matcher = OrganizationMatcher(organizations: orgs.map(\.organization))
        let titles = QuickEntryParser.titles(from: text)
        for (i, title) in titles.enumerated() {
            context.insert(AgendaItem(title: title, day: day,
                                      minuteOfDay: QuickEntryParser.timeOfDay(in: title),
                                      orgShortName: matcher.match(title: title)?.shortName,
                                      order: 10_000 + i))
        }
        try context.save()
        WidgetCenter.shared.reloadAllTimelines()
        let when = day == .today() ? "bugüne" : "\(day.day) \(day.monthName) gününe"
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
