import Foundation
import SwiftData
import AjandaCore

/// Görev / plan / randevu. Tarih, sorgu kolaylığı için "YYYY-MM-DD" metni olarak saklanır.
@Model
final class AgendaItem {
    /// Widget ve kısayollardan erişim için kalıcı kimlik
    var uid: String = UUID().uuidString
    var title: String = ""
    var dayISO: String = ""
    /// Gece yarısından itibaren dakika; nil = saatsiz
    var minuteOfDay: Int?
    var statusRaw: String = ItemStatus.open.rawValue
    /// Eşleşen kurumun kısaltması (EGM, BOTAŞ...)
    var orgShortName: String?
    var order: Int = 0
    /// Ertelenerek bu güne gelmişse, geldiği gün
    var movedFromISO: String?
    var createdAt: Date = Date()

    // Faz 5
    /// Görev notu
    var detail: String = ""
    /// 0 yok, 1 düşük, 2 orta, 3 yüksek
    var priority: Int = 0
    /// Hatırlatma: kaç dakika önce, "0,15,60"
    var reminderOffsets: String = ""
    /// Bildirimden ertelendiyse yeni an
    var snoozedUntil: Date?
    /// ",uid1,uid2," biçiminde etiketler
    var tagUIDs: String = ""
    /// Tekrarlayan serinin kimliği
    var seriesUID: String?
    /// Takvim etkinliğinden üretildiyse kaynak
    var calendarEventID: String?
    var completedAt: Date?
    /// Kaç kez kaçırılan iş olarak taşındı
    var carriedCount: Int = 0

    init(title: String, day: CivilDate, minuteOfDay: Int? = nil, orgShortName: String? = nil, order: Int = 0) {
        self.title = title
        self.dayISO = day.iso
        self.minuteOfDay = minuteOfDay
        self.orgShortName = orgShortName
        self.order = order
    }

    var status: ItemStatus {
        get { ItemStatus(rawValue: statusRaw) ?? .open }
        set {
            statusRaw = newValue.rawValue
            completedAt = newValue == .done ? (completedAt ?? Date()) : nil
            if newValue != .open { snoozedUntil = nil }
        }
    }

    var offsets: [Int] {
        get { ReminderOffsets.parse(reminderOffsets) }
        set { reminderOffsets = ReminderOffsets.format(newValue) }
    }

    var tags: [String] {
        get { tagUIDs.split(separator: ",").map(String.init) }
        set { tagUIDs = newValue.isEmpty ? "" : "," + Array(Set(newValue)).sorted().joined(separator: ",") + "," }
    }

    func hasTag(_ uid: String) -> Bool { tagUIDs.contains("," + uid + ",") }

    var priorityMark: String? {
        priority > 0 ? String(repeating: "!", count: min(priority, 3)) : nil
    }

    var day: CivilDate { CivilDate(iso: dayISO) ?? .today() }

    var timeText: String? {
        guard let m = minuteOfDay else { return nil }
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}

enum ItemStatus: String, Codable, CaseIterable {
    case open, done, moved, cancelled

    var title: String {
        switch self {
        case .open: "Açık"
        case .done: "Tamamlandı"
        case .moved: "Taşındı"
        case .cancelled: "İptal"
        }
    }
}

@Model
final class DayNote {
    var dayISO: String = ""
    var text: String = ""
    /// İçilen bardak su (ajandadaki 7 bardak gibi)
    var water: Int = 0
    var updatedAt: Date = Date()

    init(day: CivilDate, text: String = "") {
        self.dayISO = day.iso
        self.text = text
    }
}

@Model
final class LeaveEntry {
    var startISO: String = ""
    var endISO: String = ""
    var typeRaw: String = LeaveType.annual.rawValue
    var note: String = ""
    var createdAt: Date = Date()

    init(start: CivilDate, end: CivilDate, type: LeaveType, note: String = "") {
        self.startISO = start.iso
        self.endISO = end.iso
        self.typeRaw = type.rawValue
        self.note = note
    }

    var type: LeaveType { LeaveType(rawValue: typeRaw) ?? .annual }
    var start: CivilDate { CivilDate(iso: startISO) ?? .today() }
    var end: CivilDate { CivilDate(iso: endISO) ?? .today() }
    var record: LeaveRecord { LeaveRecord(start: start, end: end, type: type, note: note) }
}

@Model
final class OrgEntry {
    var name: String = ""
    var shortName: String = ""
    var colorHex: String = "#1E5AFF"
    var createdAt: Date = Date()

    init(name: String, shortName: String, colorHex: String) {
        self.name = name
        self.shortName = shortName
        self.colorHex = colorHex
    }

    var organization: Organization {
        Organization(name: name, shortName: shortName, colorHex: colorHex)
    }
}

/// Yoğun dönemde çalışılan hafta sonu günü.
@Model
final class WorkedWeekend {
    var dayISO: String = ""
    init(day: CivilDate) { self.dayISO = day.iso }
}

/// Fiziksel ajanda sayfası taraması.
@Model
final class PageScan {
    var dayISO: String = ""
    @Attribute(.externalStorage) var imageData: Data?
    var ocrText: String = ""
    var createdAt: Date = Date()

    init(day: CivilDate, imageData: Data?, ocrText: String) {
        self.dayISO = day.iso
        self.imageData = imageData
        self.ocrText = ocrText
    }
}

/// Günlük alışkanlık (spor, kitap, ilaç...).
@Model
final class Habit {
    var uid: String = UUID().uuidString
    var name: String = ""
    var symbol: String = "star"
    var colorHex: String = "#1E5AFF"
    var order: Int = 0
    var createdAt: Date = Date()

    init(name: String, symbol: String, colorHex: String, order: Int) {
        self.name = name
        self.symbol = symbol
        self.colorHex = colorHex
        self.order = order
    }
}

@Model
final class HabitCheck {
    var habitUID: String = ""
    var dayISO: String = ""

    init(habitUID: String, day: CivilDate) {
        self.habitUID = habitUID
        self.dayISO = day.iso
    }
}

/// Etiket (kategori): İş, Kişisel...
@Model
final class TagEntry {
    var uid: String = UUID().uuidString
    var name: String = ""
    var colorHex: String = "#1E5AFF"
    var symbol: String = "tag"
    var order: Int = 0
    var createdAt: Date = Date()

    init(name: String, colorHex: String, symbol: String, order: Int) {
        self.name = name
        self.colorHex = colorHex
        self.symbol = symbol
        self.order = order
    }
}

/// Görevin içindeki küçük adım.
@Model
final class SubTask {
    var uid: String = UUID().uuidString
    var parentUID: String = ""
    var title: String = ""
    var done: Bool = false
    var order: Int = 0
    var createdAt: Date = Date()

    init(parentUID: String, title: String, order: Int) {
        self.parentUID = parentUID
        self.title = title
        self.order = order
    }
}

/// Tekrarlayan görev serisi; görevler önümüzdeki günler için bundan üretilir.
@Model
final class RecurringSeries {
    var uid: String = UUID().uuidString
    var title: String = ""
    var ruleJSON: String = ""
    var startISO: String = ""
    var minuteOfDay: Int?
    var orgShortName: String?
    var tagUIDs: String = ""
    var reminderOffsets: String = ""
    var priority: Int = 0
    var detail: String = ""
    /// ",2027-01-04,2027-01-11," atlanan günler
    var skippedISOs: String = ""
    var generatedThroughISO: String = ""
    var isActive: Bool = true
    var createdAt: Date = Date()

    init(title: String, rule: RecurrenceRule, start: CivilDate) {
        self.title = title
        self.ruleJSON = rule.encoded()
        self.startISO = start.iso
    }

    var rule: RecurrenceRule {
        get { RecurrenceRule.decode(ruleJSON) ?? .everyDay }
        set { ruleJSON = newValue.encoded() }
    }

    var start: CivilDate { CivilDate(iso: startISO) ?? .today() }

    func isSkipped(_ day: CivilDate) -> Bool { skippedISOs.contains("," + day.iso + ",") }

    func skip(_ day: CivilDate) {
        if !isSkipped(day) { skippedISOs = (skippedISOs.isEmpty ? "," : skippedISOs) + day.iso + "," }
    }
}

enum AjanSchema {
    static let models: [any PersistentModel.Type] = [
        AgendaItem.self, DayNote.self, LeaveEntry.self, OrgEntry.self, WorkedWeekend.self,
        PageScan.self, Habit.self, HabitCheck.self,
        TagEntry.self, SubTask.self, RecurringSeries.self
    ]

    static let seedTags: [(String, String, String)] = [
        ("İş", "#1E5AFF", "briefcase"),
        ("Kişisel", "#2DA44E", "person"),
        ("Ev", "#E08A00", "house"),
        ("Sağlık", "#D1335B", "heart"),
    ]

    /// Ajandadan çıkan ilk kurum önerileri; ilk açılışta bir kez eklenir.
    static let seedOrganizations: [(String, String, String)] = [
        ("Emniyet Genel Müdürlüğü", "EGM", "#1E5AFF"),
        ("BOTAŞ", "BOTAŞ", "#E08A00"),
        ("Milli Eğitim Bakanlığı", "MEB", "#D1335B"),
        ("Hava Kuvvetleri", "HVKK", "#2A9D8F"),
        ("Genelkurmay", "Genelkurmay", "#5C6B7A"),
        ("Ziraat Bankası", "Ziraat", "#2DA44E"),
        ("Jandarma", "Jandarma", "#7A5AF8"),
    ]
}
