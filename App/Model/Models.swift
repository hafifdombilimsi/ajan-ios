import Foundation
import SwiftData
import AjandaCore

/// Görev / plan / randevu. Tarih, sorgu kolaylığı için "YYYY-MM-DD" metni olarak saklanır.
@Model
final class AgendaItem {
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

    init(title: String, day: CivilDate, minuteOfDay: Int? = nil, orgShortName: String? = nil, order: Int = 0) {
        self.title = title
        self.dayISO = day.iso
        self.minuteOfDay = minuteOfDay
        self.orgShortName = orgShortName
        self.order = order
    }

    var status: ItemStatus {
        get { ItemStatus(rawValue: statusRaw) ?? .open }
        set { statusRaw = newValue.rawValue }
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

enum AjanSchema {
    static let models: [any PersistentModel.Type] = [
        AgendaItem.self, DayNote.self, LeaveEntry.self, OrgEntry.self, WorkedWeekend.self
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
