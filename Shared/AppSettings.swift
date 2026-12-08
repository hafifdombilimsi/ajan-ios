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
