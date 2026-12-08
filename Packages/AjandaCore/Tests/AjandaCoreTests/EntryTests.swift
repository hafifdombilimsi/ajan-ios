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
