import Foundation

/// Bir günün ajandadaki tipi; rozetler, renkler ve izin hesabı buna göre.
public enum DayType: Equatable, Sendable {
    case workday
    case weekend
    /// Yoğun dönemde çalışılan hafta sonu günü
    case workedWeekend
    case holiday(Holiday)
    case halfDayHoliday(Holiday)
}

public struct WorkCalendar: Sendable {
    public var weekendDays: Set<Weekday>
    /// Kullanıcının "çalışılan Cumartesi" olarak işaretlediği günler.
    public var workedWeekendDates: Set<CivilDate>
    public var holidays: HolidayEngine

    public init(weekendDays: Set<Weekday> = [.saturday, .sunday],
                workedWeekendDates: Set<CivilDate> = [],
                holidays: HolidayEngine = HolidayEngine()) {
        self.weekendDays = weekendDays
        self.workedWeekendDates = workedWeekendDates
        self.holidays = holidays
    }

    public func dayType(of date: CivilDate) -> DayType {
        let todays = holidays.holidays(on: date)
        if let full = todays.first(where: { $0.kind == .fullDay }) { return .holiday(full) }
        if weekendDays.contains(date.weekday) {
            return workedWeekendDates.contains(date) ? .workedWeekend : .weekend
        }
        if let half = todays.first(where: { $0.kind == .halfDay }) { return .halfDayHoliday(half) }
        return .workday
    }

    /// İzin hesabında bu günün kaç iş günü saydığı (0, 0.5 veya 1).
    public func workdayFraction(of date: CivilDate) -> Double {
        switch dayType(of: date) {
        case .workday, .workedWeekend: 1
        case .halfDayHoliday: 0.5
        case .weekend, .holiday: 0
        }
    }

    public func isWeekend(_ date: CivilDate) -> Bool {
        weekendDays.contains(date.weekday)
    }
}
