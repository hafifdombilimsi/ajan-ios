import SwiftUI
import UIKit
import AjandaCore

/// Kullanıcı ayarları (UserDefaults). Faz 2'de widget ile paylaşım için App Group'a taşınacak.
enum SettingsKey {
    static let leaveOpeningBalance = "leave.openingBalance"
    static let leaveOpeningDate = "leave.openingDate"
    static let leaveAnnualDays = "leave.annualDays"
    static let disabledHolidayCategories = "holidays.disabled"
    static let didSeedOrganizations = "seed.organizations"
    static let pendingQuickAdd = "quickAdd.pending"
    static let calendarEnabled = "calendar.enabled"
    static let waterGoal = "water.goal"

    // Faz 5
    static let didSeedTags = "seed.tags"
    static let notificationsOnDevice = "notify.onDevice"
    static let defaultReminder = "notify.defaultReminder"
    static let snoozeShort = "notify.snoozeShort"
    static let snoozeLong = "notify.snoozeLong"
    static let untimedMinute = "notify.untimedMinute"
    static let morningEnabled = "digest.morning"
    static let morningMinute = "digest.morningMinute"
    static let morningWorkdaysOnly = "digest.morningWorkdays"
    static let eveningEnabled = "digest.evening"
    static let eveningMinute = "digest.eveningMinute"
    static let carryMode = "carry.mode"
    static let carryLookback = "carry.lookback"
    static let carrySkipNonWorkdays = "carry.skipNonWorkdays"
    static let lastAutoCarryISO = "carry.lastAuto"
    static let hiddenCalendars = "calendar.hidden"
    static let calendarWrite = "calendar.write"
    static let calendarWriteTarget = "calendar.writeTarget"
    static let calendarSnapshot = "calendar.snapshot"
    static let tagFilter = "tags.filter"
    static let orgAutoTag = "tags.orgAuto"
    static let focusActive = "focus.active"
    static let focusTags = "focus.tags"
    static let focusName = "focus.name"
    static let focusIncludeUntagged = "focus.untagged"
    static let leaveRenewalReminder = "leave.renewalReminder"
    static let leaveBridgeReminder = "leave.bridgeReminder"
    static let askedNotificationPermission = "notify.asked"
    static let recentSearches = "search.recent"
}

enum CarryMode: String, CaseIterable, Identifiable {
    case ask, auto, off
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ask: "Sor"
        case .auto: "Otomatik taşı"
        case .off: "Kapalı"
        }
    }
}

/// Faz 5 ayarlarının varsayılanlarla okunması (uygulama, widget ve kısayollar ortak).
enum Prefs {
    static var d: UserDefaults { AppGroup.defaults }

    private static func int(_ key: String, _ def: Int) -> Int { d.object(forKey: key) as? Int ?? def }
    private static func bool(_ key: String, _ def: Bool) -> Bool { d.object(forKey: key) as? Bool ?? def }

    /// iPhone'da açık, iPad'de kapalı başlar (iki cihaz birden ötmesin).
    @MainActor
    static var notificationsOnDevice: Bool {
        bool(SettingsKey.notificationsOnDevice, UIDevice.current.userInterfaceIdiom != .pad)
    }
    static var defaultReminder: String { d.string(forKey: SettingsKey.defaultReminder) ?? "15" }
    static var snoozeShort: Int { int(SettingsKey.snoozeShort, 10) }
    static var snoozeLong: Int { int(SettingsKey.snoozeLong, 60) }
    static var untimedMinute: Int { int(SettingsKey.untimedMinute, 9 * 60) }
    static var morningEnabled: Bool { bool(SettingsKey.morningEnabled, true) }
    static var morningMinute: Int { int(SettingsKey.morningMinute, 8 * 60) }
    static var morningWorkdaysOnly: Bool { bool(SettingsKey.morningWorkdaysOnly, true) }
    static var eveningEnabled: Bool { bool(SettingsKey.eveningEnabled, true) }
    static var eveningMinute: Int { int(SettingsKey.eveningMinute, 20 * 60 + 30) }
    static var carryMode: CarryMode { CarryMode(rawValue: d.string(forKey: SettingsKey.carryMode) ?? "") ?? .ask }
    static var carryLookback: Int { int(SettingsKey.carryLookback, 7) }
    static var carrySkipNonWorkdays: Bool { bool(SettingsKey.carrySkipNonWorkdays, true) }
    static var orgAutoTag: Bool { bool(SettingsKey.orgAutoTag, true) }
    static var leaveRenewalReminder: Bool { bool(SettingsKey.leaveRenewalReminder, true) }
    static var leaveBridgeReminder: Bool { bool(SettingsKey.leaveBridgeReminder, true) }

    /// Aktif odak filtresi: gösterilecek etiketler (nil = filtre yok)
    static var focusFilter: TagFilter? {
        guard bool(SettingsKey.focusActive, false) else { return nil }
        let tags = (d.string(forKey: SettingsKey.focusTags) ?? "").split(separator: ",").map(String.init)
        guard !tags.isEmpty else { return nil }
        return TagFilter(tagUIDs: Set(tags), includeUntagged: bool(SettingsKey.focusIncludeUntagged, false),
                         name: d.string(forKey: SettingsKey.focusName))
    }
}

/// Etiket filtresi (ekranlar, widget ve odak modu).
struct TagFilter: Hashable {
    var tagUIDs: Set<String>
    var includeUntagged: Bool = false
    var name: String?

    func allows(_ item: AgendaItem) -> Bool {
        let tags = item.tags
        if tags.isEmpty { return includeUntagged }
        return tags.contains { tagUIDs.contains($0) }
    }
}

extension Int {
    /// Gece yarısından dakika → "08:30"
    var clockText: String { String(format: "%02d:%02d", self / 60, self % 60) }
}

extension Holiday.Category: @retroactive Identifiable {
    public var id: String { rawValue }
}

/// Ayarlardan ve çalışılan hafta sonlarından takvim üretir.
func makeWorkCalendar(disabledCategories: String, workedWeekends: [WorkedWeekend]) -> WorkCalendar {
    let disabled = Set(disabledCategories.split(separator: ",").compactMap { Holiday.Category(rawValue: String($0)) })
    let engine = HolidayEngine(enabledCategories: Set(Holiday.Category.allCases).subtracting(disabled))
    return WorkCalendar(workedWeekendDates: Set(workedWeekends.compactMap { CivilDate(iso: $0.dayISO) }),
                        holidays: engine)
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let v = UInt64(s, radix: 16) ?? 0x1E5AFF
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}
