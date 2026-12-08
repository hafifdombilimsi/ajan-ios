import AppIntents
import WidgetKit
import AjandaCore

/// iOS Ayarlar > Odak > (İş, Kişisel…) > Uygulama filtreleri > Ajan.
/// Odak açıkken widget'lar ve uygulama yalnızca seçili etiketlerin görevlerini gösterir,
/// filtre dışı görev bildirimleri susturulur.
struct AjanFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource { "Ajan etiket filtresi" }
    static var description: IntentDescription? { IntentDescription("Bu odakta yalnızca seçili etiketlerin görevleri görünür.") }

    @Parameter(title: "Etiketler") var tags: [TagAppEntity]?
    @Parameter(title: "Etiketsiz görevler de görünsün", default: false) var includeUntagged: Bool
    @Parameter(title: "Odak adı", default: "Odak") var name: String

    init() {}

    var displayRepresentation: DisplayRepresentation {
        let list = (tags ?? []).map(\.name).joined(separator: ", ")
        return DisplayRepresentation(title: list.isEmpty ? "Filtre yok" : "\(list)",
                                     subtitle: includeUntagged ? "Etiketsizler dahil" : nil)
    }

    var appContext: FocusFilterAppContext {
        let uids = (tags ?? []).map(\.id)
        guard !uids.isEmpty else { return FocusFilterAppContext(notificationFilterPredicate: nil) }
        // Bildirimin filterCriteria'sı ",etiket1,etiket2," biçiminde; etiketsiz bildirimler kriter taşımaz.
        let preds = uids.map { NSPredicate(format: "SELF CONTAINS %@", ",\($0),") }
        return FocusFilterAppContext(notificationFilterPredicate: NSCompoundPredicate(orPredicateWithSubpredicates: preds))
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let uids = (tags ?? []).map(\.id)
        let d = AppGroup.defaults
        d.set(!uids.isEmpty, forKey: SettingsKey.focusActive)
        d.set(uids.joined(separator: ","), forKey: SettingsKey.focusTags)
        d.set(includeUntagged, forKey: SettingsKey.focusIncludeUntagged)
        d.set(name, forKey: SettingsKey.focusName)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
