import Foundation

/// Bildirim planına giren görev (uygulama modelinden bağımsız).
public struct PlannerTask: Sendable, Hashable {
    public var uid: String
    public var title: String
    public var day: CivilDate
    public var minuteOfDay: Int?
    public var offsets: [Int]
    public var snoozedUntil: LocalMoment?
    /// Kurum kısaltması gibi ek bilgi
    public var context: String?
    /// Odak filtresi için ",etiket1,etiket2,"
    public var filterKey: String?
    public var priority: Int

    public init(uid: String, title: String, day: CivilDate, minuteOfDay: Int?, offsets: [Int],
                snoozedUntil: LocalMoment? = nil, context: String? = nil, filterKey: String? = nil, priority: Int = 0) {
        self.uid = uid
        self.title = title
        self.day = day
        self.minuteOfDay = minuteOfDay
        self.offsets = offsets
        self.snoozedUntil = snoozedUntil
        self.context = context
        self.filterKey = filterKey
        self.priority = priority
    }
}

public struct PlannedNotification: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case task, snooze, morning, evening, leave, weekly, personal, waiting }

    public var id: String
    public var kind: Kind
    public var at: LocalMoment
    public var title: String
    public var body: String
    public var itemUID: String?
    public var filterKey: String?

    public init(id: String, kind: Kind, at: LocalMoment, title: String, body: String,
                itemUID: String? = nil, filterKey: String? = nil) {
        self.id = id
        self.kind = kind
        self.at = at
        self.title = title
        self.body = body
        self.itemUID = itemUID
        self.filterKey = filterKey
    }
}

/// Görevlerden bildirim planı çıkarır. iOS en fazla 64 bekleyen bildirim tutar;
/// planlayıcı en yakın olanları seçer.
public struct NotificationPlanner: Sendable {
    /// Saatsiz görevler için hatırlatma saati (dakika)
    public var untimedMinute: Int
    /// "1 gün önce" gibi gün bazlı hatırlatmalarda saatsiz görev için akşam saati
    public var eveningMinute: Int
    public var limit: Int

    public init(untimedMinute: Int = 9 * 60, eveningMinute: Int = 20 * 60 + 30, limit: Int = 56) {
        self.untimedMinute = untimedMinute
        self.eveningMinute = eveningMinute
        self.limit = limit
    }

    /// Bir görevin hatırlatma anları (geçmiş dahil, sıralı, tekrarsız).
    public func moments(for task: PlannerTask) -> [(offset: Int, at: LocalMoment)] {
        var out: [Int: LocalMoment] = [:]
        for offset in task.offsets {
            let at: LocalMoment
            if let m = task.minuteOfDay {
                at = LocalMoment(day: task.day, minute: m - offset)
            } else if offset >= 1440 {
                at = LocalMoment(day: task.day.adding(days: -(offset / 1440)), minute: eveningMinute)
            } else {
                at = LocalMoment(day: task.day, minute: untimedMinute)
            }
            if !out.values.contains(at) { out[offset] = at }
        }
        return out.map { ($0.key, $0.value) }.sorted { $0.at < $1.at }
    }

    public func plan(tasks: [PlannerTask], now: LocalMoment) -> [PlannedNotification] {
        var all: [PlannedNotification] = []
        for t in tasks {
            let ctx = t.context.map { " · \($0)" } ?? ""
            if let s = t.snoozedUntil, s > now {
                all.append(PlannedNotification(id: "snooze-\(t.uid)", kind: .snooze, at: s, title: t.title,
                                               body: "Ertelenen görev\(ctx)", itemUID: t.uid, filterKey: t.filterKey))
            }
            for (offset, at) in moments(for: t) where at > now {
                all.append(PlannedNotification(id: "item-\(t.uid)-\(offset)", kind: .task, at: at, title: t.title,
                                               body: body(for: t, offset: offset), itemUID: t.uid, filterKey: t.filterKey))
            }
        }
        return Array(all.sorted { ($0.at, $0.id) < ($1.at, $1.id) }.prefix(limit))
    }

    func body(for t: PlannerTask, offset: Int) -> String {
        var parts: [String] = []
        if let m = t.minuteOfDay {
            parts.append(LocalMoment(day: t.day, minute: m).timeText)
        } else if offset >= 1440 {
            parts.append(t.day.shortTurkish)
        }
        if let c = t.context { parts.append(c) }
        if offset == 0 || t.minuteOfDay == nil && offset < 1440 {
            parts.append(t.minuteOfDay == nil ? "bugün" : "şimdi")
        } else {
            parts.append(ReminderOffsets.duration(offset) + " sonra")
        }
        if t.priority >= 3 { parts.insert("Önemli", at: 0) }
        return parts.joined(separator: " · ")
    }
}

/// Sabah özeti ve akşam kapanışı metinleri.
public enum DigestComposer {
    public struct Line: Sendable {
        public var title: String
        public var minute: Int?
        public var priority: Int
        public init(title: String, minute: Int? = nil, priority: Int = 0) {
            self.title = title
            self.minute = minute
            self.priority = priority
        }
    }

    static func ordered(_ lines: [Line]) -> [Line] {
        lines.sorted { a, b in
            switch (a.minute, b.minute) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.priority > b.priority
            }
        }
    }

    static func label(_ l: Line) -> String {
        if let m = l.minute { return LocalMoment(day: CivilDate(2000, 1, 1), minute: m).timeText + " " + l.title }
        return l.title
    }

    /// Sabah: nil dönerse bildirim gönderilmez.
    public static func morning(open: [Line], events: [Line], carried: Int, holidayName: String?) -> (title: String, body: String)? {
        if open.isEmpty && events.isEmpty && carried == 0 {
            guard let h = holidayName else { return nil }
            return ("Günaydın", "Bugün \(h). İyi tatiller.")
        }
        var title = "Günaydın"
        if let h = holidayName { title += " · \(h)" }
        var counts: [String] = []
        if !open.isEmpty { counts.append("\(open.count) iş") }
        if !events.isEmpty { counts.append("\(events.count) etkinlik") }
        var body = counts.isEmpty ? "Bugün planlı iş yok." : "Bugün " + counts.joined(separator: ", ") + "."
        let firstTask = ordered(open).first
        let firstEvent = ordered(events).first
        let first: Line? = {
            switch (firstTask?.minute, firstEvent?.minute) {
            case let (a?, b?): return a <= b ? firstTask : firstEvent
            case (nil, _?): return firstEvent
            default: return firstTask ?? firstEvent
            }
        }()
        if let first { body += " İlk: \(label(first))." }
        let important = open.filter { $0.priority >= 3 }
        if !important.isEmpty { body += " Önemli: \(important.prefix(2).map(\.title).joined(separator: ", "))." }
        if carried > 0 { body += " Dünden \(carried) iş kaldı." }
        return (title, body)
    }

    /// Akşam: bugün hiç görev yoksa ve yarın da boşsa nil.
    public static func evening(done: Int, open: [Line], tomorrow: [Line]) -> (title: String, body: String)? {
        let total = done + open.count
        if total == 0 && tomorrow.isEmpty { return nil }
        var body = ""
        if total > 0 {
            body = open.isEmpty ? "Bugün \(total) işin hepsi bitti." : "Bugün \(total) işten \(done)\(RecurrenceRule.suffix(done)) bitti, \(open.count) iş açık."
        }
        if tomorrow.isEmpty {
            body += (body.isEmpty ? "" : " ") + "Yarın planlı iş yok."
        } else {
            let first = ordered(tomorrow).first!
            body += (body.isEmpty ? "" : " ") + "Yarın \(tomorrow.count) iş var, ilki \(label(first))."
        }
        return ("Gün kapanışı", body)
    }
}

/// Kaçırılan (açık kalan) işler.
public enum CarryOverPlanner {
    public struct Candidate: Sendable, Hashable {
        public var uid: String
        public var day: CivilDate
        public var isOpen: Bool
        public var isRecurring: Bool
        public init(uid: String, day: CivilDate, isOpen: Bool, isRecurring: Bool) {
            self.uid = uid
            self.day = day
            self.isOpen = isOpen
            self.isRecurring = isRecurring
        }
    }

    /// Son `lookback` gün içinde açık kalanlar (bugün hariç).
    public static func missed(_ items: [Candidate], today: CivilDate, lookback: Int = 7,
                              includeRecurring: Bool = false) -> [Candidate] {
        let earliest = today.adding(days: -lookback)
        return items.filter {
            $0.isOpen && $0.day < today && $0.day >= earliest && (includeRecurring || !$0.isRecurring)
        }
        .sorted { ($0.day, $0.uid) < ($1.day, $1.uid) }
    }

    /// Taşınacak gün: bugün iş günüyse bugün, değilse (ayar açıksa) sonraki iş günü.
    public static func target(today: CivilDate, calendar: WorkCalendar, skipNonWorkdays: Bool) -> CivilDate {
        skipNonWorkdays ? calendar.workdayOnOrAfter(today) : today
    }
}
