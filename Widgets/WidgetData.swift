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
    var id: String { uid }
}

struct DaySnapshot: Hashable {
    let day: CivilDate
    let type: DayType
    let items: [WidgetItem]
    var open: Int { items.filter { !$0.done }.count }
    var total: Int { items.count }
}

/// Widget'ların ortak depodan okuduğu veriler.
enum WidgetData {
    static func calendar(context: ModelContext) -> WorkCalendar {
        let worked = (try? context.fetch(FetchDescriptor<WorkedWeekend>())) ?? []
        let disabled = AppGroup.defaults.string(forKey: SettingsKey.disabledHolidayCategories) ?? ""
        return makeWorkCalendar(disabledCategories: disabled, workedWeekends: worked)
    }

    static func days(_ days: [CivilDate]) -> [DaySnapshot] {
        let context = ModelContext(AjanStore.shared)
        let cal = calendar(context: context)
        let isos = days.map(\.iso)
        let items = (try? context.fetch(FetchDescriptor<AgendaItem>(
            predicate: #Predicate { isos.contains($0.dayISO) }, sortBy: [SortDescriptor(\.order)]))) ?? []
        let orgs = (try? context.fetch(FetchDescriptor<OrgEntry>())) ?? []
        let colors = Dictionary(orgs.map { ($0.shortName, $0.colorHex) }, uniquingKeysWith: { a, _ in a })
        return days.map { day in
            let list = items
                .filter { $0.dayISO == day.iso && $0.status != .moved && $0.status != .cancelled }
                .sorted { ($0.minuteOfDay ?? Int.max, $0.order) < ($1.minuteOfDay ?? Int.max, $1.order) }
                .map { WidgetItem(uid: $0.uid, title: $0.title, time: $0.timeText, done: $0.status == .done,
                                  orgColor: $0.orgShortName.flatMap { colors[$0] }) }
            return DaySnapshot(day: day, type: cal.dayType(of: day), items: list)
        }
    }

    static func leaveSummary() -> LeaveSummary {
        let context = ModelContext(AjanStore.shared)
        let leaves = (try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []
        let d = AppGroup.defaults
        let policy = LeavePolicy(
            annualDays: d.object(forKey: SettingsKey.leaveAnnualDays) as? Double ?? 20,
            openingBalance: d.object(forKey: SettingsKey.leaveOpeningBalance) as? Double ?? 10,
            openingDate: CivilDate(iso: d.string(forKey: SettingsKey.leaveOpeningDate) ?? "") ?? CivilDate(2026, 12, 8))
        return LeaveCalculator(policy: policy, calendar: calendar(context: context))
            .summary(on: .today(), records: leaves.map(\.record))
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
