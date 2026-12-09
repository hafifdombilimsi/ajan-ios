import Foundation

// MARK: - Görev şablonları

/// Hızlı girişte "/arıza EGM yarın" sözdizimi.
public enum TemplateEntry {
    /// "/arıza EGM yarın" → ("arıza", "EGM yarın"). "/" ile başlamıyorsa nil.
    public static func split(_ input: String) -> (name: String, rest: String)? {
        let t = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("/"), t.count > 1 else { return nil }
        let body = t.dropFirst()
        guard let first = body.first, !first.isWhitespace else { return nil }
        let parts = body.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let name = parts.first else { return nil }
        let rest = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return (String(name), rest)
    }

    /// En iyi eşleşen şablonun sırası: tam ad, ad öneki, sonra herhangi bir kelimenin öneki.
    public static func match(_ query: String, names: [String]) -> Int? {
        let q = SearchText.fold(query)
        guard !q.isEmpty else { return nil }
        let folded = names.map { SearchText.fold($0) }
        if let i = folded.firstIndex(of: q) { return i }
        if let i = folded.firstIndex(where: { $0.hasPrefix(q) }) { return i }
        if let i = folded.firstIndex(where: { $0.split(separator: " ").contains { $0.hasPrefix(q) } }) { return i }
        return nil
    }

    /// Şablon adımları: satır satır, baştaki "-" ve "•" temizlenir.
    public static func steps(_ text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { line -> String in
                var s = line.trimmingCharacters(in: .whitespaces)
                while let f = s.first, f == "-" || f == "•" || f == "*" { s.removeFirst() }
                return s.trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
    }
}

// MARK: - Mesai ve telafi izni

/// Fazla çalışmanın yapıldığı gün tipi.
public enum OvertimeKind: String, Codable, Sendable, CaseIterable {
    case weekday, saturday, sunday, holiday

    public var title: String {
        switch self {
        case .weekday: "Hafta içi fazla mesai"
        case .saturday: "Cumartesi çalışması"
        case .sunday: "Pazar çalışması"
        case .holiday: "Resmi tatil çalışması"
        }
    }

    /// Günün tipine göre: tam gün resmi tatil > Cumartesi > Pazar > hafta içi.
    public static func of(_ day: CivilDate, calendar: WorkCalendar) -> OvertimeKind {
        if calendar.holidays.holidays(on: day).contains(where: { $0.kind == .fullDay }) { return .holiday }
        switch day.weekday {
        case .saturday: return .saturday
        case .sunday: return .sunday
        default: return .weekday
        }
    }
}

public struct OvertimeRecord: Hashable, Sendable {
    public var day: CivilDate
    public var minutes: Int
    public var kind: OvertimeKind
    public init(day: CivilDate, minutes: Int, kind: OvertimeKind) {
        self.day = day
        self.minutes = minutes
        self.kind = kind
    }
}

/// Selim'in kurumundaki kural: Pazar ve resmi tatilde çalışılan 1 gün = 1 gün telafi izni.
/// Cumartesi normalde mesai günü sayıldığı için izin kazandırmaz. Telafi izni süresiz birikir.
public struct OvertimeRules: Codable, Hashable, Sendable {
    /// Hafta içi saatlerin izne çevrilmesinde 1 günün saati
    public var hoursPerDay: Double
    /// Hafta içi fazla mesai saatleri izne çevrilsin mi?
    public var convertWeekdayHours: Bool
    /// Bu türlerde çalışılan her gün kaç gün izin kazandırır
    public var daysPerWorkedDay: [OvertimeKind: Double]

    public init(hoursPerDay: Double = 8, convertWeekdayHours: Bool = false,
                daysPerWorkedDay: [OvertimeKind: Double] = [.sunday: 1, .holiday: 1, .saturday: 0]) {
        self.hoursPerDay = hoursPerDay
        self.convertWeekdayHours = convertWeekdayHours
        self.daysPerWorkedDay = daysPerWorkedDay
    }

    public func earnedDays(_ r: OvertimeRecord) -> Double {
        switch r.kind {
        case .weekday:
            guard convertWeekdayHours, hoursPerDay > 0 else { return 0 }
            return Double(r.minutes) / 60 / hoursPerDay
        default:
            guard r.minutes > 0 else { return 0 }
            return daysPerWorkedDay[r.kind] ?? 0
        }
    }
}

public struct OvertimeSummary: Equatable, Sendable {
    public var totalMinutes: Int
    public var weekdayMinutes: Int
    /// Çalışılan hafta sonu ve tatil günleri
    public var offDaysWorked: Int
    public var earnedDays: Double
    public var usedDays: Double
    public var balance: Double { earnedDays - usedDays }
}

public enum OvertimeLedger {
    /// `from...through` aralığındaki kayıtların özeti. Kazanılan/kullanılan izin tüm zamanlar üzerinden de hesaplanabilir.
    public static func summary(_ records: [OvertimeRecord], rules: OvertimeRules, usedDays: Double,
                               from: CivilDate? = nil, through: CivilDate? = nil) -> OvertimeSummary {
        let list = records.filter { r in
            (from.map { r.day >= $0 } ?? true) && (through.map { r.day <= $0 } ?? true)
        }
        let total = list.reduce(0) { $0 + $1.minutes }
        let weekday = list.filter { $0.kind == .weekday }.reduce(0) { $0 + $1.minutes }
        let offDays = Set(list.filter { $0.kind != .weekday }.map(\.day)).count
        // Aynı gün iki kayıt varsa izin bir kez kazanılır
        var earned = 0.0
        var seenOffDays = Set<CivilDate>()
        for r in list {
            if r.kind == .weekday {
                earned += rules.earnedDays(r)
            } else if !seenOffDays.contains(r.day) {
                seenOffDays.insert(r.day)
                earned += rules.earnedDays(r)
            }
        }
        return OvertimeSummary(totalMinutes: total, weekdayMinutes: weekday, offDaysWorked: offDays,
                               earnedDays: (earned * 100).rounded() / 100, usedDays: usedDays)
    }
}

/// "1 sa 30 dk", "45 dk", "8 sa"
public enum DurationText {
    public static func text(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) dk" }
        return m == 0 ? "\(h) sa" : "\(h) sa \(m) dk"
    }
}

// MARK: - Kurum raporu

public struct OrgReportItem: Hashable, Sendable {
    public enum Status: String, Sendable { case open, done, moved, cancelled }
    public var org: String
    public var day: CivilDate
    public var status: Status
    public init(org: String, day: CivilDate, status: Status) {
        self.org = org
        self.day = day
        self.status = status
    }
}

public struct OrgReportRow: Hashable, Sendable, Identifiable {
    public var org: String
    public var total: Int
    public var done: Int
    public var open: Int
    public var moved: Int
    /// En çok işin olduğu ay ("2026-12")
    public var busiestMonth: String?
    public var id: String { org }
}

public enum OrgReport {
    /// Taşınan kayıtlar (ertelendi izi) toplamda sayılmaz, ayrıca "ertelenen" olarak gösterilir.
    public static func rows(_ items: [OrgReportItem]) -> [OrgReportRow] {
        Dictionary(grouping: items, by: \.org).map { org, list in
            let counted = list.filter { $0.status != .moved && $0.status != .cancelled }
            let months = Dictionary(grouping: counted, by: { String(format: "%04d-%02d", $0.day.year, $0.day.month) })
            let busiest = months.max { a, b in a.value.count == b.value.count ? a.key > b.key : a.value.count < b.value.count }?.key
            return OrgReportRow(org: org, total: counted.count,
                                done: list.filter { $0.status == .done }.count,
                                open: list.filter { $0.status == .open }.count,
                                moved: list.filter { $0.status == .moved }.count,
                                busiestMonth: busiest)
        }
        .sorted { $0.total == $1.total ? $0.org < $1.org : $0.total > $1.total }
    }

    /// "2026-12" → "Aralık 2026"
    public static func monthTitle(_ key: String) -> String {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[1]) else { return key }
        return "\(CivilDate.turkishMonths[parts[1] - 1]) \(parts[0])"
    }
}

// MARK: - Haftalık gözden geçirme

public enum WeeklyReviewComposer {
    /// Pazar akşamı bildirimi.
    public static func notification(done: Int, open: Int, nextWeek: Int, busiest: (day: CivilDate, count: Int)?) -> (title: String, body: String) {
        var parts: [String] = []
        if done + open > 0 {
            parts.append(open == 0 ? "Bu hafta \(done) iş bitti, açık iş yok." : "Bu hafta \(done) iş bitti, \(open) iş açık.")
        }
        parts.append(nextWeek == 0 ? "Gelecek hafta için plan yok." : "Gelecek hafta \(nextWeek) iş var.")
        if let b = busiest, b.count >= 5 { parts.append("En yoğun gün \(b.day.weekday.turkishName) (\(b.count) iş).") }
        return ("Haftayı gözden geçir", parts.joined(separator: " "))
    }

    /// Belirli bir eşiğin üstünde yoğun günler.
    public static func busyDays(_ counts: [CivilDate: Int], threshold: Int = 6) -> [(day: CivilDate, count: Int)] {
        counts.filter { $0.value >= threshold }.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }
}
