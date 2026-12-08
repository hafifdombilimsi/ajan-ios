import Testing
@testable import AjandaCore

@Suite("Hızlı giriş ve kurumlar")
struct EntryTests {
    @Test func bulkCityEntry() {
        #expect(QuickEntryParser.titles(from: "KOM: Kars, Ardahan, Iğdır")
                == ["Kars KOM", "Ardahan KOM", "Iğdır KOM"])
    }

    @Test func plainAndMultiline() {
        #expect(QuickEntryParser.titles(from: "EGM DWDM arıza") == ["EGM DWDM arıza"])
        #expect(QuickEntryParser.titles(from: "BOTAŞ NTP\nMEB Manisa müdahale").count == 2)
        #expect(QuickEntryParser.titles(from: "Jandarma storage firmware: 19:00") == ["Jandarma storage firmware: 19:00"])
    }

    @Test func organizationMatchIsTurkishAware() {
        let m = OrganizationMatcher(organizations: [
            Organization(name: "Emniyet Genel Müdürlüğü", shortName: "EGM", colorHex: "#1F6FEB"),
            Organization(name: "BOTAŞ", shortName: "BOTAŞ", colorHex: "#D29922"),
            Organization(name: "Ziraat Bankası", shortName: "Ziraat", colorHex: "#2DA44E"),
        ])
        #expect(m.match(title: "EGM DWDM arıza")?.shortName == "EGM")
        #expect(m.match(title: "botaş etiket")?.shortName == "BOTAŞ")
        #expect(m.match(title: "Kars KOM") == nil)
        #expect(m.suggestions(prefix: "zi").first?.shortName == "Ziraat")
    }
}

@Suite("Saat ve takvim ızgarası")
struct TimeAndGridTests {
    @Test func parsesTime() {
        #expect(QuickEntryParser.timeOfDay(in: "Jandarma storage firmware 19:00") == 1140)
        #expect(QuickEntryParser.timeOfDay(in: "9:30 toplantı") == 570)
        #expect(QuickEntryParser.timeOfDay(in: "EGM DWDM arıza") == nil)
        #expect(QuickEntryParser.timeOfDay(in: "oran 25:99") == nil)
    }

    @Test func monthGridStartsOnMonday() {
        let grid = CivilDate.monthGrid(year: 2026, month: 12)
        #expect(grid.count == 42)
        #expect(grid.first == CivilDate(2026, 11, 30))
        #expect(grid.first?.weekday == .monday)
    }

    @Test func monthArithmetic() {
        #expect(CivilDate(2026, 12, 8).addingMonths(1) == CivilDate(2027, 1, 1))
        #expect(CivilDate(2027, 1, 8).addingMonths(-1) == CivilDate(2026, 12, 1))
        #expect(CivilDate(2026, 12, 8).weekDays.count == 7)
    }
}

@Suite("Saatli satırlar bölünmez")
struct TimeLineTests {
    @Test func timeColonDoesNotSplit() {
        #expect(QuickEntryParser.titles(from: "Toplantı 10:30, oda 3") == ["Toplantı 10:30, oda 3"])
    }
}
