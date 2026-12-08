import Testing
@testable import AjandaCore

@Suite("Takvim günü")
struct CivilDateTests {
    @Test func isoRoundTrip() {
        #expect(CivilDate(iso: "2027-03-09") == CivilDate(2027, 3, 9))
        #expect(CivilDate(2027, 3, 9).iso == "2027-03-09")
        #expect(CivilDate(iso: "2027-02-30") == nil)
    }

    @Test func weekdaysAndWeeks() {
        // Selim'in ajanda sayfası: 30 Kasım 2026 Pazartesi, Hafta 49
        let monday = CivilDate(2026, 11, 30)
        #expect(monday.weekday == .monday)
        #expect(monday.isoWeek == 49)
        #expect(CivilDate(2026, 12, 6).weekday == .sunday)
        #expect(CivilDate(2026, 12, 6).startOfWeek == monday)
    }

    @Test func arithmetic() {
        #expect(CivilDate(2026, 12, 31).adding(days: 1) == CivilDate(2027, 1, 1))
        #expect(CivilDate(2028, 2, 28).adding(days: 1) == CivilDate(2028, 2, 29))
        #expect(CivilDate(2027, 3, 1).days(to: CivilDate(2027, 3, 8)) == 7)
        #expect(CivilDate(2027, 3, 1).through(CivilDate(2027, 3, 3)).count == 3)
    }
}
