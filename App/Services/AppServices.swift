import SwiftUI
import SwiftData
import UserNotifications
import BackgroundTasks
import EventKit
import WidgetKit
import AjandaCore

/// Bildirim eylemleri ve arka plan yenilemesi.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NotificationScheduler.registerCategories()
        NotificationScheduler.eventLines = { day in CalendarStore.shared.digestLines(on: day) }
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        let info = response.notification.request.content.userInfo
        let uid = info["uid"] as? String
        let day = info["day"] as? String
        let kind = info["kind"] as? String
        await NotificationActions.handle(action: action, uid: uid, dayISO: day, kind: kind)
    }
}

@MainActor
enum NotificationActions {
    static func handle(action: String, uid: String?, dayISO: String?, kind: String?) async {
        let context = AjanStore.shared.mainContext
        let A = NotificationScheduler.Action.self
        switch action {
        case A.done:
            if let uid, let item = AgendaOps.item(uid: uid, context: context) { item.status = .done }
        case A.answered:
            if let uid, let item = AgendaOps.item(uid: uid, context: context) { AgendaOps.answerArrived(item) }
        case A.snoozeShort, A.snoozeLong:
            let minutes = action == A.snoozeShort ? Prefs.snoozeShort : Prefs.snoozeLong
            if let uid, let item = AgendaOps.item(uid: uid, context: context) {
                item.snoozedUntil = Date().addingTimeInterval(Double(minutes) * 60)
            }
        case A.tomorrow:
            if let uid, let item = AgendaOps.item(uid: uid, context: context) {
                let tomorrow = CivilDate.today().adding(days: 1)
                let copy = item.day < tomorrow ? AgendaOps.move(item, to: tomorrow, context: context) : item
                copy.snoozedUntil = LocalMoment(day: tomorrow, minute: Prefs.untimedMinute).date()
            }
        case A.carryToToday:
            CarryOver.carryMissed(context: context)
        case A.carryToTomorrow:
            CarryOver.carryTodayToTomorrow(context: context)
        case A.review:
            DeepLinkInbox.shared.url = URL(string: kind == "weekly" ? "ajan://weekly" : "ajan://review")
        case UNNotificationDefaultActionIdentifier:
            if kind == "evening" {
                DeepLinkInbox.shared.url = URL(string: "ajan://review")
            } else if kind == "weekly" {
                DeepLinkInbox.shared.url = URL(string: "ajan://weekly")
            } else if kind == "waiting" {
                DeepLinkInbox.shared.url = URL(string: "ajan://waiting")
            } else if kind == "report" {
                DeepLinkInbox.shared.url = URL(string: "ajan://report")
            } else if let dayISO {
                DeepLinkInbox.shared.url = URL(string: "ajan://day/\(dayISO)")
            }
        default:
            break
        }
        try? context.save()
        WidgetCenter.shared.reloadAllTimelines()
        await NotificationScheduler.rebuild(context: context)
    }
}

/// Bildirimden gelen "şu güne git" isteği.
@Observable
@MainActor
final class DeepLinkInbox {
    static let shared = DeepLinkInbox()
    var url: URL?
}

/// Açılışta, öne gelişte, iCloud içe aktarmasında ve arka plan yenilemesinde çalışan bakım.
@MainActor
enum AppMaintenance {
    static let refreshTaskID = "com.hafifdombilimsi.ajan.refresh"
    private static var lastRun: Date = .distantPast

    /// Arka plan yenilemesi (BGAppRefreshTask)
    static func runInBackground() async {
        await run(context: AjanStore.shared.mainContext, force: true)
    }

    static func run(context: ModelContext, force: Bool = false) async {
        guard force || Date().timeIntervalSince(lastRun) > 20 else { return }
        lastRun = Date()
        seedTagsIfNeeded(context: context)
        removeDuplicateTags(context: context)
        SeriesEngine.removeDuplicates(context: context)
        SeriesEngine.generateAll(context: context, calendar: AjanCalendar.make(context: context))
        autoCarryIfNeeded(context: context)
        seedTemplatesIfNeeded(context: context)
        AgendaOps.removeDuplicateTemplates(context: context)
        try? context.save()
        SpotlightIndexer.reindexIfNeeded(context: context)
        AutoBackup.runIfDue(context: context)
        CalendarStore.shared.writeWidgetSnapshot()
        WidgetCenter.shared.reloadAllTimelines()
        await NotificationScheduler.rebuild(context: context)
        scheduleBackgroundRefresh()
    }

    static func seedTagsIfNeeded(context: ModelContext) {
        guard !AppGroup.defaults.bool(forKey: SettingsKey.didSeedTags) else { return }
        if ((try? context.fetchCount(FetchDescriptor<TagEntry>())) ?? 0) == 0 {
            for (i, (name, color, symbol)) in AjanSchema.seedTags.enumerated() {
                context.insert(TagEntry(name: name, colorHex: color, symbol: symbol, order: i))
            }
        }
        AppGroup.defaults.set(true, forKey: SettingsKey.didSeedTags)
    }

    static func seedTemplatesIfNeeded(context: ModelContext) {
        guard !AppGroup.defaults.bool(forKey: SettingsKey.didSeedTemplates) else { return }
        if ((try? context.fetchCount(FetchDescriptor<TaskTemplate>())) ?? 0) == 0 {
            for (i, t) in AjanSchema.seedTemplates.enumerated() {
                let tpl = TaskTemplate(name: t.name, title: t.title, order: i)
                tpl.stepsText = t.steps
                context.insert(tpl)
            }
        }
        AppGroup.defaults.set(true, forKey: SettingsKey.didSeedTemplates)
    }

    /// İki cihaz da başlangıç etiketlerini eklemişse iCloud birleşmesinden sonra çiftleri temizler.
    static func removeDuplicateTags(context: ModelContext) {
        guard let tags = try? context.fetch(FetchDescriptor<TagEntry>(sortBy: [SortDescriptor(\.createdAt)])) else { return }
        var seen: [String: String] = [:]
        var remap: [String: String] = [:]
        for t in tags {
            let key = TurkishText.fold(t.name)
            if let keep = seen[key] { remap[t.uid] = keep; context.delete(t) } else { seen[key] = t.uid }
        }
        guard !remap.isEmpty else { return }
        let items = (try? context.fetch(FetchDescriptor<AgendaItem>())) ?? []
        for item in items where !item.tagUIDs.isEmpty {
            let mapped = item.tags.map { remap[$0] ?? $0 }
            if mapped != item.tags { item.tags = mapped }
        }
    }

    static func autoCarryIfNeeded(context: ModelContext) {
        guard Prefs.carryMode == .auto else { return }
        let today = CivilDate.today().iso
        guard AppGroup.defaults.string(forKey: SettingsKey.lastAutoCarryISO) != today else { return }
        CarryOver.carryMissed(context: context)
        AppGroup.defaults.set(today, forKey: SettingsKey.lastAutoCarryISO)
    }

    static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskID)
        request.earliestBeginDate = Date().addingTimeInterval(4 * 3600)
        try? BGTaskScheduler.shared.submit(request)
    }
}
