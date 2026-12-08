import Testing
@testable import AjandaCore

private let cal = WorkCalendar()
private func d(_ y: Int, _ m: Int, _ day: Int) -> CivilDate { CivilDate(y, m, day) }

@Suite("Tekrarlayan görevler")
struct RecurrenceTests {
    @Test func weeklyMondayThursday() {
        let r = RecurrenceRule.weekly([.monday, .thursday])
        #expect(r.occurrences(start: d(2026, 12, 7), from: d(2026, 12, 7), through: d(2026, 12, 20), calendar: cal)
                == [d(2026, 12, 7), d(2026, 12, 10), d(2026, 12, 14), d(2026, 12, 17)])
    }

    @Test func everyOtherWeek() {
        let r = RecurrenceRule.weekly([.friday], every: 2)
        #expect(r.occurrences(start: d(2026, 12, 7), from: d(2026, 12, 7), through: d(2027, 1, 3), calendar: cal)
                == [d(2026, 12, 11), d(2026, 12, 25)])
    }

    @Test func monthEndClamps() {
        let r = RecurrenceRule.monthly(day: 31)
        let list = r.occurrences(start: d(2027, 1, 1), from: d(2027, 1, 1), through: d(2027, 4, 30), calendar: cal)
        #expect(list == [d(2027, 1, 31), d(2027, 2, 28), d(2027, 3, 31), d(2027, 4, 30)])
    }

    @Test func lastDayOfMonth() {
        let r = RecurrenceRule.monthly(day: -1)
        #expect(r.occurrences(start: d(2028, 2, 1), from: d(2028, 2, 1), through: d(2028, 2, 29), calendar: cal)
                == [d(2028, 2, 29)])
    }

    @Test func lastWorkdayOfMonth() {
        // 31 Ocak 2027 Pazar → 29 Ocak Cuma
        let r = RecurrenceRule.lastWorkdayOfMonth
        #expect(r.occurrences(start: d(2027, 1, 1), from: d(2027, 1, 1), through: d(2027, 1, 31), calendar: cal)
                == [d(2027, 1, 29)])
    }

    @Test func firstMondayAndLastFriday() {
        #expect(RecurrenceRule.monthly(ordinal: 1, .monday)
                    .occurrences(start: d(2027, 3, 1), from: d(2027, 3, 1), through: d(2027, 3, 31), calendar: cal)
                == [d(2027, 3, 1)])
        #expect(RecurrenceRule.monthly(ordinal: -1, .friday)
                    .occurrences(start: d(2027, 3, 1), from: d(2027, 3, 1), through: d(2027, 3, 31), calendar: cal)
                == [d(2027, 3, 26)])
    }

    @Test func holidayShiftNext() {
        // 29 Ekim 2026 Perşembe resmi tatil → 30 Ekim Cuma
        var r = RecurrenceRule.monthly(day: 29)
        r.holidayShift = .nextWorkday
        #expect(r.occurrences(start: d(2026, 10, 1), from: d(2026, 10, 1), through: d(2026, 10, 31), calendar: cal)
                == [d(2026, 10, 30)])
        r.holidayShift = .previousWorkday
        // 28 Ekim yarım gün, iş günü sayılır
        #expect(r.occurrences(start: d(2026, 10, 1), from: d(2026, 10, 1), through: d(2026, 10, 31), calendar: cal)
                == [d(2026, 10, 28)])
    }

    @Test func workdaysSkipWeekend() {
        #expect(RecurrenceRule.everyWorkday
                    .occurrences(start: d(2026, 12, 7), from: d(2026, 12, 7), through: d(2026, 12, 13), calendar: cal).count == 5)
    }

    @Test func countAndEnd() {
        var r = RecurrenceRule.everyDay
        r.count = 3
        #expect(r.occurrences(start: d(2026, 12, 1), from: d(2026, 12, 2), through: d(2026, 12, 31), calendar: cal)
                == [d(2026, 12, 2), d(2026, 12, 3)])
        r.count = nil
        r.endDate = d(2026, 12, 4)
        #expect(r.occurrences(start: d(2026, 12, 1), from: d(2026, 12, 1), through: d(2026, 12, 31), calendar: cal).count == 4)
    }

    @Test func yearlyLeapDay() {
        let r = RecurrenceRule.yearly(month: 2, day: 29)
        #expect(r.occurrences(start: d(2027, 1, 1), from: d(2027, 1, 1), through: d(2028, 12, 31), calendar: cal)
                == [d(2027, 2, 28), d(2028, 2, 29)])
    }

    @Test func summaries() {
        #expect(RecurrenceRule.monthly(day: 1).summary == "Her ayın 1'i")
        #expect(RecurrenceRule.monthly(day: 15).summary == "Her ayın 15'i")
        #expect(RecurrenceRule.monthly(day: 6).summary == "Her ayın 6'sı")
        #expect(RecurrenceRule.monthly(day: 20).summary == "Her ayın 20'si")
        #expect(RecurrenceRule.weekly([.monday]).summary == "Her pazartesi")
        #expect(RecurrenceRule.everyWorkday.summary == "Her iş günü")
    }

    @Test func jsonRoundTrip() {
        var r = RecurrenceRule.weekly([.monday, .friday], every: 2)
        r.holidayShift = .nextWorkday
        r.endDate = d(2027, 6, 1)
        #expect(RecurrenceRule.decode(r.encoded()) == r)
    }
}

@Suite("Bildirim planı")
struct PlannerTests {
    let planner = NotificationPlanner()
    let day = d(2026, 12, 9)

    @Test func timedOffsets() {
        let t = PlannerTask(uid: "a", title: "Toplantı", day: day, minuteOfDay: 9 * 60, offsets: [0, 60], context: "EGM")
        let plan = planner.plan(tasks: [t], now: LocalMoment(day: d(2026, 12, 8), minute: 600))
        #expect(plan.map(\.id) == ["item-a-60", "item-a-0"])
        #expect(plan[0].at == LocalMoment(day: day, minute: 8 * 60))
        #expect(plan[0].body == "09:00 · EGM · 1 saat sonra")
    }

    @Test func untimedCollapsesAndDayBefore() {
        let t = PlannerTask(uid: "b", title: "Fatura", day: day, minuteOfDay: nil, offsets: [0, 15, 1440])
        let plan = planner.plan(tasks: [t], now: LocalMoment(day: d(2026, 12, 1), minute: 0))
        #expect(plan.count == 2)
        #expect(plan[0].at == LocalMoment(day: d(2026, 12, 8), minute: 20 * 60 + 30))
        #expect(plan[1].at == LocalMoment(day: day, minute: 9 * 60))
    }

    @Test func dropsPastAndCrossesMidnight() {
        let t = PlannerTask(uid: "c", title: "Erken", day: day, minuteOfDay: 30, offsets: [60, 0])
        let plan = planner.plan(tasks: [t], now: LocalMoment(day: d(2026, 12, 8), minute: 23 * 60 + 45))
        #expect(plan.map(\.id) == ["item-c-0"])
        #expect(LocalMoment(day: day, minute: -30) == LocalMoment(day: d(2026, 12, 8), minute: 23 * 60 + 30))
    }

    @Test func snoozeAndLimit() {
        var tasks = (0..<80).map { PlannerTask(uid: "t\($0)", title: "G", day: day, minuteOfDay: 600 + $0, offsets: [0]) }
        tasks[79].snoozedUntil = LocalMoment(day: d(2026, 12, 8), minute: 700)
        let plan = planner.plan(tasks: tasks, now: LocalMoment(day: d(2026, 12, 8), minute: 600))
        #expect(plan.count == 56)
        #expect(plan.first?.id == "snooze-t79")
    }

    @Test func digestTexts() {
        let m = DigestComposer.morning(open: [.init(title: "Rapor", priority: 3), .init(title: "EGM", minute: 570)],
                                       events: [.init(title: "Toplantı", minute: 600)], carried: 2, holidayName: nil)
        #expect(m?.body == "Bugün 2 iş, 1 etkinlik. İlk: 09:30 EGM. Önemli: Rapor. Dünden 2 iş kaldı.")
        #expect(DigestComposer.morning(open: [], events: [], carried: 0, holidayName: nil) == nil)
        let e = DigestComposer.evening(done: 4, open: [.init(title: "a"), .init(title: "b")],
                                       tomorrow: [.init(title: "BOTAŞ NTP", minute: 540)])
        #expect(e?.body == "Bugün 6 işten 4'ü bitti, 2 iş açık. Yarın 1 iş var, ilki 09:00 BOTAŞ NTP.")
    }

    @Test func carryOver() {
        let today = d(2026, 12, 8)
        let items: [CarryOverPlanner.Candidate] = [
            .init(uid: "1", day: d(2026, 12, 7), isOpen: true, isRecurring: false),
            .init(uid: "2", day: d(2026, 12, 7), isOpen: false, isRecurring: false),
            .init(uid: "3", day: d(2026, 12, 6), isOpen: true, isRecurring: true),
            .init(uid: "4", day: d(2026, 11, 1), isOpen: true, isRecurring: false),
            .init(uid: "5", day: today, isOpen: true, isRecurring: false),
        ]
        #expect(CarryOverPlanner.missed(items, today: today).map(\.uid) == ["1"])
        // 12 Aralık 2026 Cumartesi → 14 Aralık Pazartesi
        #expect(CarryOverPlanner.target(today: d(2026, 12, 12), calendar: cal, skipNonWorkdays: true) == d(2026, 12, 14))
    }

    @Test func offsetTexts() {
        #expect(ReminderOffsets.parse("60, 0,15,15,x") == [0, 15, 60])
        #expect(ReminderOffsets.format([60, 0]) == "0,60")
        #expect(ReminderOffsets.title(0) == "Zamanında")
        #expect(ReminderOffsets.title(1500) == "1 gün 1 saat önce")
    }
}

@Suite("Doğal dil hızlı ekleme")
struct NaturalEntryTests {
    let today = d(2026, 12, 8) // Salı

    @Test func tomorrowWithTime() {
        let t = NaturalEntry.parse("yarın 9:00 BOTAŞ toplantı", today: today)
        #expect(t.count == 1)
        #expect(t[0].day == d(2026, 12, 9))
        #expect(t[0].minuteOfDay == 540)
        #expect(t[0].title == "BOTAŞ toplantı")
    }

    @Test func weekdayAndPriority() {
        let t = NaturalEntry.parse("pazartesi Kars KOM !!", today: today)[0]
        #expect(t.day == d(2026, 12, 14))
        #expect(t.priority == 2)
        #expect(t.title == "Kars KOM")
    }

    @Test func dateAndTag() {
        let t = NaturalEntry.parse("15 aralık sigorta #Kişisel", today: today)[0]
        #expect(t.day == d(2026, 12, 15))
        #expect(t.tags == ["kişisel"])
        #expect(t.title == "sigorta")
        #expect(NaturalEntry.parse("sigorta 3.1", today: today)[0].day == d(2027, 1, 3))
    }

    @Test func reminderToken() {
        let t = NaturalEntry.parse("cuma 14:00 sunum @1s @15dk", today: today)[0]
        #expect(t.day == d(2026, 12, 11))
        #expect(t.minuteOfDay == 840)
        #expect(t.reminderOffsets == [60, 15])
        #expect(t.title == "sunum")
    }

    @Test func recurrence() {
        let t = NaturalEntry.parse("her pazartesi haftalık rapor", today: today)[0]
        #expect(t.recurrence == .weekly([.monday]))
        #expect(t.title == "haftalık rapor")
        #expect(NaturalEntry.parse("her ayın 15'i fatura", today: today)[0].recurrence == .monthly(day: 15))
        #expect(NaturalEntry.parse("her iş günü mail", today: today)[0].recurrence == .everyWorkday)
        #expect(NaturalEntry.parse("her ayın son iş günü rapor", today: today)[0].recurrence == .lastWorkdayOfMonth)
        let two = NaturalEntry.parse("her pazartesi ve perşembe spor", today: today)[0]
        #expect(two.recurrence == .weekly([.monday, .thursday]))
        #expect(two.title == "spor")
    }

    @Test func bulkEntryKept() {
        let t = NaturalEntry.parse("yarın KOM: Kars, Ardahan", today: today)
        #expect(t.map(\.title) == ["Kars KOM", "Ardahan KOM"])
        #expect(t.allSatisfy { $0.day == d(2026, 12, 9) })
    }

    @Test func plainTitleUnchanged() {
        let t = NaturalEntry.parse("EGM DWDM arıza", today: today)[0]
        #expect(t.title == "EGM DWDM arıza")
        #expect(t.day == nil && t.minuteOfDay == nil && t.priority == 0)
        let f = NaturalEntry.parse("Jandarma storage firmware: 19:00", today: today)[0]
        #expect(f.title == "Jandarma storage firmware")
        #expect(f.minuteOfDay == 1140)
    }

    @Test func subtasks() {
        let t = NaturalEntry.parse("Sunum hazırla\n- slaytlar\n- prova", today: today)
        #expect(t.count == 1)
        #expect(t[0].subtasks.count == 2)
    }
}

@Suite("Köprü önerileri ve arama")
struct BridgeSearchTests {
    @Test func mayNineteenBridge() {
        // 19 Mayıs 2026 Salı: Pazartesi 1 gün izinle 16-19 Mayıs, 4 gün
        let s = BridgeAdvisor(calendar: cal).suggestions(from: d(2026, 5, 1), days: 30)
        let b = s.first { $0.leaveStart == d(2026, 5, 18) }
        #expect(b != nil)
        #expect(b?.cost == 1)
        #expect(b?.totalDays == 4)
        #expect(b?.headline == "1 gün izinle 4 gün tatil")
    }

    @Test func republicDayBridge() {
        // 29 Ekim 2026 Perşembe → Cuma izinle 29 Ekim-1 Kasım
        let s = BridgeAdvisor(calendar: cal).suggestions(from: d(2026, 10, 1), days: 40)
        let b = s.first { $0.leaveStart == d(2026, 10, 30) }
        #expect(b?.totalDays == 4)
        #expect(b?.holidayName == "Cumhuriyet Bayramı")
    }

    @Test func searchFolding() {
        #expect(SearchText.matches("isik", in: "Işık bakımı"))
        #expect(SearchText.matches("botas ntp", in: "BOTAŞ NTP kurulumu"))
        #expect(!SearchText.matches("egm", in: "BOTAŞ NTP"))
        #expect(DayCount.text(1.5) == "1,5")
    }
}
