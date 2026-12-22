import Testing
@testable import AjandaCore

private let cal = WorkCalendar()
private func d(_ y: Int, _ m: Int, _ day: Int) -> CivilDate { CivilDate(y, m, day) }
/// Salı
private let today = d(2026, 12, 22)

@Suite("Paylaşılan metin")
struct SharedTextTests {
    @Test func singleLineBecomesTitle() {
        let t = SharedTextParser.parse("  EGM hattı yavaş  ", today: today)
        #expect(t == SharedTask(title: "EGM hattı yavaş"))
        #expect(SharedTextParser.parse(" \n ", today: today) == nil)
    }

    @Test func longTextKeepsFullDetail() {
        let text = "Merhaba Selim Bey\nBOTAŞ yedek cihazı geldi.\nBilginize"
        let t = SharedTextParser.parse(text, today: today)
        #expect(t?.title == "Merhaba Selim Bey")
        #expect(t?.detail == text)
        let long = Array(repeating: "kelime", count: 40).joined(separator: " ")
        let s = SharedTextParser.parse(long, today: today)
        #expect((s?.title.count ?? 999) <= SharedTextParser.maxTitle + 1)
        #expect(s?.title.hasSuffix("kelime…") == true)
        #expect(s?.detail == long)
    }

    @Test func stripsWhatsAppPrefix() {
        let t = SharedTextParser.parse("\u{200E}[12.12.2026 14:03:11] Ali Bey: Yarın saat 10:30'da gelin", today: today)
        #expect(t?.title == "Yarın saat 10:30'da gelin")
        #expect(t?.day == d(2026, 12, 23))
        #expect(t?.minuteOfDay == 630)
    }

    @Test func findsDayInsideSentence() {
        #expect(SharedTextParser.parse("Toplantı Cuma'ya kaldı", today: today)?.day == d(2026, 12, 25))
        #expect(SharedTextParser.parse("Teslim 15 Ocak, unutma", today: today)?.day == d(2027, 1, 15))
        #expect(SharedTextParser.parse("Son gün 28.12.2026.", today: today)?.day == d(2026, 12, 28))
    }

    @Test func ignoresAmbiguousNumbersAndPast() {
        let v = SharedTextParser.parse("Sürüm 1.2 yüklendi, 10.20.30.40 adresi", today: today)
        #expect(v?.day == nil)
        #expect(SharedTextParser.parse("01.12.2026 tarihli yazı", today: today)?.day == nil)
        #expect(SharedTextParser.parse("Log 14:03 kaydı", today: today)?.minuteOfDay == nil)
        #expect(SharedTextParser.parse("Bugün saat 14:00 uygun mu", today: today)?.minuteOfDay == 840)
    }
}

@Suite("Cevap bekleyenler")
struct WaitingTests {
    private func next(_ since: CivilDate, _ now: LocalMoment) -> LocalMoment {
        WaitingPlanner.nextReminder(since: since, every: 3, minute: 540, now: now, calendar: cal)
    }

    @Test func firstReminderAfterThreeDays() {
        #expect(next(today, LocalMoment(day: today, minute: 600)) == LocalMoment(day: d(2026, 12, 25), minute: 540))
    }

    @Test func weekendShiftsToMonday() {
        // Çarşamba + 3 = Cumartesi → Pazartesi
        let wed = d(2026, 12, 23)
        #expect(next(wed, LocalMoment(day: wed, minute: 0)) == LocalMoment(day: d(2026, 12, 28), minute: 540))
    }

    @Test func repeatsWhileUnanswered() {
        // 22 Aralık + 6 = 28 Aralık Pazartesi
        let now = LocalMoment(day: d(2026, 12, 25), minute: 541)
        #expect(next(today, now) == LocalMoment(day: d(2026, 12, 28), minute: 540))
        let later = LocalMoment(day: d(2027, 6, 1), minute: 0)
        #expect(next(today, later) > later)
    }

    @Test func overdueAndText() {
        #expect(!WaitingPlanner.isOverdue(since: today, every: 3, today: d(2026, 12, 24)))
        #expect(WaitingPlanner.isOverdue(since: today, every: 3, today: d(2026, 12, 25)))
        #expect(WaitingPlanner.durationText(since: today, today: today) == "bugünden beri")
        #expect(WaitingPlanner.durationText(since: today, today: d(2026, 12, 26)) == "4 gündür")
    }
}

@Suite("Yıl özeti")
struct YearReportTests {
    @Test func orgRowsMergeSources() {
        let rows = YearReport.orgRows(
            done: ["EGM", "EGM", "BOTAŞ", nil],
            logs: [WorkLogRecord(day: today, org: "EGM", minutes: 90)],
            expenses: [ExpenseRecord(day: today, amount: 12_550, category: .taxi, org: "MEB")])
        #expect(rows.map(\.org) == ["EGM", "BOTAŞ", "MEB", WorkLogSummary.noOrg])
        #expect(rows[0] == YearOrgRow(org: "EGM", done: 2, minutes: 90, expense: 0))
        #expect(rows[2].expense == 12_550)
    }

    @Test func leaveIsClippedToYear() {
        // 30 Aralık 2026 Çarşamba - 5 Ocak 2027 Salı; 1 Ocak tatil
        let l = LeaveRecord(start: d(2026, 12, 30), end: d(2027, 1, 5))
        let y26 = YearReport.leaveDays([l], from: d(2026, 1, 1), through: d(2026, 12, 31), calendar: cal)
        #expect(y26[.annual] == cal.workdayFraction(of: d(2026, 12, 30)) + cal.workdayFraction(of: d(2026, 12, 31)))
        let y27 = YearReport.leaveDays([l], from: d(2027, 1, 1), through: d(2027, 12, 31), calendar: cal)
        #expect(y27[.annual] == 2)
        #expect(YearReport.leaveDays([l], from: d(2025, 1, 1), through: d(2025, 12, 31), calendar: cal).isEmpty)
    }

    @Test func monthRowsCoverYear() {
        let rows = YearReport.monthRows(
            done: [d(2026, 3, 2), d(2026, 3, 5)],
            overtime: [OvertimeRecord(day: d(2026, 5, 3), minutes: 120, kind: .sunday)],
            leaves: [LeaveRecord(start: d(2026, 6, 1), end: d(2026, 6, 2))],
            expenses: [ExpenseRecord(day: d(2026, 12, 1), amount: 500, category: .food)],
            from: d(2026, 1, 1), through: d(2026, 12, 31), calendar: cal)
        #expect(rows.count == 12)
        #expect(rows[2].done == 2)
        #expect(rows[4].overtimeMinutes == 120)
        #expect(rows[5].leaveDays == 2)
        #expect(rows[11].expense == 500)
    }
}
