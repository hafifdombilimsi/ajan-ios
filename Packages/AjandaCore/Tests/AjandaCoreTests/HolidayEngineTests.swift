import Testing
@testable import AjandaCore

@Suite("Tatil motoru")
struct HolidayEngineTests {
    let engine = HolidayEngine()

    @Test func bundledDataLoads() {
        #expect(engine.dataset.coveredYears.contains(2027))
        #expect(!engine.dataset.holidays.isEmpty)
    }

    @Test func fixedNationalHolidays() {
        let names = engine.holidays(on: CivilDate(2027, 10, 29)).map(\.name)
        #expect(names.contains("Cumhuriyet Bayramı"))
        #expect(engine.holidays(on: CivilDate(2027, 10, 28)).first?.kind == .halfDay)
        #expect(engine.holidays(on: CivilDate(2027, 7, 15)).first?.kind == .fullDay)
    }

    @Test func religiousHolidays2027FromDiyanet() {
        #expect(engine.holidays(on: CivilDate(2027, 3, 8)).contains { $0.kind == .halfDay })
        #expect(engine.holidays(on: CivilDate(2027, 3, 9)).first?.name == "Ramazan Bayramı 1. Gün")
        // 19 Mayıs 2027: hem milli bayram hem Kurban Bayramı 4. gün
        #expect(engine.holidays(on: CivilDate(2027, 5, 19)).count == 2)
        #expect(engine.holidays(on: CivilDate(2027, 8, 13)).first?.name == "Mevlid Kandili")
    }

    @Test func mothersAndFathersDay() {
        #expect(engine.holidays(on: CivilDate(2027, 5, 9)).contains { $0.name == "Anneler Günü" })
        #expect(engine.holidays(on: CivilDate(2027, 6, 20)).contains { $0.name == "Babalar Günü" })
    }

    @Test func categoriesCanBeDisabled() {
        let noReligious = HolidayEngine(enabledCategories: [.national])
        #expect(noReligious.holidays(on: CivilDate(2027, 3, 9)).isEmpty)
        #expect(noReligious.holidays(on: CivilDate(2027, 8, 13)).isEmpty)
    }

    @Test func estimatesYearsWithoutData() {
        let list = engine.holidays(in: 2029).filter { $0.category == .religiousHoliday }
        #expect(list.count == 9) // 2 arife + 3 + 4 gün
        #expect(list.allSatisfy { $0.isEstimated })
    }
}
