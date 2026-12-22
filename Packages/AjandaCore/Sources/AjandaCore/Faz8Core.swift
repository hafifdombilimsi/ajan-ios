import Foundation

// MARK: - Paylaşılan metinden görev

/// WhatsApp mesajı, e-posta parçası ya da bağlantıdan görev önerisi.
public struct SharedTask: Equatable, Sendable {
    public var title: String
    /// Metnin tamamı; başlık her şeyi anlatıyorsa boş
    public var detail: String
    public var day: CivilDate?
    public var minuteOfDay: Int?

    public init(title: String, detail: String = "", day: CivilDate? = nil, minuteOfDay: Int? = nil) {
        self.title = title
        self.detail = detail
        self.day = day
        self.minuteOfDay = minuteOfDay
    }
}

public enum SharedTextParser {
    /// WhatsApp'tan kopyalanan satır başı: "[12.12.2026 14:03:11] Ali Bey: "
    /// ("[.:]" sırası önemli: ICU "[:" ile başlayanı karakter sınıfı sanıp deseni reddeder.)
    static let chatPrefix = try! NSRegularExpression(
        pattern: #"^\[\d{1,2}[./]\d{1,2}[./]\d{2,4},? \d{1,2}[.:]\d{2}(?:[.:]\d{2})?\] [^:]{1,60}: "#)

    public static let maxTitle = 100

    /// Boş metinde nil. Gün ve saat yalnızca öneridir, kullanıcı kaydetmeden önce görür.
    public static func parse(_ text: String, today: CivilDate) -> SharedTask? {
        let full = String(String.UnicodeScalarView(text.unicodeScalars.filter { !isDirectionMark($0) }))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = full.split(whereSeparator: \.isNewline)
            .map { stripChatPrefix(String($0)).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = lines.first else { return nil }
        let title = shorten(first)
        let detail = lines.count == 1 && title == first ? "" : full
        let (day, minute) = when(lines.joined(separator: " "), today: today)
        return SharedTask(title: title, detail: detail, day: day, minuteOfDay: minute)
    }

    private static func isDirectionMark(_ s: Unicode.Scalar) -> Bool {
        s.value == 0x200E || s.value == 0x200F || (0x202A...0x202E).contains(s.value) || (0x2066...0x2069).contains(s.value)
    }

    static func stripChatPrefix(_ line: String) -> String {
        let ns = line as NSString
        guard let m = chatPrefix.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return line }
        return ns.substring(from: m.range.length)
    }

    /// Uzun satırı kelime sınırından keser.
    static func shorten(_ line: String) -> String {
        guard line.count > maxTitle else { return line }
        let head = line.prefix(maxTitle)
        let cut = head.lastIndex(of: " ").map { head[..<$0] } ?? head
        return cut.trimmingCharacters(in: .whitespaces) + "…"
    }

    /// Metindeki ilk açık gün ("yarın", "cuma", "15 Aralık", "15.12.2026") ve saat.
    /// Geçmiş tarihler ile "1.2" gibi belirsiz sayılar alınmaz.
    static func when(_ text: String, today: CivilDate) -> (CivilDate?, Int?) {
        let trim = CharacterSet.punctuationCharacters.union(.symbols)
        let words = text.split(whereSeparator: \.isWhitespace).map { raw -> String in
            // "15:30'da", "Cuma’ya" → ekten önceki kısım
            let stem = raw.split(whereSeparator: { $0 == "'" || $0 == "’" }).first.map(String.init) ?? ""
            return stem.trimmingCharacters(in: trim)
        }
        var day: CivilDate?
        for i in words.indices where !words[i].isEmpty {
            let w = words[i]
            let numeric = w.allSatisfy { $0.isNumber || $0 == "." || $0 == "/" }
            if numeric, w.contains(where: { $0 == "." || $0 == "/" }),
               w.split(whereSeparator: { $0 == "." || $0 == "/" }).count != 3 { continue }
            if let (d, _) = NaturalEntry.date(Array(words[i..<min(i + 3, words.count)]), today: today), d >= today {
                day = d
                break
            }
        }
        var minute: Int?
        for i in words.indices {
            guard let m = NaturalEntry.standaloneTime(words[i]) else { continue }
            // Saat, gün belliyse ya da "saat 14:00" diye yazıldıysa anlamlıdır
            if day != nil || (i > 0 && TurkishText.fold(words[i - 1]) == "saat") { minute = m; break }
        }
        return (day, minute)
    }
}

// MARK: - Cevap bekleyen işler

public enum WaitingPlanner {
    /// Sıradaki hatırlatma: bekleme başlangıcından itibaren her `every` günde bir, tatile denk gelirse sonraki iş günü.
    public static func nextReminder(since: CivilDate, every: Int, minute: Int, now: LocalMoment,
                                    calendar: WorkCalendar) -> LocalMoment {
        let step = max(1, every)
        var k = max(1, since.days(to: now.day) / step)
        while true {
            let at = LocalMoment(day: calendar.workdayOnOrAfter(since.adding(days: k * step)), minute: minute)
            if at > now { return at }
            k += 1
        }
    }

    /// Bekleme süresi doldu mu?
    public static func isOverdue(since: CivilDate, every: Int, today: CivilDate) -> Bool {
        since.days(to: today) >= max(1, every)
    }

    /// "bugünden beri", "4 gündür"
    public static func durationText(since: CivilDate, today: CivilDate) -> String {
        let n = since.days(to: today)
        return n <= 0 ? "bugünden beri" : "\(n) gündür"
    }
}

// MARK: - Yıl özeti

public struct YearOrgRow: Equatable, Sendable, Identifiable {
    public var org: String
    public var done: Int
    /// İş kayıtlarındaki süre (dakika)
    public var minutes: Int
    /// Masraf (kuruş)
    public var expense: Int
    public var id: String { org }
}

public struct YearMonthRow: Equatable, Sendable, Identifiable {
    public var month: Int
    public var done: Int
    public var overtimeMinutes: Int
    public var leaveDays: Double
    public var expense: Int
    public var id: Int { month }
}

public enum YearReport {
    /// Kurumlara göre biten iş, iş kaydı süresi ve masraf. Kurumsuzlar en sonda tek satır.
    public static func orgRows(done: [String?], logs: [WorkLogRecord], expenses: [ExpenseRecord]) -> [YearOrgRow] {
        var rows: [String: YearOrgRow] = [:]
        func update(_ org: String?, _ change: (inout YearOrgRow) -> Void) {
            let key = org.flatMap { $0.isEmpty ? nil : $0 } ?? WorkLogSummary.noOrg
            var row = rows[key] ?? YearOrgRow(org: key, done: 0, minutes: 0, expense: 0)
            change(&row)
            rows[key] = row
        }
        for o in done { update(o) { $0.done += 1 } }
        for l in logs { update(l.org) { $0.minutes += l.minutes } }
        for e in expenses { update(e.org) { $0.expense += e.amount } }
        return rows.values.sorted { a, b in
            if (a.org == WorkLogSummary.noOrg) != (b.org == WorkLogSummary.noOrg) { return b.org == WorkLogSummary.noOrg }
            return a.done == b.done ? a.org < b.org : a.done > b.done
        }
    }

    /// 12 ayın dökümü.
    public static func monthRows(done: [CivilDate], overtime: [OvertimeRecord], leaves: [LeaveRecord],
                                 expenses: [ExpenseRecord], from: CivilDate, through: CivilDate,
                                 calendar: WorkCalendar) -> [YearMonthRow] {
        var rows = (1...12).map { YearMonthRow(month: $0, done: 0, overtimeMinutes: 0, leaveDays: 0, expense: 0) }
        for d in done { rows[d.month - 1].done += 1 }
        for o in overtime { rows[o.day.month - 1].overtimeMinutes += o.minutes }
        for e in expenses { rows[e.day.month - 1].expense += e.amount }
        for l in leaves {
            for day in clipped(l, from, through) { rows[day.month - 1].leaveDays += calendar.workdayFraction(of: day) }
        }
        return rows
    }

    /// Türüne göre izin günleri (iş günü). Yıl dışına taşan günler sayılmaz.
    public static func leaveDays(_ leaves: [LeaveRecord], from: CivilDate, through: CivilDate,
                                 calendar: WorkCalendar) -> [LeaveType: Double] {
        var out: [LeaveType: Double] = [:]
        for l in leaves {
            let days = clipped(l, from, through).reduce(0.0) { $0 + calendar.workdayFraction(of: $1) }
            if days > 0 { out[l.type, default: 0] += days }
        }
        return out
    }

    private static func clipped(_ l: LeaveRecord, _ from: CivilDate, _ through: CivilDate) -> [CivilDate] {
        max(l.start, from).through(min(l.end, through))
    }
}
