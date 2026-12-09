import Testing
@testable import AjandaCore

private let cal = WorkCalendar()
private func d(_ y: Int, _ m: Int, _ day: Int) -> CivilDate { CivilDate(y, m, day) }

@Suite("Şablon girişi")
struct TemplateEntryTests {
    @Test func splitsNameAndRest() {
        let r = TemplateEntry.split("/arıza EGM yarın 9:00")
        #expect(r?.name == "arıza")
        #expect(r?.rest == "EGM yarın 9:00")
        #expect(TemplateEntry.split("/rapor")?.rest == "")
        #expect(TemplateEntry.split("arıza") == nil)
        #expect(TemplateEntry.split("/ boşluk") == nil)
        #expect(TemplateEntry.split("/") == nil)
    }

    @Test func matchesTurkishPrefix() {
        let names = ["Arıza ziyareti", "Toplantı hazırlığı", "Rapor teslimi"]
        #expect(TemplateEntry.match("ariza", names: names) == 0)
        #expect(TemplateEntry.match("Rapor teslimi", names: names) == 2)
        #expect(TemplateEntry.match("hazır", names: names) == 1)
        #expect(TemplateEntry.match("xyz", names: names) == nil)
    }

    @Test func stepsTrimBullets() {
        #expect(TemplateEntry.steps("- Cihazı kontrol et\n• Log al\n\n  Rapor yaz ") == ["Cihazı kontrol et", "Log al", "Rapor yaz"])
    }
}

@Suite("Mesai ve telafi izni")
struct OvertimeTests {
    @Test func kindOfDay() {
        #expect(OvertimeKind.of(d(2026, 12, 12), calendar: cal) == .saturday)
        #expect(OvertimeKind.of(d(2026, 12, 13), calendar: cal) == .sunday)
        #expect(OvertimeKind.of(d(2026, 12, 14), calendar: cal) == .weekday)
        // 1 Ocak resmi tatil
        #expect(OvertimeKind.of(d(2027, 1, 1), calendar: cal) == .holiday)
    }

    @Test func saturdayEarnsNothingSundayAndHolidayEarnOneDay() {
        let records = [
            OvertimeRecord(day: d(2026, 12, 12), minutes: 480, kind: .saturday),
            OvertimeRecord(day: d(2026, 12, 13), minutes: 480, kind: .sunday),
            OvertimeRecord(day: d(2027, 1, 1), minutes: 300, kind: .holiday),
            OvertimeRecord(day: d(2026, 12, 14), minutes: 120, kind: .weekday),
        ]
        let s = OvertimeLedger.summary(records, rules: OvertimeRules(), usedDays: 1)
        #expect(s.earnedDays == 2)
        #expect(s.balance == 1)
        #expect(s.offDaysWorked == 3)
        #expect(s.totalMinutes == 1380)
        #expect(s.weekdayMinutes == 120)
    }

    @Test func weekdayHoursConvertWhenEnabled() {
        let rules = OvertimeRules(hoursPerDay: 8, convertWeekdayHours: true)
        let records = [OvertimeRecord(day: d(2026, 12, 14), minutes: 240, kind: .weekday),
                       OvertimeRecord(day: d(2026, 12, 15), minutes: 240, kind: .weekday)]
        #expect(OvertimeLedger.summary(records, rules: rules, usedDays: 0).earnedDays == 1)
    }

    @Test func sameDayCountsOnce() {
        let records = [OvertimeRecord(day: d(2026, 12, 13), minutes: 240, kind: .sunday),
                       OvertimeRecord(day: d(2026, 12, 13), minutes: 120, kind: .sunday)]
        #expect(OvertimeLedger.summary(records, rules: OvertimeRules(), usedDays: 0).earnedDays == 1)
    }

    @Test func durationText() {
        #expect(DurationText.text(45) == "45 dk")
        #expect(DurationText.text(480) == "8 sa")
        #expect(DurationText.text(90) == "1 sa 30 dk")
    }

    @Test func compensatoryLeaveDoesNotTouchAnnualBalance() {
        #expect(!LeaveType.compensatory.consumesAnnualBalance)
        #expect(LeaveType.compensatory.title == "Telafi izni")
    }
}

@Suite("Kurum raporu")
struct OrgReportTests {
    @Test func rowsCountAndBusiestMonth() {
        let items = [
            OrgReportItem(org: "EGM", day: d(2026, 11, 3), status: .done),
            OrgReportItem(org: "EGM", day: d(2026, 12, 1), status: .done),
            OrgReportItem(org: "EGM", day: d(2026, 12, 2), status: .open),
            OrgReportItem(org: "EGM", day: d(2026, 12, 2), status: .moved),
            OrgReportItem(org: "BOTAŞ", day: d(2026, 12, 5), status: .done),
        ]
        let rows = OrgReport.rows(items)
        #expect(rows.map(\.org) == ["EGM", "BOTAŞ"])
        #expect(rows[0].total == 3)
        #expect(rows[0].done == 2)
        #expect(rows[0].open == 1)
        #expect(rows[0].moved == 1)
        #expect(rows[0].busiestMonth == "2026-12")
        #expect(OrgReport.monthTitle("2026-12") == "Aralık 2026")
    }
}

@Suite("Haftalık gözden geçirme")
struct WeeklyReviewTests {
    @Test func notificationText() {
        let t = WeeklyReviewComposer.notification(done: 12, open: 3, nextWeek: 9, busiest: (d(2026, 12, 16), 6))
        #expect(t.body == "Bu hafta 12 iş bitti, 3 iş açık. Gelecek hafta 9 iş var. En yoğun gün Çarşamba (6 iş).")
        let empty = WeeklyReviewComposer.notification(done: 0, open: 0, nextWeek: 0, busiest: nil)
        #expect(empty.body == "Gelecek hafta için plan yok.")
    }
}

@Suite("Para ve fiş")
struct MoneyTests {
    @Test func formats() {
        #expect(Money.format(124050) == "1.240,50 TL")
        #expect(Money.format(4500) == "45 TL")
        #expect(Money.format(123456789) == "1.234.567,89 TL")
        #expect(Money.format(5, currency: "") == "0,05")
    }

    @Test func parses() {
        #expect(Money.parse("1.240,50") == 124050)
        #expect(Money.parse("1240.5") == 124050)
        #expect(Money.parse("1240,5 TL") == 124050)
        #expect(Money.parse("45") == 4500)
        #expect(Money.parse("1.240") == 124000)
        #expect(Money.parse("*45,00") == 4500)
        #expect(Money.parse("abc") == nil)
        #expect(Money.parse("") == nil)
    }

    @Test func receiptTotal() {
        let text = """
        ÖRNEK PETROL A.Ş.
        TARİH: 08.12.2026 SAAT: 14:32
        BENZIN 95 OKTAN  1.150,00
        TOPKDV *191,67
        TOPLAM *1.150,00
        NAKİT 1.150,00
        """
        #expect(ReceiptParser.total(from: text) == 115000)
        #expect(ReceiptParser.date(from: text) == d(2026, 12, 8))
    }

    @Test func receiptFallsBackToLargest() {
        #expect(ReceiptParser.total(from: "Çay 15,00\nSimit 20,00") == 2000)
        #expect(ReceiptParser.total(from: "yazı yok") == nil)
    }

    @Test func expenseSummary() {
        let list = [
            ExpenseRecord(day: d(2026, 12, 1), amount: 10000, category: .food, org: "EGM", reimbursable: true),
            ExpenseRecord(day: d(2026, 12, 2), amount: 25050, category: .fuel, org: "EGM", reimbursable: true, reimbursed: true),
            ExpenseRecord(day: d(2026, 11, 30), amount: 999, category: .food),
        ]
        let s = ExpenseLedger.summary(list, from: d(2026, 12, 1), through: d(2026, 12, 31))
        #expect(s.total == 35050)
        #expect(s.byCategory[.food] == 10000)
        #expect(s.byOrg["EGM"] == 35050)
        #expect(s.pendingReimbursement == 10000)
    }

    @Test func perDiemCountsOverlapsOnce() {
        let trips = [(start: d(2026, 12, 1), end: d(2026, 12, 3)), (start: d(2026, 12, 3), end: d(2026, 12, 4))]
        #expect(ExpenseLedger.perDiemDays(trips) == 4)
        #expect(ExpenseLedger.perDiemDays(trips, from: d(2026, 12, 2), through: d(2026, 12, 3)) == 2)
    }

    @Test func csvEscapesAndBOM() {
        let csv = CSV.make(header: ["Tarih", "Açıklama"], rows: [["1.12.2026", "Yol; köprü"]])
        #expect(csv.hasPrefix("\u{FEFF}Tarih;Açıklama\r\n"))
        #expect(csv.contains("\"Yol; köprü\""))
    }
}

@Suite("Özel günler ve araç")
struct PersonalTests {
    @Test func ageAndLeapDay() {
        let a = AnnualDate(month: 2, day: 29, year: 2000)
        #expect(a.occurrence(in: 2027) == d(2027, 2, 28))
        #expect(a.occurrence(in: 2028) == d(2028, 2, 29))
        #expect(a.years(in: 2027) == 27)
        #expect(AnnualDate(month: 5, day: 1).years(in: 2027) == nil)
    }

    @Test func nextOccurrence() {
        let a = AnnualDate(month: 1, day: 15)
        #expect(a.next(onOrAfter: d(2026, 12, 9)) == d(2027, 1, 15))
        #expect(a.next(onOrAfter: d(2027, 1, 15)) == d(2027, 1, 15))
    }

    @Test func upcomingSorted() {
        let list = [AnnualDate(month: 3, day: 1), AnnualDate(month: 12, day: 20, year: 1990), AnnualDate(month: 12, day: 10)]
        let up = PersonalCalendar.upcoming(list, from: d(2026, 12, 9), days: 30)
        #expect(up.map(\.index) == [2, 1])
        #expect(up[1].years == 36)
        #expect(PersonalCalendar.on(d(2026, 12, 10), list) == [2])
    }

    @Test func mtvLastWorkdayOfJanuaryAndJuly() {
        // 31 Ocak 2027 Pazar → 29 Ocak Cuma
        #expect(VehicleSchedule.mtvDue(after: d(2026, 12, 9), calendar: cal) == d(2027, 1, 29))
        // 31 Temmuz 2027 Cumartesi → 30 Temmuz Cuma
        #expect(VehicleSchedule.mtvDue(after: d(2027, 1, 29), calendar: cal) == d(2027, 7, 30))
    }

    @Test func nextDueAfterDone() {
        // Muayene erken yapıldı: eski vadeden 2 yıl
        #expect(VehicleSchedule.next(kind: .inspection, done: d(2026, 12, 1), previousDue: d(2026, 12, 20), calendar: cal)
                == d(2028, 12, 20))
        // Bakım yapıldığı günden 1 yıl
        #expect(VehicleSchedule.next(kind: .maintenance, done: d(2026, 12, 1), previousDue: d(2026, 12, 20), calendar: cal)
                == d(2027, 12, 1))
        #expect(VehicleSchedule.next(kind: .other, done: d(2026, 12, 1), previousDue: d(2026, 12, 1), calendar: cal) == nil)
        #expect(d(2027, 1, 31).addingMonthsClamped(1) == d(2027, 2, 28))
    }

    @Test func workLogTotals() {
        let list = [WorkLogRecord(day: d(2026, 12, 1), org: "EGM", minutes: 90),
                    WorkLogRecord(day: d(2026, 12, 2), org: "EGM", minutes: 30),
                    WorkLogRecord(day: d(2026, 12, 2), org: nil, minutes: 60)]
        let t = WorkLogSummary.totals(list)
        #expect(t.count == 3)
        #expect(t.minutes == 180)
        #expect(t.byOrg["EGM"]?.minutes == 120)
        #expect(t.byOrg[WorkLogSummary.noOrg]?.count == 1)
        #expect(WorkLogSummary.isOutsideHours(day: d(2026, 12, 12), endMinute: 600, calendar: cal))
        #expect(WorkLogSummary.isOutsideHours(day: d(2026, 12, 14), endMinute: 19 * 60, calendar: cal))
        #expect(!WorkLogSummary.isOutsideHours(day: d(2026, 12, 14), endMinute: 15 * 60, calendar: cal))
    }
}
