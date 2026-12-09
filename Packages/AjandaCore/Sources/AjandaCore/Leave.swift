import Foundation

public enum LeaveType: String, Codable, Sendable, CaseIterable {
    case annual, excuse, sick, unpaid
    /// Pazar / resmi tatil çalışması karşılığı (Faz 6)
    case compensatory

    public var title: String {
        switch self {
        case .annual: "Yıllık izin"
        case .excuse: "Mazeret izni"
        case .sick: "Rapor"
        case .unpaid: "Ücretsiz izin"
        case .compensatory: "Telafi izni"
        }
    }

    /// Yıllık izin bakiyesinden düşer mi?
    public var consumesAnnualBalance: Bool { self == .annual }
}

public struct LeaveRecord: Hashable, Codable, Sendable {
    public var start: CivilDate
    public var end: CivilDate
    public var type: LeaveType
    public var note: String

    public init(start: CivilDate, end: CivilDate, type: LeaveType = .annual, note: String = "") {
        self.start = start
        self.end = end
        self.type = type
        self.note = note
    }
}

/// Selim'in kuralı: her yıl 5 Mart'ta 20 gün eklenir, kullanılmayan izin devreder.
public struct LeavePolicy: Codable, Sendable {
    public var annualDays: Double
    public var renewalMonth: Int
    public var renewalDay: Int
    /// Uygulamaya ilk girilen bakiye ve tarihi.
    public var openingBalance: Double
    public var openingDate: CivilDate

    public init(annualDays: Double = 20, renewalMonth: Int = 3, renewalDay: Int = 5,
                openingBalance: Double, openingDate: CivilDate) {
        self.annualDays = annualDays
        self.renewalMonth = renewalMonth
        self.renewalDay = renewalDay
        self.openingBalance = openingBalance
        self.openingDate = openingDate
    }

    /// openingDate'ten sonra, `date` dahil gerçekleşen yenilemeler.
    public func renewals(through date: CivilDate) -> [CivilDate] {
        guard date > openingDate else { return [] }
        return (openingDate.year...date.year)
            .map { CivilDate($0, renewalMonth, renewalDay) }
            .filter { $0 > openingDate && $0 <= date }
    }
}

public struct LeaveSummary: Equatable, Sendable {
    /// Bugüne kadar kazanılan toplam (açılış + yenilemeler)
    public var earned: Double
    /// Bugüne kadar kullanılan
    public var used: Double
    /// Gelecekte planlanmış
    public var planned: Double
    public var balance: Double { earned - used }
    /// Planlananlar da düşülünce kalan
    public var balanceAfterPlanned: Double { balance - planned }
    public var nextRenewal: CivilDate
}

public struct LeaveCalculator: Sendable {
    public var policy: LeavePolicy
    public var calendar: WorkCalendar

    public init(policy: LeavePolicy, calendar: WorkCalendar = WorkCalendar()) {
        self.policy = policy
        self.calendar = calendar
    }

    /// Bir iznin bakiyeden düşen gün sayısı: hafta sonu ve resmi tatiller sayılmaz,
    /// arife gibi yarım günler 0,5 sayılır.
    public func chargeableDays(_ record: LeaveRecord) -> Double {
        record.start.through(record.end).reduce(0) { $0 + calendar.workdayFraction(of: $1) }
    }

    /// İzin aralığının kapsadığı toplam takvim günü (hafta sonu ve tatillerle birlikte
    /// kesintisiz tatil). "5 gün izinle 9 gün tatil" mesajı için.
    public func totalDaysOff(_ record: LeaveRecord) -> Int {
        var start = record.start
        var end = record.end
        while calendar.workdayFraction(of: start.adding(days: -1)) == 0 { start = start.adding(days: -1) }
        while calendar.workdayFraction(of: end.adding(days: 1)) == 0 { end = end.adding(days: 1) }
        return start.days(to: end) + 1
    }

    public func summary(on today: CivilDate, records: [LeaveRecord]) -> LeaveSummary {
        let earned = policy.openingBalance + Double(policy.renewals(through: today).count) * policy.annualDays
        var used = 0.0
        var planned = 0.0
        for r in records where r.type.consumesAnnualBalance {
            for day in r.start.through(r.end) where day > policy.openingDate {
                let f = calendar.workdayFraction(of: day)
                if day <= today { used += f } else { planned += f }
            }
        }
        var next = CivilDate(today.year, policy.renewalMonth, policy.renewalDay)
        if next <= today { next = CivilDate(today.year + 1, policy.renewalMonth, policy.renewalDay) }
        return LeaveSummary(earned: earned, used: used, planned: planned, nextRenewal: next)
    }
}
