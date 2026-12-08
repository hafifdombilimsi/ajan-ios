import Foundation

/// Hızlı ekleme satırını görev başlıklarına çevirir.
///
/// - "KOM: Kars, Ardahan, Iğdır" → ["Kars KOM", "Ardahan KOM", "Iğdır KOM"]
/// - Birden çok satır → her satır ayrı görev
/// - Diğer her şey → tek görev
public enum QuickEntryParser {
    public static func titles(from input: String) -> [String] {
        input
            .split(whereSeparator: \.isNewline)
            .flatMap { parseLine(String($0)) }
    }

    static func parseLine(_ raw: String) -> [String] {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return [] }
        // Saat ifadelerindeki (19:00) iki noktayı atla
        guard let colon = line.indices.first(where: { i in
            line[i] == ":" && !(line.index(after: i) < line.endIndex && line[line.index(after: i)].isNumber)
        }) else { return [line] }
        let suffix = line[..<colon].trimmingCharacters(in: .whitespaces)
        let items = line[line.index(after: colon)...]
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        // "Toplantı: 19:00" gibi saat içeren ya da tek öğeli satırlar bölünmez.
        guard !suffix.isEmpty, items.count >= 2, !suffix.contains(" ") || suffix.count <= 12 else {
            return [line]
        }
        return items.map { "\($0) \(suffix)" }
    }
}

public extension QuickEntryParser {
    /// Başlıktaki ilk "SS:DD" saatini gece yarısından itibaren dakika olarak döndürür.
    /// "Jandarma storage 19:00" → 1140
    static func timeOfDay(in title: String) -> Int? {
        let c = Array(title)
        func digit(_ i: Int) -> Int? {
            guard i >= 0, i < c.count, let v = c[i].wholeNumberValue, c[i].isASCII else { return nil }
            return v
        }
        for i in c.indices where c[i] == ":" {
            guard let m1 = digit(i + 1), let m2 = digit(i + 2), digit(i + 3) == nil else { continue }
            guard let h2 = digit(i - 1) else { continue }
            let h1 = digit(i - 2)
            if h1 != nil, digit(i - 3) != nil { continue }
            let hh = (h1 ?? 0) * 10 + h2
            let mm = m1 * 10 + m2
            guard hh <= 23, mm <= 59 else { continue }
            return hh * 60 + mm
        }
        return nil
    }
}

public extension CivilDate {
    /// Ay görünümü ızgarası: ayın ilk gününü içeren haftanın Pazartesi'sinden başlayan 42 gün.
    static func monthGrid(year: Int, month: Int) -> [CivilDate] {
        let start = CivilDate(year, month, 1).startOfWeek
        return (0..<42).map { start.adding(days: $0) }
    }

    /// Haftanın 7 günü (Pazartesi–Pazar).
    var weekDays: [CivilDate] {
        let s = startOfWeek
        return (0..<7).map { s.adding(days: $0) }
    }

    func addingMonths(_ n: Int) -> CivilDate {
        let total = year * 12 + (month - 1) + n
        return CivilDate(total / 12, total % 12 + 1, 1)
    }

    static let turkishMonths = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran",
                                "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]

    var monthName: String { CivilDate.turkishMonths[month - 1] }
}
