import Foundation
import SwiftData
import AjandaCore

/// Yalnızca simülatör görüntüleri için: "-demoData YES" ile açılınca boş depoya örnek veri koyar.
@MainActor
enum DemoData {
    static func seedIfRequested(context: ModelContext) {
        guard UserDefaults.standard.bool(forKey: "demoData"),
              ((try? context.fetchCount(FetchDescriptor<AgendaItem>())) ?? 0) == 0 else { return }
        let today = CivilDate.today()
        let samples: [(String, Int, Int?, String?)] = [
            ("EGM DWDM arıza", 0, 9 * 60, "EGM"), ("BOTAŞ NTP kontrol", 0, nil, "BOTAŞ"),
            ("Haftalık rapor", 0, 16 * 60, nil), ("Jandarma storage", 1, 10 * 60, "JGK"),
            ("Kars KOM ziyareti", 2, nil, nil), ("Toplantı hazırlığı", 3, 14 * 60, nil),
            ("Yedekleme testi", -1, nil, "EGM"),
        ]
        for (i, s) in samples.enumerated() {
            let item = AgendaItem(title: s.0, day: today.adding(days: s.1), minuteOfDay: s.2, orgShortName: s.3, order: i)
            if i == 6 { item.status = .done }
            context.insert(item)
        }
        let p = PersonalDate(kind: "birthday", name: "Annem", month: today.month, day: today.day, year: 1965)
        context.insert(p)
        let bill = Bill(name: "Elektrik", category: "electric", rule: .monthly(day: min(today.day + 2, 28)), start: today)
        bill.amountKurus = 84_550
        context.insert(bill)
        context.insert(OvertimeEntry(day: today.adding(days: -3), minutes: 480, kind: .sunday, note: "Bakım çalışması"))
        context.insert(Expense(day: today, amount: 12_500, category: .taxi))
        context.insert(LeaveEntry(start: today.adding(days: 10), end: today.adding(days: 12), type: .annual))
        try? context.save()
    }
}
