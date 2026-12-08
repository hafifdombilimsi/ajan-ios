import Foundation

/// Saat diliminden bağımsız takvim günü (yıl-ay-gün).
/// Notlar ve görevler bu tiple saklanır; böylece saat dilimi değişince
/// bir kayıt önceki/sonraki güne kaymaz.
public struct CivilDate: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(_ year: Int, _ month: Int, _ day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// "2027-03-09" biçiminden oluşturur.
    public init?(iso: String) {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(parts[0], parts[1], parts[2])
        guard CivilDate.gregorian.date(from: components) != nil,
              CivilDate(date: date) == self else { return nil }
    }

    /// Verilen anın, verilen saat dilimindeki takvim günü.
    public init(date: Date, timeZone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        self.init(c.year!, c.month!, c.day!)
    }

    public static func today(timeZone: TimeZone = .current) -> CivilDate {
        CivilDate(date: Date(), timeZone: timeZone)
    }

    // MARK: Hesap

    static let gregorian: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        cal.firstWeekday = 2 // Pazartesi
        cal.minimumDaysInFirstWeek = 4 // ISO 8601
        return cal
    }()

    var components: DateComponents {
        DateComponents(year: year, month: month, day: day)
    }

    /// Bu günün UTC gece yarısı (sadece iç hesaplar için).
    var date: Date { CivilDate.gregorian.date(from: components)! }

    public func adding(days: Int) -> CivilDate {
        CivilDate(date: CivilDate.gregorian.date(byAdding: .day, value: days, to: date)!,
                  timeZone: CivilDate.gregorian.timeZone)
    }

    public func days(to other: CivilDate) -> Int {
        CivilDate.gregorian.dateComponents([.day], from: date, to: other.date).day!
    }

    public var weekday: Weekday {
        Weekday(rawValue: CivilDate.gregorian.component(.weekday, from: date))!
    }

    /// ISO 8601 hafta numarası (ajandadaki "Hafta 49").
    public var isoWeek: Int {
        CivilDate.gregorian.component(.weekOfYear, from: date)
    }

    /// Haftanın Pazartesi günü.
    public var startOfWeek: CivilDate {
        let offset = (weekday.rawValue + 5) % 7 // Pzt=0 ... Paz=6
        return adding(days: -offset)
    }

    /// Bu tarihten başlayıp `through` dahil tüm günler.
    public func through(_ end: CivilDate) -> [CivilDate] {
        guard self <= end else { return [] }
        return (0...days(to: end)).map { adding(days: $0) }
    }

    public var iso: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var description: String { iso }

    public static func < (a: CivilDate, b: CivilDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    // Codable: "YYYY-MM-DD" metni olarak
    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let d = CivilDate(iso: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Geçersiz tarih: \(s)"))
        }
        self = d
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(iso)
    }
}

/// Calendar.weekday ile aynı numaralandırma (1 = Pazar).
public enum Weekday: Int, CaseIterable, Codable, Sendable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    public var turkishName: String {
        switch self {
        case .monday: "Pazartesi"
        case .tuesday: "Salı"
        case .wednesday: "Çarşamba"
        case .thursday: "Perşembe"
        case .friday: "Cuma"
        case .saturday: "Cumartesi"
        case .sunday: "Pazar"
        }
    }
}
