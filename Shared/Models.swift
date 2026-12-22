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

    // Faz 6: kişi ve adres
    var contactName: String = ""
    var contactPhone: String = ""
    var contactEmail: String = ""
    var address: String = ""
    var latitude: Double?
    var longitude: Double?

    // Faz 8
    /// "Cevap bekliyorum" durumundaysa beklemenin başladığı gün
    var waitingSinceISO: String?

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
            waitingSinceISO = newValue == .waiting ? (waitingSinceISO ?? CivilDate.today().iso) : nil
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

    var waitingSince: CivilDate { waitingSinceISO.flatMap { CivilDate(iso: $0) } ?? day }

    var timeText: String? {
        guard let m = minuteOfDay else { return nil }
        return String(format: "%02d:%02d", m / 60, m % 60)
    }
}

enum ItemStatus: String, Codable, CaseIterable {
    case open, done, moved, cancelled
    /// Karşı taraftan dönüş bekleniyor: açık listeye, taşımaya ve özetlere girmez, ayrı listede durur
    case waiting

    var title: String {
        switch self {
        case .open: "Açık"
        case .done: "Tamamlandı"
        case .moved: "Taşındı"
        case .cancelled: "İptal"
        case .waiting: "Cevap bekliyor"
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
    /// Faz 6: kesinleşmemiş, yıl planındaki taslak izin (bakiyeden düşmez, ayrı gösterilir)
    var isDraft: Bool = false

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
    /// Faz 6: kurumlu görevde adres boşsa önerilir
    var address: String = ""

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
        TagEntry.self, SubTask.self, RecurringSeries.self,
        // Faz 6
        TaskTemplate.self, OvertimeEntry.self, TaskAttachment.self,
        // Faz 7
        OrgContact.self, OrgSite.self, OrgAsset.self, OrgNote.self, WorkLog.self, Expense.self, DutyTrip.self,
        PersonalDate.self, Bill.self, BillPayment.self, Vehicle.self, VehicleDate.self,
    ]

    static let seedTemplates: [(name: String, title: String, steps: String)] = [
        ("Arıza ziyareti", "Arıza ziyareti", "Arıza kaydını al\nCihaz ve bağlantıları kontrol et\nLog ve ekran görüntüsü al\nMüdahale et\nMuhataba bilgi ver"),
        ("Toplantı hazırlığı", "Toplantı hazırlığı", "Gündemi netleştir\nSunum / dokümanları hazırla\nKatılımcılara davet gönder"),
        ("Rapor teslimi", "Rapor teslimi", "Verileri topla\nRaporu yaz\nKontrol ettir\nTeslim et"),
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

// MARK: - Faz 6

/// Görev şablonu: "Arıza ziyareti" gibi hazır görev + adım listesi.
@Model
final class TaskTemplate {
    var uid: String = UUID().uuidString
    var name: String = ""
    var title: String = ""
    var detail: String = ""
    /// Satır satır adımlar
    var stepsText: String = ""
    var tagUIDs: String = ""
    var orgShortName: String?
    var priority: Int = 0
    var minuteOfDay: Int?
    var reminderOffsets: String = ""
    var contactName: String = ""
    var contactPhone: String = ""
    var address: String = ""
    var order: Int = 0
    var useCount: Int = 0
    var createdAt: Date = Date()

    init(name: String, title: String, order: Int) {
        self.name = name
        self.title = title
        self.order = order
    }

    var steps: [String] { TemplateEntry.steps(stepsText) }
}

/// Fazla mesai / hafta sonu-tatil çalışması kaydı.
@Model
final class OvertimeEntry {
    var uid: String = UUID().uuidString
    var dayISO: String = ""
    var minutes: Int = 0
    var kindRaw: String = OvertimeKind.weekday.rawValue
    var note: String = ""
    var createdAt: Date = Date()

    init(day: CivilDate, minutes: Int, kind: OvertimeKind, note: String = "") {
        self.dayISO = day.iso
        self.minutes = minutes
        self.kindRaw = kind.rawValue
        self.note = note
    }

    var kind: OvertimeKind { OvertimeKind(rawValue: kindRaw) ?? .weekday }
    var day: CivilDate { CivilDate(iso: dayISO) ?? .today() }
    var record: OvertimeRecord { OvertimeRecord(day: day, minutes: minutes, kind: kind) }
}

/// Göreve, iş kaydına ya da masrafa eklenen dosya (fotoğraf, PDF, fiş).
@Model
final class TaskAttachment {
    var uid: String = UUID().uuidString
    var parentUID: String = ""
    /// "item" (görev), "worklog", "expense"
    var parentKindRaw: String = "item"
    var fileName: String = ""
    /// "image", "pdf", "other"
    var typeRaw: String = "image"
    @Attribute(.externalStorage) var data: Data?
    @Attribute(.externalStorage) var thumbnail: Data?
    var ocrText: String = ""
    var byteCount: Int = 0
    var createdAt: Date = Date()

    init(parentUID: String, parentKind: String = "item", fileName: String, type: String, data: Data?) {
        self.parentUID = parentUID
        self.parentKindRaw = parentKind
        self.fileName = fileName
        self.typeRaw = type
        self.data = data
        self.byteCount = data?.count ?? 0
    }
}

// MARK: - Faz 7: kurum dosyası

@Model
final class OrgContact {
    var uid: String = UUID().uuidString
    var orgShortName: String = ""
    var name: String = ""
    var role: String = ""
    var phone: String = ""
    var email: String = ""
    var note: String = ""
    var order: Int = 0
    var createdAt: Date = Date()

    init(org: String, name: String) {
        self.orgShortName = org
        self.name = name
    }
}

@Model
final class OrgSite {
    var uid: String = UUID().uuidString
    var orgShortName: String = ""
    var name: String = ""
    var address: String = ""
    var latitude: Double?
    var longitude: Double?
    var note: String = ""
    var createdAt: Date = Date()

    init(org: String, name: String) {
        self.orgShortName = org
        self.name = name
    }
}

@Model
final class OrgAsset {
    var uid: String = UUID().uuidString
    var orgShortName: String = ""
    var siteUID: String?
    /// "device", "circuit", "line", "other"
    var kindRaw: String = "device"
    var name: String = ""
    /// Seri no, devre no
    var identifier: String = ""
    var detail: String = ""
    var createdAt: Date = Date()

    // Faz 8
    var warrantyEndISO: String?
    /// Bakım anlaşmasının bitişi
    var maintenanceEndISO: String?
    /// "30,7" gün önce
    var expiryReminders: String = "30,7"

    init(org: String, name: String, kind: String) {
        self.orgShortName = org
        self.name = name
        self.kindRaw = kind
    }

    var expiryReminderDays: [Int] { expiryReminders.split(separator: ",").compactMap { Int($0) } }

    /// Girilmiş bitiş tarihleri, en yakın önce.
    var expiries: [(kind: AssetExpiryKind, day: CivilDate)] {
        AssetExpiryKind.allCases.compactMap { k in
            let iso = k == .warranty ? warrantyEndISO : maintenanceEndISO
            return iso.flatMap { CivilDate(iso: $0) }.map { (kind: k, day: $0) }
        }
        .sorted { $0.day < $1.day }
    }
}

enum AssetExpiryKind: String, CaseIterable {
    case warranty, maintenance
    var title: String { self == .warranty ? "Garanti" : "Bakım anlaşması" }
}

/// Kurum dosyasındaki kayıt türü (`OrgAsset.kindRaw`).
enum AssetKind: String, CaseIterable, Identifiable {
    case device, circuit, line, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .device: "Cihaz"
        case .circuit: "Devre"
        case .line: "Hat"
        case .other: "Diğer"
        }
    }
}

@Model
final class OrgNote {
    var uid: String = UUID().uuidString
    var orgShortName: String = ""
    var text: String = ""
    /// Gizli not: her açılışta Face ID ister, aramaya, widget'a ve PDF'e girmez
    var isSecret: Bool = false
    var updatedAt: Date = Date()

    init(org: String, text: String, isSecret: Bool) {
        self.orgShortName = org
        self.text = text
        self.isSecret = isSecret
    }
}

/// Görev tamamlanınca doldurulan iş kaydı.
@Model
final class WorkLog {
    var uid: String = UUID().uuidString
    var itemUID: String = ""
    var orgShortName: String?
    var dayISO: String = ""
    var summary: String = ""
    var minutes: Int = 0
    var materials: String = ""
    var siteUID: String?
    var assetUIDs: String = ""
    var createdAt: Date = Date()

    init(itemUID: String, day: CivilDate, org: String?) {
        self.itemUID = itemUID
        self.dayISO = day.iso
        self.orgShortName = org
    }

    var day: CivilDate { CivilDate(iso: dayISO) ?? .today() }
}

/// Masraf (tutar kuruş olarak).
@Model
final class Expense {
    var uid: String = UUID().uuidString
    var dayISO: String = ""
    var categoryRaw: String = ExpenseCategory.other.rawValue
    var amountKurus: Int = 0
    var currency: String = "TL"
    var note: String = ""
    var orgShortName: String?
    var itemUID: String?
    var isReimbursable: Bool = false
    var reimbursed: Bool = false
    var createdAt: Date = Date()

    init(day: CivilDate, amount: Int, category: ExpenseCategory) {
        self.dayISO = day.iso
        self.amountKurus = amount
        self.categoryRaw = category.rawValue
    }

    var category: ExpenseCategory { ExpenseCategory(rawValue: categoryRaw) ?? .other }
    var day: CivilDate { CivilDate(iso: dayISO) ?? .today() }
    var record: ExpenseRecord {
        ExpenseRecord(day: day, amount: amountKurus, category: category, org: orgShortName,
                      reimbursable: isReimbursable, reimbursed: reimbursed)
    }
}

/// Şehir dışı görev (harcırah için).
@Model
final class DutyTrip {
    var uid: String = UUID().uuidString
    var startISO: String = ""
    var endISO: String = ""
    var place: String = ""
    var orgShortName: String?
    var note: String = ""
    var createdAt: Date = Date()

    init(start: CivilDate, end: CivilDate, place: String) {
        self.startISO = start.iso
        self.endISO = end.iso
        self.place = place
    }

    var start: CivilDate { CivilDate(iso: startISO) ?? .today() }
    var end: CivilDate { CivilDate(iso: endISO) ?? .today() }
}

// MARK: - Faz 7: kişisel

/// Doğum günü, yıldönümü, anma...
@Model
final class PersonalDate {
    var uid: String = UUID().uuidString
    /// "birthday", "anniversary", "memorial", "other"
    var kindRaw: String = "birthday"
    var name: String = ""
    var month: Int = 1
    var day: Int = 1
    var year: Int?
    var contactPhone: String = ""
    /// 0 = yalnızca o gün; 3 = 3 gün önce de
    var remindDaysBefore: Int = 0
    var note: String = ""
    var createdAt: Date = Date()

    init(kind: String, name: String, month: Int, day: Int, year: Int?) {
        self.kindRaw = kind
        self.name = name
        self.month = month
        self.day = day
        self.year = year
    }

    var annual: AnnualDate { AnnualDate(month: month, day: day, year: year) }
}

/// Fatura / abonelik.
@Model
final class Bill {
    var uid: String = UUID().uuidString
    var name: String = ""
    /// "electric", "water", "gas", "internet", "phone", "rent", "dues", "subscription", "other"
    var categoryRaw: String = "other"
    var ruleJSON: String = ""
    var startISO: String = ""
    var amountKurus: Int?
    var isAutoPay: Bool = false
    var remindDaysBefore: Int = 0
    var isActive: Bool = true
    var createdAt: Date = Date()

    init(name: String, category: String, rule: RecurrenceRule, start: CivilDate) {
        self.name = name
        self.categoryRaw = category
        self.ruleJSON = rule.encoded()
        self.startISO = start.iso
    }

    var rule: RecurrenceRule {
        get { RecurrenceRule.decode(ruleJSON) ?? .monthly(day: 15) }
        set { ruleJSON = newValue.encoded() }
    }
    var start: CivilDate { CivilDate(iso: startISO) ?? .today() }
}

@Model
final class BillPayment {
    var uid: String = UUID().uuidString
    var billUID: String = ""
    var dueISO: String = ""
    var paidISO: String?
    var amountKurus: Int?
    var createdAt: Date = Date()

    init(billUID: String, due: CivilDate) {
        self.billUID = billUID
        self.dueISO = due.iso
    }
}

@Model
final class Vehicle {
    var uid: String = UUID().uuidString
    var name: String = ""
    var plate: String = ""
    var note: String = ""
    var createdAt: Date = Date()

    init(name: String, plate: String) {
        self.name = name
        self.plate = plate
    }
}

@Model
final class VehicleDate {
    var uid: String = UUID().uuidString
    var vehicleUID: String = ""
    var kindRaw: String = VehicleDateKind.inspection.rawValue
    var dueISO: String = ""
    /// "30,7" gün önce
    var reminders: String = ""
    var doneISO: String?
    var note: String = ""
    var createdAt: Date = Date()

    init(vehicleUID: String, kind: VehicleDateKind, due: CivilDate) {
        self.vehicleUID = vehicleUID
        self.kindRaw = kind.rawValue
        self.dueISO = due.iso
        self.reminders = kind.defaultReminders.map(String.init).joined(separator: ",")
    }

    var kind: VehicleDateKind { VehicleDateKind(rawValue: kindRaw) ?? .other }
    var due: CivilDate { CivilDate(iso: dueISO) ?? .today() }
    var reminderDays: [Int] { reminders.split(separator: ",").compactMap { Int($0) } }
}
