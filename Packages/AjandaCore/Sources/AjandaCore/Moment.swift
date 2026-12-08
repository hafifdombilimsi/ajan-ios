import Foundation

/// Yerel takvim günü + gece yarısından itibaren dakika. Bildirim zamanlarını
/// saat diliminden bağımsız hesaplamak için.
public struct LocalMoment: Hashable, Comparable, Sendable, CustomStringConvertible {
    public var day: CivilDate
    /// 0...1439
    public var minute: Int

    public init(day: CivilDate, minute: Int) {
        let d = minute >= 0 ? minute / 1440 : -((-minute + 1439) / 1440)
        self.day = day.adding(days: d)
        self.minute = minute - d * 1440
    }

    public init(date: Date, timeZone: TimeZone = .current) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.hour, .minute], from: date)
        self.init(day: CivilDate(date: date, timeZone: timeZone), minute: (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    public func adding(minutes: Int) -> LocalMoment {
        LocalMoment(day: day, minute: minute + minutes)
    }

    public var hour: Int { minute / 60 }
    public var minuteOfHour: Int { minute % 60 }

    public var timeText: String { String(format: "%02d:%02d", hour, minuteOfHour) }

    /// Verilen saat diliminde gerçek an.
    public func date(timeZone: TimeZone = .current) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal.date(from: DateComponents(year: day.year, month: day.month, day: day.day,
                                             hour: hour, minute: minuteOfHour)) ?? Date()
    }

    public var description: String { "\(day.iso) \(timeText)" }

    public static func < (a: LocalMoment, b: LocalMoment) -> Bool {
        (a.day, a.minute) < (b.day, b.minute)
    }
}

public extension CivilDate {
    /// Ayın son günü.
    var lastDayOfMonth: CivilDate { CivilDate(year, month, 1).addingMonths(1).adding(days: -1) }

    /// "8 Aralık"
    var shortTurkish: String { "\(day) \(monthName)" }
}

public extension WorkCalendar {
    /// Yarım gün dahil çalışılan gün mü?
    func isWorkday(_ date: CivilDate) -> Bool { workdayFraction(of: date) > 0 }

    /// Bu gün iş günüyse kendisi, değilse sonraki iş günü.
    func workdayOnOrAfter(_ date: CivilDate) -> CivilDate {
        var d = date
        for _ in 0..<30 where !isWorkday(d) { d = d.adding(days: 1) }
        return d
    }

    func workdayOnOrBefore(_ date: CivilDate) -> CivilDate {
        var d = date
        for _ in 0..<30 where !isWorkday(d) { d = d.adding(days: -1) }
        return d
    }
}
