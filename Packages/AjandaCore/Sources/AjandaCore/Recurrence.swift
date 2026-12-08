import Foundation

/// Tekrarlayan görev kuralı. JSON olarak `RecurringSeries.ruleJSON` alanında saklanır.
public struct RecurrenceRule: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        /// Her N günde bir
        case daily
        /// Her iş günü (hafta sonu ve resmi tatiller hariç, çalışılan cumartesiler dahil)
        case workdays
        /// Haftanın seçili günleri, her N haftada bir
        case weekly
        /// Ayın belirli günü (-1 = son gün), her N ayda bir
        case monthlyDay
        /// Ayın N. haftanın günü (ör. ilk pazartesi; -1 = son)
        case monthlyWeekday
        /// Ayın son iş günü
        case monthlyLastWorkday
        /// Her yıl aynı gün
        case yearly
    }

    /// Tatile / hafta sonuna denk gelirse
    public enum HolidayShift: String, Codable, Sendable, CaseIterable {
        case none, previousWorkday, nextWorkday

        public var title: String {
            switch self {
            case .none: "Olduğu gibi bırak"
            case .previousWorkday: "Önceki iş gününe al"
            case .nextWorkday: "Sonraki iş gününe al"
            }
        }
    }

    public var kind: Kind
    public var interval: Int
    public var weekdays: [Weekday]
    public var dayOfMonth: Int
    public var ordinal: Int
    public var weekday: Weekday
    public var month: Int
    public var holidayShift: HolidayShift
    public var endDate: CivilDate?
    public var count: Int?

    public init(kind: Kind, interval: Int = 1, weekdays: [Weekday] = [], dayOfMonth: Int = 1,
                ordinal: Int = 1, weekday: Weekday = .monday, month: Int = 1,
                holidayShift: HolidayShift = .none, endDate: CivilDate? = nil, count: Int? = nil) {
        self.kind = kind
        self.interval = max(1, interval)
        self.weekdays = weekdays
        self.dayOfMonth = dayOfMonth
        self.ordinal = ordinal
        self.weekday = weekday
        self.month = month
        self.holidayShift = holidayShift
        self.endDate = endDate
        self.count = count
    }

    // MARK: Hazır kurallar

    public static let everyDay = RecurrenceRule(kind: .daily)
    public static let everyWorkday = RecurrenceRule(kind: .workdays)
    public static func weekly(_ days: [Weekday], every n: Int = 1) -> RecurrenceRule {
        RecurrenceRule(kind: .weekly, interval: n, weekdays: days)
    }
    public static func monthly(day: Int) -> RecurrenceRule { RecurrenceRule(kind: .monthlyDay, dayOfMonth: day) }
    public static func monthly(ordinal: Int, _ wd: Weekday) -> RecurrenceRule {
        RecurrenceRule(kind: .monthlyWeekday, ordinal: ordinal, weekday: wd)
    }
    public static let lastWorkdayOfMonth = RecurrenceRule(kind: .monthlyLastWorkday)
    public static func yearly(month: Int, day: Int) -> RecurrenceRule {
        RecurrenceRule(kind: .yearly, dayOfMonth: day, month: month)
    }

    // MARK: Hesap

    /// `start` ile başlayan serinin `from...through` aralığına düşen günleri (kaydırma uygulanmış, sıralı).
    public func occurrences(start: CivilDate, from: CivilDate, through: CivilDate,
                            calendar: WorkCalendar) -> [CivilDate] {
        var last = through
        if let e = endDate, e < last { last = e }
        guard start <= last else { return [] }
        var result: [CivilDate] = []
        var seen = Set<CivilDate>()
        var produced = 0
        var d = start
        // Kaydırma aralık dışına taşırabilir; birkaç gün fazladan bak.
        let scanEnd = last
        while d <= scanEnd {
            if matches(d, start: start, calendar: calendar) {
                produced += 1
                if let c = count, produced > c { break }
                var target = d
                if kind != .workdays && kind != .monthlyLastWorkday && !calendar.isWorkday(d) {
                    switch holidayShift {
                    case .none: break
                    case .previousWorkday: target = calendar.workdayOnOrBefore(d)
                    case .nextWorkday: target = calendar.workdayOnOrAfter(d)
                    }
                }
                if target >= from, target <= through, !seen.contains(target) {
                    seen.insert(target)
                    result.append(target)
                }
            }
            d = d.adding(days: 1)
        }
        return result.sorted()
    }

    /// Kaydırma öncesi ham eşleşme.
    func matches(_ d: CivilDate, start: CivilDate, calendar: WorkCalendar) -> Bool {
        switch kind {
        case .daily:
            return start.days(to: d) % interval == 0
        case .workdays:
            return calendar.isWorkday(d)
        case .weekly:
            let days = weekdays.isEmpty ? [start.weekday] : weekdays
            guard days.contains(d.weekday) else { return false }
            let weeks = start.startOfWeek.days(to: d.startOfWeek) / 7
            return weeks % interval == 0
        case .monthlyDay:
            guard monthsBetween(start, d) % interval == 0 else { return false }
            let last = d.lastDayOfMonth.day
            let target = dayOfMonth <= 0 ? last : min(dayOfMonth, last)
            return d.day == target
        case .monthlyWeekday:
            guard monthsBetween(start, d) % interval == 0, d.weekday == weekday else { return false }
            if ordinal < 0 { return d.adding(days: 7).month != d.month }
            return (d.day - 1) / 7 + 1 == ordinal
        case .monthlyLastWorkday:
            guard monthsBetween(start, d) % interval == 0, calendar.isWorkday(d) else { return false }
            var n = d.adding(days: 1)
            while n.month == d.month {
                if calendar.isWorkday(n) { return false }
                n = n.adding(days: 1)
            }
            return true
        case .yearly:
            guard (d.year - start.year) % interval == 0, d.month == month else { return false }
            return d.day == min(dayOfMonth, d.lastDayOfMonth.day)
        }
    }

    private func monthsBetween(_ a: CivilDate, _ b: CivilDate) -> Int {
        (b.year - a.year) * 12 + (b.month - a.month)
    }

    // MARK: Metin

    static let ordinals = [1: "ilk", 2: "ikinci", 3: "üçüncü", 4: "dördüncü", -1: "son"]

    /// "Her pazartesi", "Her ayın 1'i", "Her iş günü"...
    public var summary: String {
        let every = interval > 1 ? "\(interval) " : ""
        switch kind {
        case .daily:
            return interval == 1 ? "Her gün" : "\(interval) günde bir"
        case .workdays:
            return "Her iş günü"
        case .weekly:
            let names = Weekday.mondayFirst.filter { weekdays.contains($0) }.map { $0.turkishName.lowercased() }
            let list = names.isEmpty ? "hafta" : names.joined(separator: ", ")
            return interval == 1 ? "Her \(list)" : "\(interval) haftada bir \(list)"
        case .monthlyDay:
            let day = dayOfMonth <= 0 ? "son günü" : "\(dayOfMonth)\(Self.suffix(dayOfMonth))"
            return interval == 1 ? "Her ayın \(day)" : "\(every)ayda bir, ayın \(day)"
        case .monthlyWeekday:
            let o = Self.ordinals[ordinal] ?? "\(ordinal)."
            return (interval == 1 ? "Her ayın " : "\(every)ayda bir, ayın ") + "\(o) \(weekday.turkishName.lowercased()) günü"
        case .monthlyLastWorkday:
            return interval == 1 ? "Her ayın son iş günü" : "\(every)ayda bir, son iş günü"
        case .yearly:
            let m = CivilDate.turkishMonths[max(0, min(11, month - 1))]
            return "Her yıl \(dayOfMonth) \(m)"
        }
    }

    /// Türkçe iyelik eki: 1'i, 2'si, 3'ü, 4'ü, 5'i, 6'sı, 9'u, 10'u, 20'si, 30'u
    static func suffix(_ n: Int) -> String {
        let last = n % 10
        let tens = (n / 10) % 10
        let key = last != 0 ? last : (tens != 0 ? tens * 10 : 0)
        switch key {
        case 1, 5, 8, 70, 80: return "'i"
        case 2, 7, 20, 50: return "'si"
        case 3, 4, 100: return "'ü"
        case 6, 40, 60: return "'sı"
        case 9, 10, 30, 90: return "'u"
        default: return "'i"
        }
    }

    public func encoded() -> String {
        (try? String(data: JSONEncoder().encode(self), encoding: .utf8)) ?? ""
    }

    public static func decode(_ json: String) -> RecurrenceRule? {
        try? JSONDecoder().decode(RecurrenceRule.self, from: Data(json.utf8))
    }
}

public extension Weekday {
    static let mondayFirst: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
}
