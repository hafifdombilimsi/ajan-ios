import Testing
@testable import AjandaCore

@Suite("İzin hesabı")
struct LeaveTests {
    let policy = LeavePolicy(openingBalance: 10, openingDate: CivilDate(2026, 12, 8))

    @Test func weekendsAndHolidaysAreNotCharged() {
        let calc = LeaveCalculator(policy: policy)
        // 8–12 Mart 2027: Pzt arife (0,5) + Sal–Per bayram (0) + Cuma (1)
        let r = LeaveRecord(start: CivilDate(2027, 3, 8), end: CivilDate(2027, 3, 12))
        #expect(calc.chargeableDays(r) == 1.5)
        // Hafta sonlarıyla birlikte kesintisiz tatil: 6 Mart Cmt – 14 Mart Paz = 9 gün
        #expect(calc.totalDaysOff(r) == 9)
    }

    @Test func workedSaturdayCounts() {
        let sat = CivilDate(2027, 1, 9)
        let cal = WorkCalendar(workedWeekendDates: [sat])
        #expect(cal.dayType(of: sat) == .workedWeekend)
        #expect(cal.workdayFraction(of: CivilDate(2027, 1, 16)) == 0)
    }

    @Test func balanceRenewsOnMarch5AndCarriesOver() {
        let calc = LeaveCalculator(policy: policy)
        let leave = LeaveRecord(start: CivilDate(2027, 1, 4), end: CivilDate(2027, 1, 8)) // 5 iş günü
        let feb = calc.summary(on: CivilDate(2027, 2, 1), records: [leave])
        #expect(feb.balance == 5)
        #expect(feb.nextRenewal == CivilDate(2027, 3, 5))
        let march = calc.summary(on: CivilDate(2027, 3, 5), records: [leave])
        #expect(march.balance == 25) // 10 + 20 - 5, devreden 5 gün korunur
    }

    @Test func plannedLeaveIsSeparate() {
        let calc = LeaveCalculator(policy: policy)
        let future = LeaveRecord(start: CivilDate(2027, 4, 5), end: CivilDate(2027, 4, 9))
        let s = calc.summary(on: CivilDate(2027, 3, 10), records: [future])
        #expect(s.planned == 5)
        #expect(s.balanceAfterPlanned == s.balance - 5)
    }
}
