import Foundation

/// Hızlı eklemede doğal dil: "yarın 9:00 BOTAŞ toplantı !! #iş @1s"
public struct ParsedTask: Hashable, Sendable {
    public var title: String
    public var day: CivilDate?
    public var minuteOfDay: Int?
    public var priority: Int
    /// Katlanmış etiket adları (# olmadan)
    public var tags: [String]
    public var reminderOffsets: [Int]
    public var recurrence: RecurrenceRule?
    public var subtasks: [String]

    public init(title: String, day: CivilDate? = nil, minuteOfDay: Int? = nil, priority: Int = 0, tags: [String] = [],
                reminderOffsets: [Int] = [], recurrence: RecurrenceRule? = nil, subtasks: [String] = []) {
        self.title = title
        self.day = day
        self.minuteOfDay = minuteOfDay
        self.priority = priority
        self.tags = tags
        self.reminderOffsets = reminderOffsets
        self.recurrence = recurrence
        self.subtasks = subtasks
    }
}

public enum NaturalEntry {
    /// Birden çok satır: her satır görev; "-" veya "•" ile başlayan satırlar bir önceki görevin alt görevi.
    /// "KOM: Kars, Ardahan" toplu girişi korunur, ortak bilgiler (gün, saat, etiket) her göreve uygulanır.
    public static func parse(_ input: String, today: CivilDate) -> [ParsedTask] {
        var out: [ParsedTask] = []
        for raw in input.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if let first = line.first, first == "-" || first == "•" || first == "*", !out.isEmpty {
                let sub = line.dropFirst().trimmingCharacters(in: .whitespaces)
                if !sub.isEmpty { out[out.count - 1].subtasks.append(sub) }
                continue
            }
            out += parseLine(line, today: today)
        }
        return out
    }

    static func parseLine(_ line: String, today: CivilDate) -> [ParsedTask] {
        var tokens = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var base = ParsedTask(title: "")

        // 1) İşaretler her yerde: !, #etiket, @süre, saat
        var kept: [String] = []
        for t in tokens {
            if t.allSatisfy({ $0 == "!" }) && t.count <= 3 {
                base.priority = t.count
            } else if t.hasPrefix("#"), t.count > 1 {
                base.tags.append(TurkishText.fold(String(t.dropFirst())))
            } else if t.hasPrefix("@"), let off = reminderOffset(String(t.dropFirst())) {
                base.reminderOffsets.append(off)
            } else if base.minuteOfDay == nil, let m = standaloneTime(t) {
                base.minuteOfDay = m
            } else {
                kept.append(t)
            }
        }
        tokens = kept

        // 2) Tekrar: "her ..." kalıbı baştan
        if let (rule, used) = recurrence(tokens, today: today) {
            base.recurrence = rule
            tokens.removeSubrange(used)
        }

        // 3) Tarih: yalnızca baştaki veya sondaki kelimeler (başlıktaki "pazar alışverişi" bozulmasın diye
        // baştaki gün adı yalnızca ardından başka kelime varsa alınır)
        if base.recurrence == nil {
            if let (d, n) = date(Array(tokens.prefix(3)), today: today), tokens.count > n {
                base.day = d
                tokens.removeFirst(n)
            } else {
                for n in stride(from: min(3, tokens.count - 1), through: 1, by: -1) where n > 0 {
                    if let (d, used) = date(Array(tokens.suffix(n)), today: today), used == n {
                        base.day = d
                        tokens.removeLast(n)
                        break
                    }
                }
            }
        }

        let rest = tokens.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        let titles = QuickEntryParser.parseLine(rest)
        if titles.isEmpty {
            return []
        }
        return titles.map { var t = base; t.title = $0; return t }
    }

    // MARK: Parçalar

    /// "9:00", "09:30", "14.30" değil (ondalık karışmasın). Yalnızca tek başına saat kelimesi.
    static func standaloneTime(_ t: String) -> Int? {
        let parts = t.split(separator: ":")
        guard parts.count == 2, parts[1].count == 2, (1...2).contains(parts[0].count),
              let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }

    /// "15dk", "15d", "1s", "1sa", "2saat", "1g", "1gün", "0"
    static func reminderOffset(_ s: String) -> Int? {
        let f = TurkishText.fold(s)
        let digits = f.prefix { $0.isNumber }
        guard let n = Int(digits) else { return nil }
        let unit = f.dropFirst(digits.count)
        switch unit {
        case "", "dk", "d", "dak", "dakika": return n
        case "s", "sa", "saat": return n * 60
        case "g", "gün", "gun": return n * 1440
        default: return nil
        }
    }

    static let weekdayNames: [String: Weekday] = [
        "pazartesi": .monday, "salı": .tuesday, "sali": .tuesday, "çarşamba": .wednesday, "carsamba": .wednesday,
        "perşembe": .thursday, "persembe": .thursday, "cuma": .friday, "cumartesi": .saturday, "pazar": .sunday,
    ]

    static let monthNames: [String: Int] = {
        var m: [String: Int] = [:]
        for (i, n) in CivilDate.turkishMonths.enumerated() { m[TurkishText.fold(n)] = i + 1 }
        m["subat"] = 2; m["agustos"] = 8; m["eylul"] = 9; m["mayis"] = 5; m["aralik"] = 12; m["kasim"] = 11
        return m
    }()

    /// Kelime dizisinin başından tarih okur; okunan kelime sayısını döndürür.
    static func date(_ words: [String], today: CivilDate) -> (CivilDate, Int)? {
        guard let w0 = words.first.map({ TurkishText.fold($0) }) else { return nil }
        let w1 = words.count > 1 ? TurkishText.fold(words[1]) : nil
        switch w0 {
        case "bugün", "bugun": return (today, 1)
        case "yarın", "yarin": return (today.adding(days: 1), 1)
        case "öbürgün", "obürgün", "oburgun": return (today.adding(days: 2), 1)
        case "öbür", "obur":
            if w1 == "gün" || w1 == "gun" { return (today.adding(days: 2), 2) }
        case "haftaya":
            if let w1, let wd = weekdayNames[w1] { return (next(wd, from: today).adding(days: 7), 2) }
            return (today.adding(days: 7), 1)
        default: break
        }
        if let wd = weekdayNames[w0] { return (next(wd, from: today), 1) }
        // "15 aralık" / "15 aralık 2027"
        if let d = Int(w0), let w1, let m = monthNames[w1], (1...31).contains(d) {
            if words.count > 2, let y = Int(words[2]), y > 2000, y < 2200 {
                return valid(y, m, d).map { ($0, 3) }
            }
            return upcoming(m, d, today: today).map { ($0, 2) }
        }
        // "15.12" / "15/12" / "15.12.2027"
        let parts = w0.split(whereSeparator: { $0 == "." || $0 == "/" }).compactMap { Int($0) }
        if (2...3).contains(parts.count), w0.contains(where: { $0 == "." || $0 == "/" }) {
            let (d, m) = (parts[0], parts[1])
            guard (1...31).contains(d), (1...12).contains(m) else { return nil }
            if parts.count == 3 {
                let y = parts[2] < 100 ? 2000 + parts[2] : parts[2]
                return valid(y, m, d).map { ($0, 1) }
            }
            return upcoming(m, d, today: today).map { ($0, 1) }
        }
        return nil
    }

    static func valid(_ y: Int, _ m: Int, _ d: Int) -> CivilDate? { CivilDate(iso: CivilDate(y, m, d).iso) }

    static func upcoming(_ m: Int, _ d: Int, today: CivilDate) -> CivilDate? {
        guard let this = valid(today.year, m, d) else { return valid(today.year + 1, m, d) }
        return this < today ? valid(today.year + 1, m, d) : this
    }

    /// Bugün dahil ilk o gün.
    static func next(_ wd: Weekday, from today: CivilDate) -> CivilDate {
        today.adding(days: (wd.rawValue - today.weekday.rawValue + 7) % 7)
    }

    /// "her gün", "her iş günü", "her pazartesi", "her pazartesi ve perşembe", "her hafta",
    /// "her ay", "her ayın 15'i", "her ayın son iş günü", "her yıl"
    static func recurrence(_ tokens: [String], today: CivilDate) -> (RecurrenceRule, Range<Int>)? {
        guard let i = tokens.firstIndex(where: { TurkishText.fold($0) == "her" }), i + 1 < tokens.count else { return nil }
        let w = tokens[(i + 1)...].map { TurkishText.fold($0).trimmingCharacters(in: CharacterSet(charactersIn: ",")) }
        func at(_ k: Int) -> String? { k < w.count ? w[k] : nil }
        switch w[0] {
        case "gün", "gun": return (.everyDay, i..<(i + 2))
        case "iş", "is":
            if at(1) == "günü" || at(1) == "gunu" { return (.everyWorkday, i..<(i + 3)) }
        case "hafta": return (.weekly([today.weekday]), i..<(i + 2))
        case "ay": return (.monthly(day: today.day), i..<(i + 2))
        case "yıl", "yil": return (.yearly(month: today.month, day: today.day), i..<(i + 2))
        case "ayın", "ayin":
            if at(1) == "son", at(2) == "iş" || at(2) == "is", at(3) == "günü" || at(3) == "gunu" {
                return (.lastWorkdayOfMonth, i..<(i + 5))
            }
            if at(1) == "son", at(2) == "günü" || at(2) == "gunu" { return (.monthly(day: -1), i..<(i + 4)) }
            if let s = at(1), let n = Int(s.prefix { $0.isNumber }), (1...31).contains(n) {
                return (.monthly(day: n), i..<(i + 3))
            }
        default:
            var days: [Weekday] = []
            var k = 0
            while let s = at(k) {
                if let wd = weekdayNames[s] { days.append(wd); k += 1 }
                else if s == "ve" || s == "," , !days.isEmpty, at(k + 1).flatMap({ weekdayNames[$0] }) != nil { k += 1 }
                else { break }
            }
            if !days.isEmpty { return (.weekly(days), i..<(i + 1 + k)) }
        }
        return nil
    }
}
