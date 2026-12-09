import Foundation

// MARK: - Para (kuruş olarak tam sayı)

public enum Money {
    /// 124050 → "1.240,50 TL"
    public static func format(_ kurus: Int, currency: String = "TL") -> String {
        let negative = kurus < 0
        let v = abs(kurus)
        let lira = v / 100, k = v % 100
        var digits = String(lira)
        var grouped = ""
        while digits.count > 3 {
            grouped = "." + digits.suffix(3) + grouped
            digits = String(digits.dropLast(3))
        }
        grouped = digits + grouped
        let text = k == 0 ? grouped : grouped + "," + String(format: "%02d", k)
        return (negative ? "-" : "") + text + (currency.isEmpty ? "" : " " + currency)
    }

    /// "1.240,50" / "1240.5" / "1240,5 TL" / "45" → kuruş. Anlaşılmazsa nil.
    public static func parse(_ text: String) -> Int? {
        var s = text.uppercased()
            .replacingOccurrences(of: "TL", with: "")
            .replacingOccurrences(of: "₺", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "*", with: "")
        guard !s.isEmpty else { return nil }
        let lastComma = s.lastIndex(of: ","), lastDot = s.lastIndex(of: ".")
        // Son ayraç ondalık, diğerleri binlik
        var decimalSep: Character?
        switch (lastComma, lastDot) {
        case let (c?, d?): decimalSep = c > d ? "," : "."
        case (_?, nil): decimalSep = ","
        case (nil, let d?):
            // "1.240" binlik mi ondalık mı? Noktadan sonra 3 hane varsa binlik say.
            let after = s.distance(from: d, to: s.endIndex) - 1
            decimalSep = after == 3 ? nil : "."
        default: decimalSep = nil
        }
        var intPart = s, fracPart = ""
        if let sep = decimalSep, let idx = s.lastIndex(of: sep) {
            intPart = String(s[..<idx])
            fracPart = String(s[s.index(after: idx)...])
        }
        intPart.removeAll { $0 == "." || $0 == "," }
        guard !intPart.isEmpty || !fracPart.isEmpty,
              intPart.allSatisfy(\.isNumber), fracPart.allSatisfy(\.isNumber), fracPart.count <= 2 else { return nil }
        s = fracPart.padding(toLength: 2, withPad: "0", startingAt: 0)
        guard let lira = Int(intPart.isEmpty ? "0" : intPart), let k = Int(s) else { return nil }
        return lira * 100 + k
    }
}

// MARK: - Fiş okuma (metin tanıma çıktısından öneri)

public enum ReceiptParser {
    /// Tutar biçimleri: 1.240,50  1240,50  1240.50  *45,00
    static let amountPattern = try! NSRegularExpression(pattern: #"\*?\d{1,3}(?:[.\s]\d{3})*[.,]\d{2}(?!\d)|\*?\d+[.,]\d{2}(?!\d)"#)
    static let datePattern = try! NSRegularExpression(pattern: #"(\d{1,2})[./-](\d{1,2})[./-](\d{2,4})"#)

    static func amounts(in line: String) -> [Int] {
        let ns = line as NSString
        return amountPattern.matches(in: line, range: NSRange(location: 0, length: ns.length)).compactMap {
            Money.parse(ns.substring(with: $0.range).replacingOccurrences(of: " ", with: "."))
        }
    }

    /// "GENEL TOPLAM" > "TOPLAM" > "TUTAR" satırındaki tutar; yoksa en büyük tutar.
    public static func total(from text: String) -> Int? {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        let keys = ["GENEL TOPLAM", "TOPLAM", "TOP", "TUTAR", "ÖDENECEK", "ODENECEK"]
        for key in keys {
            for (i, line) in lines.enumerated() {
                let upper = line.uppercased(with: Locale(identifier: "tr_TR"))
                guard upper.contains(key), !upper.contains("KDV") || key == "GENEL TOPLAM" else { continue }
                if let v = amounts(in: line).last { return v }
                // Tutar bir alt satırda olabilir
                if i + 1 < lines.count, let v = amounts(in: lines[i + 1]).last { return v }
            }
        }
        return lines.flatMap { amounts(in: $0) }.max()
    }

    /// Fişteki ilk geçerli tarih.
    public static func date(from text: String) -> CivilDate? {
        let ns = text as NSString
        for m in datePattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let d = Int(ns.substring(with: m.range(at: 1))), let mo = Int(ns.substring(with: m.range(at: 2))),
                  var y = Int(ns.substring(with: m.range(at: 3))) else { continue }
            if y < 100 { y += 2000 }
            guard (1...31).contains(d), (1...12).contains(mo), (2000...2100).contains(y) else { continue }
            if let date = CivilDate(iso: String(format: "%04d-%02d-%02d", y, mo, d)) { return date }
        }
        return nil
    }
}

// MARK: - Masraf

public enum ExpenseCategory: String, Codable, Sendable, CaseIterable {
    case fuel, transit, taxi, food, lodging, toll, material, vehicle, other

    public var title: String {
        switch self {
        case .fuel: "Yol / yakıt"
        case .transit: "Toplu taşıma"
        case .taxi: "Taksi"
        case .food: "Yemek"
        case .lodging: "Konaklama"
        case .toll: "Otopark / köprü-otoyol"
        case .material: "Malzeme"
        case .vehicle: "Araç"
        case .other: "Diğer"
        }
    }

    public var symbol: String {
        switch self {
        case .fuel: "fuelpump"
        case .transit: "bus"
        case .taxi: "car"
        case .food: "fork.knife"
        case .lodging: "bed.double"
        case .toll: "road.lanes"
        case .material: "shippingbox"
        case .vehicle: "car.side"
        case .other: "ellipsis.circle"
        }
    }
}

public struct ExpenseRecord: Hashable, Sendable {
    public var day: CivilDate
    public var amount: Int
    public var category: ExpenseCategory
    public var org: String?
    public var reimbursable: Bool
    public var reimbursed: Bool
    public init(day: CivilDate, amount: Int, category: ExpenseCategory, org: String? = nil,
                reimbursable: Bool = false, reimbursed: Bool = false) {
        self.day = day
        self.amount = amount
        self.category = category
        self.org = org
        self.reimbursable = reimbursable
        self.reimbursed = reimbursed
    }
}

public struct ExpenseSummary: Equatable, Sendable {
    public var total: Int
    public var byCategory: [ExpenseCategory: Int]
    public var byOrg: [String: Int]
    /// Geri ödenecek ve henüz ödenmemiş
    public var pendingReimbursement: Int
}

public enum ExpenseLedger {
    public static func summary(_ list: [ExpenseRecord], from: CivilDate? = nil, through: CivilDate? = nil) -> ExpenseSummary {
        let l = list.filter { r in (from.map { r.day >= $0 } ?? true) && (through.map { r.day <= $0 } ?? true) }
        var cat: [ExpenseCategory: Int] = [:]
        var org: [String: Int] = [:]
        for r in l {
            cat[r.category, default: 0] += r.amount
            if let o = r.org { org[o, default: 0] += r.amount }
        }
        return ExpenseSummary(total: l.reduce(0) { $0 + $1.amount }, byCategory: cat, byOrg: org,
                              pendingReimbursement: l.filter { $0.reimbursable && !$0.reimbursed }.reduce(0) { $0 + $1.amount })
    }

    /// Harcırah: görevli gün sayısı × günlük tutar. Aralıklar çakışırsa gün bir kez sayılır.
    public static func perDiemDays(_ trips: [(start: CivilDate, end: CivilDate)], from: CivilDate? = nil,
                                   through: CivilDate? = nil) -> Int {
        var days = Set<CivilDate>()
        for t in trips where t.start <= t.end {
            for d in t.start.through(t.end) where (from.map { d >= $0 } ?? true) && (through.map { d <= $0 } ?? true) {
                days.insert(d)
            }
        }
        return days.count
    }
}

// MARK: - Özel günler (doğum günü, yıldönümü)

public struct AnnualDate: Hashable, Sendable {
    public var month: Int
    public var day: Int
    /// Biliniyorsa doğum/evlilik yılı
    public var year: Int?

    public init(month: Int, day: Int, year: Int? = nil) {
        self.month = month
        self.day = day
        self.year = year
    }

    /// O yıldaki günü. 29 Şubat, artık olmayan yılda 28 Şubat'a düşer.
    public func occurrence(in y: Int) -> CivilDate {
        let last = CivilDate(y, month, 1).lastDayOfMonth.day
        return CivilDate(y, month, min(day, last))
    }

    /// Verilen günden sonraki (o gün dahil) ilk denk geliş.
    public func next(onOrAfter d: CivilDate) -> CivilDate {
        let this = occurrence(in: d.year)
        return this >= d ? this : occurrence(in: d.year + 1)
    }

    /// O yıl kaçıncı yıl (yaş / evlilik yılı).
    public func years(in y: Int) -> Int? {
        guard let year, y >= year else { return nil }
        return y - year
    }
}

public enum PersonalCalendar {
    /// `from` dahil `days` gün içinde denk gelen özel günler (sıralı).
    public static func upcoming(_ list: [AnnualDate], from: CivilDate, days: Int) -> [(index: Int, date: CivilDate, years: Int?)] {
        let end = from.adding(days: days)
        var out: [(index: Int, date: CivilDate, years: Int?)] = []
        for (i, a) in list.enumerated() {
            let n = a.next(onOrAfter: from)
            if n <= end { out.append((index: i, date: n, years: a.years(in: n.year))) }
        }
        return out.sorted { $0.date == $1.date ? $0.index < $1.index : $0.date < $1.date }
    }

    /// Belirli bir güne denk gelenler.
    public static func on(_ day: CivilDate, _ list: [AnnualDate]) -> [Int] {
        list.indices.filter { list[$0].occurrence(in: day.year) == day }
    }
}

// MARK: - Araç tarihleri

public enum VehicleDateKind: String, Codable, Sendable, CaseIterable {
    case inspection, trafficInsurance, kasko, mtv, maintenance, emission, other

    public var title: String {
        switch self {
        case .inspection: "Muayene"
        case .trafficInsurance: "Trafik sigortası"
        case .kasko: "Kasko"
        case .mtv: "MTV"
        case .maintenance: "Bakım"
        case .emission: "Egzoz emisyon"
        case .other: "Diğer"
        }
    }

    public var symbol: String {
        switch self {
        case .inspection: "checkmark.shield"
        case .trafficInsurance: "doc.text"
        case .kasko: "shield.lefthalf.filled"
        case .mtv: "building.columns"
        case .maintenance: "wrench.and.screwdriver"
        case .emission: "aqi.medium"
        case .other: "car"
        }
    }

    /// Varsayılan tekrar (ay). MTV özel: Ocak ve Temmuz.
    public var intervalMonths: Int? {
        switch self {
        case .inspection, .emission: 24
        case .trafficInsurance, .kasko, .maintenance: 12
        case .mtv: 6
        case .other: nil
        }
    }

    /// Varsayılan hatırlatma (gün önce).
    public var defaultReminders: [Int] {
        switch self {
        case .inspection, .trafficInsurance, .kasko: [30, 7]
        case .mtv, .emission, .maintenance: [7]
        case .other: [7]
        }
    }
}

public enum VehicleSchedule {
    /// MTV taksitleri: Ocak ve Temmuz'un son iş günü.
    public static func mtvDue(after d: CivilDate, calendar: WorkCalendar) -> CivilDate {
        var candidates: [CivilDate] = []
        for y in [d.year, d.year + 1] {
            for m in [1, 7] {
                candidates.append(calendar.workdayOnOrBefore(CivilDate(y, m, 1).lastDayOfMonth))
            }
        }
        return candidates.sorted().first { $0 > d } ?? candidates.last!
    }

    /// "Yapıldı" denince sıradaki tarih: ay aralığı eklenir (ayın son günü kıstırılır).
    public static func next(kind: VehicleDateKind, done: CivilDate, previousDue: CivilDate, calendar: WorkCalendar) -> CivilDate? {
        if kind == .mtv { return mtvDue(after: max(done, previousDue), calendar: calendar) }
        guard let months = kind.intervalMonths else { return nil }
        // Muayene/sigorta bitiş tarihine göre yenilenir; erken yapıldıysa eski vadeden sayılır
        let base = kind == .maintenance ? done : max(previousDue, done)
        return base.addingMonthsClamped(months)
    }
}

public extension CivilDate {
    /// Ay ekler, gün ayın sonunu aşarsa ayın son gününe kıstırır (31 Ocak + 1 ay = 28/29 Şubat).
    func addingMonthsClamped(_ n: Int) -> CivilDate {
        let first = addingMonths(n)
        return CivilDate(first.year, first.month, min(day, first.lastDayOfMonth.day))
    }
}

// MARK: - İş kaydı ve faaliyet raporu

public struct WorkLogRecord: Hashable, Sendable {
    public var day: CivilDate
    public var org: String?
    public var minutes: Int
    public init(day: CivilDate, org: String?, minutes: Int) {
        self.day = day
        self.org = org
        self.minutes = minutes
    }
}

public struct WorkLogTotals: Equatable, Sendable {
    public var count: Int
    public var minutes: Int
    /// Kurum → (iş sayısı, dakika)
    public var byOrg: [String: (count: Int, minutes: Int)]

    public static func == (a: WorkLogTotals, b: WorkLogTotals) -> Bool {
        a.count == b.count && a.minutes == b.minutes && a.byOrg.keys == b.byOrg.keys
            && a.byOrg.allSatisfy { k, v in b.byOrg[k].map { $0.count == v.count && $0.minutes == v.minutes } ?? false }
    }
}

public enum WorkLogSummary {
    public static let noOrg = "Kurumsuz"

    public static func totals(_ list: [WorkLogRecord], from: CivilDate? = nil, through: CivilDate? = nil) -> WorkLogTotals {
        let l = list.filter { r in (from.map { r.day >= $0 } ?? true) && (through.map { r.day <= $0 } ?? true) }
        var by: [String: (count: Int, minutes: Int)] = [:]
        for r in l {
            let k = r.org ?? noOrg
            let v = by[k] ?? (0, 0)
            by[k] = (v.count + 1, v.minutes + r.minutes)
        }
        return WorkLogTotals(count: l.count, minutes: l.reduce(0) { $0 + $1.minutes }, byOrg: by)
    }

    /// Mesai saatleri dışında mı (hafta içi 08:00-17:30 dışı ya da iş günü değil)?
    public static func isOutsideHours(day: CivilDate, endMinute: Int, calendar: WorkCalendar,
                                      workStart: Int = 8 * 60, workEnd: Int = 17 * 60 + 30) -> Bool {
        !calendar.isWorkday(day) || endMinute > workEnd || endMinute < workStart
    }
}

// MARK: - CSV (Excel Türkçe: ";" ayraç, UTF-8 BOM)

public enum CSV {
    public static func make(header: [String], rows: [[String]]) -> String {
        func esc(_ s: String) -> String {
            if s.contains(";") || s.contains("\"") || s.contains("\n") || s.contains("\r") {
                return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }
            return s
        }
        let lines = ([header] + rows).map { $0.map(esc).joined(separator: ";") }
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }
}
