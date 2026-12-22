import SwiftUI
import SwiftData
import WidgetKit
import AjandaCore

struct WidgetItem: Hashable, Identifiable {
    let uid: String
    let title: String
    let time: String?
    let done: Bool
    let orgColor: String?
    var priority: Int = 0
    /// "2/5" alt görev ilerlemesi
    var progress: String?
    var hasReminder = false
    var id: String { uid }
}

struct DaySnapshot: Hashable {
    let day: CivilDate
    let type: DayType
    let items: [WidgetItem]
    var events: [WidgetEvent] = []
    /// Uygulanan filtrenin adı (etiket ya da odak)
    var filterName: String?
    /// İzinli gün (taslaklar hariç)
    var isLeave = false
    /// Doğum günü, fatura, araç kayıtları
    var personal: [String] = []
    var open: Int { items.filter { !$0.done }.count }
    var total: Int { items.count }
}

/// Widget'ların ortak depodan okuduğu veriler.
enum WidgetData {
    static func calendar(context: ModelContext) -> WorkCalendar { AjanCalendar.make(context: context) }

    /// Widget ayarındaki etiket, yoksa aktif odak filtresi.
    static func filter(tagUID: String?) -> TagFilter? {
        if let t = tagUID, !t.isEmpty {
            let context = ModelContext(AjanStore.shared)
            let name = (try? context.fetch(FetchDescriptor<TagEntry>()))?.first { $0.uid == t }?.name
            return TagFilter(tagUIDs: [t], includeUntagged: false, name: name)
        }
        return Prefs.focusFilter
    }

    static func days(_ days: [CivilDate], filter: TagFilter? = nil) -> [DaySnapshot] {
        let context = ModelContext(AjanStore.shared)
        let cal = calendar(context: context)
        let isos = days.map(\.iso)
        let items = (try? context.fetch(FetchDescriptor<AgendaItem>(
            predicate: #Predicate { isos.contains($0.dayISO) }, sortBy: [SortDescriptor(\.order)]))) ?? []
        let orgs = (try? context.fetch(FetchDescriptor<OrgEntry>())) ?? []
        let colors = Dictionary(orgs.map { ($0.shortName, $0.colorHex) }, uniquingKeysWith: { a, _ in a })
        let uids = Set(items.map(\.uid))
        let subs = ((try? context.fetch(FetchDescriptor<SubTask>())) ?? []).filter { uids.contains($0.parentUID) }
        let progress = Dictionary(grouping: subs, by: \.parentUID).mapValues { "\($0.filter(\.done).count)/\($0.count)" }
        let events = Dictionary(grouping: WidgetEvent.load(), by: \.dayISO)
        let leaves = ((try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []).filter { !$0.isDraft }
        var personal: [String: [String]] = [:]
        if Prefs.personalStrip, let first = days.min(), let last = days.max() {
            for e in PersonalAgenda.events(from: first, through: last, context: context, calendar: cal) where !e.autoPay {
                personal[e.day.iso, default: []].append(e.title)
            }
        }
        return days.map { day in
            let list = items
                .filter { $0.dayISO == day.iso && $0.status != .moved && $0.status != .cancelled && $0.status != .waiting }
                .filter { filter?.allows($0) ?? true }
                .sorted { a, b in
                    switch (a.minuteOfDay, b.minuteOfDay) {
                    case let (x?, y?): return x < y
                    case (_?, nil): return true
                    case (nil, _?): return false
                    default: return a.priority != b.priority ? a.priority > b.priority : a.order < b.order
                    }
                }
                .map { WidgetItem(uid: $0.uid, title: $0.title, time: $0.timeText, done: $0.status == .done,
                                  orgColor: $0.orgShortName.flatMap { colors[$0] }, priority: $0.priority,
                                  progress: progress[$0.uid], hasReminder: !$0.reminderOffsets.isEmpty) }
            return DaySnapshot(day: day, type: cal.dayType(of: day), items: list, events: events[day.iso] ?? [],
                               filterName: filter?.name,
                               isLeave: leaves.contains { $0.start <= day && $0.end >= day },
                               personal: personal[day.iso] ?? [])
        }
    }

    /// En yakın köprü fırsatı (izin widget'ı için).
    static func nextBridge() -> BridgeSuggestion? {
        let context = ModelContext(AjanStore.shared)
        let records = ((try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []).map(\.record)
        return BridgeAdvisor(calendar: calendar(context: context)).suggestions(from: .today(), days: 120)
            .first { b in !records.contains { $0.start <= b.leaveEnd && $0.end >= b.leaveStart } }
    }

    static func leaveSummary() -> LeaveSummary {
        LeaveData.summary(context: ModelContext(AjanStore.shared))
    }

    /// Önümüzdeki 30 günün kişisel kayıtları (yaklaşan widget'ı için).
    static func personalUpcoming(limit: Int) -> [PersonalEvent] {
        guard Prefs.personalStrip else { return [] }
        let context = ModelContext(AjanStore.shared)
        let today = CivilDate.today()
        return Array(PersonalAgenda.events(from: today, through: today.adding(days: 30), context: context,
                                           calendar: calendar(context: context)).filter { !$0.autoPay }.prefix(limit))
    }

    static func upcoming(limit: Int) -> [Holiday] {
        let context = ModelContext(AjanStore.shared)
        return calendar(context: context).holidays.upcoming(after: .today(), limit: limit)
    }

    /// Gece yarısı veya en geç bir saat sonra yenile.
    static func nextRefresh(from now: Date = .now) -> Date {
        let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86_400))
        return min(midnight, now.addingTimeInterval(3600))
    }

    static func url(_ day: CivilDate) -> URL { URL(string: "ajan://day/\(day.iso)")! }
}
