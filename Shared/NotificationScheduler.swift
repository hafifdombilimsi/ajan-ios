import Foundation
import SwiftData
import UserNotifications
import WidgetKit
import AjandaCore

/// Yerel bildirimlerin tek planlayıcısı. Plan her seferinde sıfırdan kurulur (sabit kimliklerle),
/// böylece silinen/tamamlanan görevin bildirimi kendiliğinden düşer.
@MainActor
enum NotificationScheduler {
    enum Category {
        static let task = "TASK"
        static let morning = "MORNING"
        static let evening = "EVENING"
        static let leave = "LEAVE"
        static let weekly = "WEEKLY"
        static let personal = "PERSONAL"
        static let waiting = "WAITING"
    }

    enum Action {
        static let done = "DONE"
        static let snoozeShort = "SNOOZE_SHORT"
        static let snoozeLong = "SNOOZE_LONG"
        static let tomorrow = "TOMORROW"
        static let carryToToday = "CARRY_TODAY"
        static let carryToTomorrow = "CARRY_TOMORROW"
        static let review = "REVIEW"
        static let answered = "ANSWERED"
    }

    static var center: UNUserNotificationCenter { .current() }

    /// Uygulama, takvim etkinliklerini sabah özetine katmak için doldurur (widget sürecinde boş kalır).
    static var eventLines: (@MainActor (CivilDate) -> [DigestComposer.Line])?

    // MARK: Kategoriler ve izin

    static func registerCategories() {
        let short = Prefs.snoozeShort, long = Prefs.snoozeLong
        let task = UNNotificationCategory(identifier: Category.task, actions: [
            UNNotificationAction(identifier: Action.done, title: "Tamamla", options: [],
                                 icon: UNNotificationActionIcon(systemImageName: "checkmark.circle")),
            UNNotificationAction(identifier: Action.snoozeShort, title: "\(ReminderOffsets.duration(short)) sonra", options: [],
                                 icon: UNNotificationActionIcon(systemImageName: "clock")),
            UNNotificationAction(identifier: Action.snoozeLong, title: "\(ReminderOffsets.duration(long)) sonra", options: [],
                                 icon: UNNotificationActionIcon(systemImageName: "clock.arrow.circlepath")),
            UNNotificationAction(identifier: Action.tomorrow, title: "Yarın sabah", options: [],
                                 icon: UNNotificationActionIcon(systemImageName: "sunrise")),
        ], intentIdentifiers: [], options: [])
        let morning = UNNotificationCategory(identifier: Category.morning, actions: [
            UNNotificationAction(identifier: Action.carryToToday, title: "Dünden kalanları bugüne taşı", options: [],
                                 icon: UNNotificationActionIcon(systemImageName: "arrow.uturn.down")),
        ], intentIdentifiers: [], options: [])
        let evening = UNNotificationCategory(identifier: Category.evening, actions: [
            UNNotificationAction(identifier: Action.carryToTomorrow, title: "Açıkları yarına taşı", options: [],
                                 icon: UNNotificationActionIcon(systemImageName: "arrow.right")),
            UNNotificationAction(identifier: Action.review, title: "Gözden geçir", options: [.foreground],
                                 icon: UNNotificationActionIcon(systemImageName: "list.bullet")),
        ], intentIdentifiers: [], options: [])
        let leave = UNNotificationCategory(identifier: Category.leave, actions: [], intentIdentifiers: [], options: [])
        let weekly = UNNotificationCategory(identifier: Category.weekly, actions: [
            UNNotificationAction(identifier: Action.review, title: "Gözden geçir", options: [.foreground],
                                 icon: UNNotificationActionIcon(systemImageName: "calendar.badge.checkmark")),
        ], intentIdentifiers: [], options: [])
        let personal = UNNotificationCategory(identifier: Category.personal, actions: [], intentIdentifiers: [], options: [])
        let waiting = UNNotificationCategory(identifier: Category.waiting, actions: [
            UNNotificationAction(identifier: Action.answered, title: "Cevap geldi", options: [],
                                 icon: UNNotificationActionIcon(systemImageName: "envelope.open")),
            UNNotificationAction(identifier: Action.done, title: "Tamamla", options: [],
                                 icon: UNNotificationActionIcon(systemImageName: "checkmark.circle")),
        ], intentIdentifiers: [], options: [])
        center.setNotificationCategories([task, morning, evening, leave, weekly, personal, waiting])
    }

    static func isAuthorized() async -> Bool {
        let s = await center.notificationSettings()
        return s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    @discardableResult
    static func requestAuthorization() async -> Bool {
        AppGroup.defaults.set(true, forKey: SettingsKey.askedNotificationPermission)
        let ok = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if ok { await rebuild() }
        return ok
    }

    // MARK: Plan

    private static var pending: Task<Void, Never>?

    /// Kısa aralıklı değişiklikleri tek planlamada toplar.
    static func scheduleRebuild() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await rebuild()
        }
    }

    /// Bir görevin bekleyen bildirimlerini kaldırır (widget'tan tamamlanınca).
    static func removeItem(_ uid: String) async {
        let ids = await center.pendingNotificationRequests()
            .filter { ($0.content.userInfo["uid"] as? String) == uid }
            .map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    static func rebuild(context given: ModelContext? = nil) async {
        guard Prefs.notificationsOnDevice else {
            center.removeAllPendingNotificationRequests()
            return
        }
        guard await isAuthorized() else { return }
        let context = given ?? AjanStore.shared.mainContext
        let plan = makePlan(context: context, now: LocalMoment(date: .now))
        center.removeAllPendingNotificationRequests()
        for n in plan {
            try? await center.add(request(for: n))
        }
    }

    static func request(for n: PlannedNotification) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = n.title
        content.body = n.body
        if Prefs.hideNotificationTitles {
            switch n.kind {
            case .task, .snooze:
                content.title = "Ajan hatırlatma"
                content.body = "Bir görevin zamanı geldi. Ayrıntı için dokun."
            case .waiting:
                content.title = "Cevap beklenen iş"
                content.body = "Ayrıntı için dokun."
            case .morning, .evening, .weekly:
                content.body = "Ayrıntı için dokun."
            default:
                break
            }
        }
        content.sound = .default
        content.threadIdentifier = n.kind == .task || n.kind == .snooze ? "day-\(n.at.day.iso)" : n.kind.rawValue
        var info: [String: String] = ["kind": n.id.hasPrefix("report-") ? "report" : n.kind.rawValue, "day": n.at.day.iso]
        if let uid = n.itemUID { info["uid"] = uid }
        content.userInfo = info
        switch n.kind {
        case .task, .snooze: content.categoryIdentifier = Category.task
        case .morning: content.categoryIdentifier = Category.morning
        case .evening: content.categoryIdentifier = Category.evening
        case .leave: content.categoryIdentifier = Category.leave
        case .weekly: content.categoryIdentifier = Category.weekly
        case .personal: content.categoryIdentifier = Category.personal
        case .waiting: content.categoryIdentifier = Category.waiting
        }
        if let f = n.filterKey, !f.isEmpty { content.filterCriteria = f }
        if n.kind == .morning || n.kind == .evening { content.relevanceScore = 0.8 }
        let comps = DateComponents(year: n.at.day.year, month: n.at.day.month, day: n.at.day.day,
                                   hour: n.at.hour, minute: n.at.minuteOfHour)
        return UNNotificationRequest(identifier: n.id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }

    /// Görev hatırlatmaları + 7 günlük sabah/akşam özetleri + izin uyarıları (en fazla 64).
    static func makePlan(context: ModelContext, now: LocalMoment) -> [PlannedNotification] {
        let today = now.day
        let calendar = AjanCalendar.make(context: context)
        let fromISO = today.adding(days: -max(1, Prefs.carryLookback)).iso
        let toISO = today.adding(days: 62).iso
        let open = ItemStatus.open.rawValue
        let items = ((try? context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate { $0.statusRaw == open }))) ?? [])
            .filter { $0.dayISO >= fromISO && $0.dayISO <= toISO }
        let tasks = items.compactMap(plannerTask)

        var digests: [PlannedNotification] = []
        let byDay = Dictionary(grouping: items, by: \.dayISO)
        let lookback = Prefs.carryLookback
        let missedCount = { (day: CivilDate) -> Int in
            let fromMissed = day.adding(days: -lookback).iso
            let dayISO = day.iso
            return items.filter { $0.dayISO < dayISO && $0.dayISO >= fromMissed && $0.seriesUID == nil }.count
        }
        let personal = Dictionary(grouping: PersonalAgenda.events(from: today, through: today.adding(days: 6),
                                                                  context: context, calendar: calendar, today: today),
                                  by: \.day)
        let weeklyDay = weeklyReviewDay(from: today)
        for offset in 0..<7 {
            let day = today.adding(days: offset)
            let dayItems = byDay[day.iso] ?? []
            let personalLine = PersonalAgenda.digestLine(personal[day] ?? [])
            var personalCovered = false
            if Prefs.morningEnabled {
                let at = LocalMoment(day: day, minute: Prefs.morningMinute)
                let holiday: String? = {
                    if case .holiday(let h) = calendar.dayType(of: day) { return h.name }
                    return nil
                }()
                let skip = Prefs.morningWorkdaysOnly && !calendar.isWorkday(day) && holiday == nil
                let carried = offset == 0 && Prefs.carryMode != .off ? missedCount(day) : 0
                if at > now, !skip {
                    if let text = DigestComposer.morning(open: dayItems.map(line), events: eventLines?(day) ?? [],
                                                         carried: carried, holidayName: holiday) {
                        let body = text.body + (personalLine.map { " Ayrıca: \($0)." } ?? "")
                        digests.append(PlannedNotification(id: "morning-\(day.iso)", kind: .morning, at: at,
                                                           title: text.title, body: body))
                        personalCovered = true
                    } else if let personalLine {
                        digests.append(PlannedNotification(id: "morning-\(day.iso)", kind: .morning, at: at,
                                                           title: "Günaydın", body: "Bugün: \(personalLine)."))
                        personalCovered = true
                    }
                }
            }
            if !personalCovered, let personalLine {
                let at = LocalMoment(day: day, minute: Prefs.personalReminderMinute)
                if at > now {
                    digests.append(PlannedNotification(id: "personal-\(day.iso)", kind: .personal, at: at,
                                                       title: "Bugün", body: personalLine))
                }
            }
            if Prefs.weeklyReviewEnabled, day == weeklyDay {
                let at = LocalMoment(day: day, minute: Prefs.weeklyReviewMinute)
                if at > now {
                    let text = weeklyText(context: context, day: day)
                    digests.append(PlannedNotification(id: "weekly-\(day.iso)", kind: .weekly, at: at,
                                                       title: text.title, body: text.body))
                }
                continue
            }
            if Prefs.eveningEnabled {
                let at = LocalMoment(day: day, minute: Prefs.eveningMinute)
                // Akşamki tamamlanan sayısı planlama anında bilinmez; açık olanlar üstünden yazılır,
                // plan her değişiklikte yenilendiği için güncel kalır.
                let doneCount = offset == 0 ? doneToday(context: context, day: day) : 0
                let tomorrow = byDay[day.adding(days: 1).iso] ?? []
                if at > now, !(dayItems.isEmpty && doneCount == 0),
                   let text = DigestComposer.evening(done: doneCount, open: dayItems.map(line), tomorrow: tomorrow.map(line)) {
                    digests.append(PlannedNotification(id: "evening-\(day.iso)", kind: .evening, at: at,
                                                       title: text.title, body: text.body))
                }
            }
        }

        let leave = leaveNotifications(context: context, calendar: calendar, now: now)
            + personalAdvance(context: context, calendar: calendar, now: now)
            + reportNotice(calendar: calendar, now: now)
            + waitingNotifications(AgendaOps.waiting(context: context), calendar: calendar, now: now)
        let planner = NotificationPlanner(untimedMinute: Prefs.untimedMinute, eveningMinute: Prefs.eveningMinute,
                                          limit: 64 - digests.count - leave.count)
        return planner.plan(tasks: tasks, now: now) + digests + leave
    }

    private static func plannerTask(_ item: AgendaItem) -> PlannerTask? {
        let snooze = item.snoozedUntil.map { LocalMoment(date: $0) }
        guard !item.reminderOffsets.isEmpty || snooze != nil else { return nil }
        return PlannerTask(uid: item.uid, title: item.title, day: item.day, minuteOfDay: item.minuteOfDay,
                           offsets: item.offsets, snoozedUntil: snooze, context: item.orgShortName,
                           filterKey: item.tagUIDs.isEmpty ? nil : item.tagUIDs, priority: item.priority)
    }

    /// Cevap bekleyen her iş için sıradaki "cevap geldi mi?" hatırlatması; cevap gelmedikçe her planda yenilenir.
    static func waitingNotifications(_ items: [AgendaItem], calendar: WorkCalendar, now: LocalMoment) -> [PlannedNotification] {
        let every = Prefs.waitingDays
        let list = items.map { item -> PlannedNotification in
            let since = item.waitingSince
            let at = WaitingPlanner.nextReminder(since: since, every: every, minute: Prefs.untimedMinute, now: now, calendar: calendar)
            let who = [item.orgShortName ?? "", item.contactName].filter { !$0.isEmpty }
            let body = (who + ["\(since.days(to: at.day)) gündür cevap bekliyorsun"]).joined(separator: " · ")
            return PlannedNotification(id: "waiting-\(item.uid)", kind: .waiting, at: at, title: "Cevap geldi mi? \(item.title)",
                                       body: body, itemUID: item.uid, filterKey: item.tagUIDs.isEmpty ? nil : item.tagUIDs)
        }
        return Array(list.sorted { $0.at < $1.at }.prefix(10))
    }

    /// Yalnızca bu görevin bildirimlerini ekler. Paylaşım eklentisi tam planı kuramaz (takvim
    /// etkinliklerini göremez); uygulama açılınca plan baştan kurulur.
    static func addItem(_ item: AgendaItem, context: ModelContext) async {
        guard Prefs.notificationsOnDevice else { return }
        guard await isAuthorized() else { return }
        let now = LocalMoment(date: .now)
        var plan: [PlannedNotification] = []
        if item.status == .waiting {
            plan = waitingNotifications([item], calendar: AjanCalendar.make(context: context), now: now)
        } else if let task = plannerTask(item) {
            plan = NotificationPlanner(untimedMinute: Prefs.untimedMinute, eveningMinute: Prefs.eveningMinute)
                .plan(tasks: [task], now: now)
        }
        for n in plan { try? await center.add(request(for: n)) }
    }

    /// Bugünden itibaren 7 gün içinde gözden geçirme günü.
    static func weeklyReviewDay(from today: CivilDate) -> CivilDate? {
        (0..<7).map { today.adding(days: $0) }.first { $0.weekday.rawValue == Prefs.weeklyReviewWeekday }
    }

    static func weeklyText(context: ModelContext, day: CivilDate) -> (title: String, body: String) {
        let start = day.startOfWeek
        let fromISO = start.iso, toISO = day.iso
        let nextFrom = start.adding(days: 7).iso, nextTo = start.adding(days: 13).iso
        let all = ((try? context.fetch(FetchDescriptor<AgendaItem>())) ?? [])
            .filter { $0.dayISO >= fromISO && $0.dayISO <= nextTo }
        let week = all.filter { $0.dayISO <= toISO }
        let next = all.filter { $0.dayISO >= nextFrom && $0.status == .open }
        let counts = Dictionary(grouping: next, by: \.day).mapValues(\.count)
        let busiest = counts.max { $0.value < $1.value }.map { (day: $0.key, count: $0.value) }
        return WeeklyReviewComposer.notification(done: week.filter { $0.status == .done }.count,
                                                 open: week.filter { $0.status == .open }.count,
                                                 nextWeek: next.count, busiest: busiest)
    }

    /// Kişisel kayıtların "gün önce" hatırlatmaları (doğum günü, fatura, araç).
    static func personalAdvance(context: ModelContext, calendar: WorkCalendar, now: LocalMoment) -> [PlannedNotification] {
        let today = now.day
        let minute = Prefs.personalReminderMinute
        var out: [PlannedNotification] = []
        let events = PersonalAgenda.events(from: today.adding(days: 1), through: today.adding(days: 45),
                                           context: context, calendar: calendar, today: today)
        let dates = Dictionary(((try? context.fetch(FetchDescriptor<PersonalDate>())) ?? []).map { ($0.uid, $0) },
                               uniquingKeysWith: { a, _ in a })
        let bills = Dictionary(((try? context.fetch(FetchDescriptor<Bill>())) ?? []).map { ($0.uid, $0) },
                               uniquingKeysWith: { a, _ in a })
        let vdates = Dictionary(((try? context.fetch(FetchDescriptor<VehicleDate>())) ?? []).map { ($0.uid, $0) },
                                uniquingKeysWith: { a, _ in a })
        let assets = Dictionary(((try? context.fetch(FetchDescriptor<OrgAsset>())) ?? []).map { ($0.uid, $0) },
                                uniquingKeysWith: { a, _ in a })
        // Aynı kurumda aynı gün biten cihazlar tek bildirimde toplanır
        var expiring: [String: (at: LocalMoment, before: Int, day: CivilDate, org: String, titles: [String], names: [String])] = [:]
        for e in events where !e.autoPay {
            let before: [Int]
            switch e.kind {
            case .date: before = [dates[e.refUID]?.remindDaysBefore ?? 0]
            case .bill: before = [bills[e.refUID]?.remindDaysBefore ?? 0]
            case .vehicle: before = vdates[e.refUID]?.reminderDays ?? []
            case .asset:
                guard let a = assets[e.refUID] else { continue }
                for n in a.expiryReminderDays where n > 0 {
                    let at = LocalMoment(day: e.day.adding(days: -n), minute: minute)
                    guard at > now else { continue }
                    let key = "\(a.orgShortName)-\(e.day.iso)-\(n)"
                    var group = expiring[key] ?? (at, n, e.day, a.orgShortName, [], [])
                    group.titles.append(e.title)
                    if !group.names.contains(a.name) { group.names.append(a.name) }
                    expiring[key] = group
                }
                continue
            }
            for n in before where n > 0 {
                let at = LocalMoment(day: e.day.adding(days: -n), minute: minute)
                guard at > now else { continue }
                out.append(PlannedNotification(id: "advance-\(e.id)-\(n)", kind: .personal, at: at,
                                               title: e.title, body: "\(n) gün sonra · \(e.day.shortTurkish) \(e.day.weekday.turkishName)"))
            }
        }
        for (key, g) in expiring {
            let when = "\(g.before) gün sonra · \(g.day.shortTurkish) \(g.day.weekday.turkishName)"
            let single = g.titles.count == 1
            out.append(PlannedNotification(
                id: "advance-asset-\(key)", kind: .personal, at: g.at,
                title: single ? g.titles[0] : "\(g.org) · \(g.titles.count) garanti / bakım bitiyor",
                body: single ? when : when + " · " + g.names.prefix(3).joined(separator: ", ") + (g.names.count > 3 ? "…" : "")))
        }
        return Array(out.sorted { $0.at < $1.at }.prefix(8))
    }

    /// Ayın son iş günü 17:00: "Faaliyet raporun hazır".
    static func reportNotice(calendar: WorkCalendar, now: LocalMoment) -> [PlannedNotification] {
        guard Prefs.activityReportNotice else { return [] }
        let day = calendar.workdayOnOrBefore(now.day.lastDayOfMonth)
        let at = LocalMoment(day: day, minute: 17 * 60)
        guard at > now else { return [] }
        return [PlannedNotification(id: "report-\(day.iso)", kind: .personal, at: at, title: "Faaliyet raporun hazır",
                                    body: "\(day.monthName) ayının iş kayıtlarından rapor hazır. Dokun, PDF ya da Excel olarak paylaş.")]
    }

    private static func line(_ item: AgendaItem) -> DigestComposer.Line {
        DigestComposer.Line(title: item.title, minute: item.minuteOfDay, priority: item.priority)
    }

    private static func doneToday(context: ModelContext, day: CivilDate) -> Int {
        let iso = day.iso
        let done = ItemStatus.done.rawValue
        return (try? context.fetchCount(FetchDescriptor<AgendaItem>(predicate: #Predicate {
            $0.dayISO == iso && $0.statusRaw == done
        }))) ?? 0
    }

    /// İzin yenileme uyarısı (60 ve 14 gün önce) ve köprü fırsatı (30 gün önce).
    static func leaveNotifications(context: ModelContext, calendar: WorkCalendar, now: LocalMoment) -> [PlannedNotification] {
        var out: [PlannedNotification] = []
        let leaves = (try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []
        let summary = LeaveData.summary(context: context)
        if Prefs.leaveRenewalReminder, summary.balance > 0 {
            for before in [60, 14] {
                let day = summary.nextRenewal.adding(days: -before)
                let at = LocalMoment(day: day, minute: 10 * 60)
                guard at > now else { continue }
                let planned = summary.planned > 0 ? ", \(DayCount.text(summary.planned)) günü planlı" : ""
                out.append(PlannedNotification(
                    id: "leave-renewal-\(day.iso)", kind: .leave, at: at, title: "İzin yenileniyor",
                    body: "\(summary.nextRenewal.shortTurkish)'ta yeni yıl izni eklenecek. Şu an \(DayCount.text(summary.balance)) gün bakiyen var\(planned)."))
            }
        }
        if Prefs.leaveBridgeReminder {
            let records = leaves.map(\.record)
            let bridges = BridgeAdvisor(calendar: calendar).suggestions(from: now.day.adding(days: 30), days: 60)
                .filter { b in !records.contains { $0.start <= b.leaveEnd && $0.end >= b.leaveStart } }
            for b in bridges.prefix(2) {
                let at = LocalMoment(day: b.leaveStart.adding(days: -30), minute: 10 * 60)
                guard at > now else { continue }
                out.append(PlannedNotification(
                    id: "leave-bridge-\(b.id)", kind: .leave, at: at, title: "Köprü fırsatı: \(b.holidayName)",
                    body: "\(b.leaveStart.shortTurkish) \(b.leaveStart.weekday.turkishName) için \(b.headline). Bir ay kaldı, izni şimdiden planla."))
            }
        }
        return out
    }
}

/// İzin özeti (uygulama, widget ve bildirimler ortak).
enum LeaveData {
    static func policy() -> LeavePolicy {
        let d = AppGroup.defaults
        return LeavePolicy(
            annualDays: d.object(forKey: SettingsKey.leaveAnnualDays) as? Double ?? 20,
            openingBalance: d.object(forKey: SettingsKey.leaveOpeningBalance) as? Double ?? 10,
            openingDate: CivilDate(iso: d.string(forKey: SettingsKey.leaveOpeningDate) ?? "") ?? CivilDate(2026, 12, 8))
    }

    static func summary(context: ModelContext) -> LeaveSummary {
        let leaves = ((try? context.fetch(FetchDescriptor<LeaveEntry>())) ?? []).filter { !$0.isDraft }
        return LeaveCalculator(policy: policy(), calendar: AjanCalendar.make(context: context))
            .summary(on: .today(), records: leaves.map(\.record))
    }
}
