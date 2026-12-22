import SwiftUI
import SwiftData
import UIKit
import UniformTypeIdentifiers
import AjandaCore

// MARK: - Haftalık PDF (yatay A4, iki A5 sayfa yan yana)

@MainActor
enum WeekPDF {
    static let pageSize = CGSize(width: 842, height: 595)

    static func make(weekStart: CivilDate, context: ModelContext, calendar: WorkCalendar) throws -> URL {
        let days = weekStart.weekDays
        let isos = days.map(\.iso)
        let items = try context.fetch(FetchDescriptor<AgendaItem>(predicate: #Predicate<AgendaItem> { isos.contains($0.dayISO) },
                                                                  sortBy: [SortDescriptor(\.order)]))
        let notes = try context.fetch(FetchDescriptor<DayNote>(predicate: #Predicate<DayNote> { isos.contains($0.dayISO) }))
        let orgs = try context.fetch(FetchDescriptor<OrgEntry>())

        let page = WeekPDFPage(
            days: days.map { d in
                WeekPDFPage.Day(
                    date: d,
                    badge: calendar.holidays.holidays(on: d).map(\.name).first,
                    isWeekend: calendar.isWeekend(d),
                    items: items.filter { $0.dayISO == d.iso }
                        .sorted { ($0.minuteOfDay ?? Int.max, $0.order) < ($1.minuteOfDay ?? Int.max, $1.order) }
                        .map { item in
                            WeekPDFPage.Line(text: [item.timeText, item.title].compactMap { $0 }.joined(separator: " "),
                                             status: item.status,
                                             color: orgs.first { $0.shortName == item.orgShortName }.map { Color(hex: $0.colorHex) })
                        },
                    note: notes.first { $0.dayISO == d.iso }?.text ?? ""
                )
            },
            weekNumber: weekStart.isoWeek
        )

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ajan-\(weekStart.year)-Hafta-\(weekStart.isoWeek).pdf")
        let renderer = ImageRenderer(content: page.frame(width: pageSize.width, height: pageSize.height))
        renderer.proposedSize = ProposedViewSize(pageSize)
        var box = CGRect(origin: .zero, size: pageSize)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        renderer.render { _, draw in
            ctx.beginPDFPage(nil)
            draw(ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

}

/// Fiziksel ajandanın açık hali: sol sayfa Pzt–Per, sağ sayfa Cum–Paz + notlar.
struct WeekPDFPage: View {
    struct Line: Hashable {
        let text: String
        let status: ItemStatus
        let color: Color?
    }

    struct Day: Hashable {
        let date: CivilDate
        let badge: String?
        let isWeekend: Bool
        let items: [Line]
        let note: String
    }

    let days: [Day]
    let weekNumber: Int

    var body: some View {
        HStack(spacing: 0) {
            half(Array(days.prefix(4)), header: "\(days[0].date.monthName) \(days[0].date.year)", extra: false)
            Rectangle().fill(Color.black.opacity(0.25)).frame(width: 0.5)
            half(Array(days.suffix(3)), header: "Hafta \(weekNumber)", extra: true)
        }
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private func half(_ list: [Day], header: String, extra: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(header).font(.system(size: 11, weight: .bold))
                Spacer()
                Text("AJAN").font(.system(size: 8, weight: .heavy)).kerning(2).foregroundStyle(.secondary)
            }
            .padding(.bottom, 6)
            ForEach(list, id: \.self) { day in
                dayBox(day)
            }
            if extra {
                VStack(alignment: .leading, spacing: 2) {
                    Text("NOTLAR").font(.system(size: 7, weight: .bold)).foregroundStyle(.secondary)
                    ForEach(0..<6, id: \.self) { _ in
                        Rectangle().fill(Color.black.opacity(0.12)).frame(height: 0.5).padding(.top, 15)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 4)
            }
        }
        .padding(18)
        .frame(width: 421, height: 595, alignment: .top)
    }

    private func dayBox(_ day: Day) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(day.date.day)").font(.system(size: 14, weight: .bold))
                Text(day.date.weekday.turkishName.uppercased()).font(.system(size: 7, weight: .semibold))
                if let b = day.badge {
                    Text(b).font(.system(size: 7)).foregroundStyle(.red)
                }
                Spacer()
            }
            ForEach(day.items.prefix(9), id: \.self) { line in
                HStack(spacing: 4) {
                    Image(systemName: line.status == .done ? "checkmark.square" : "square")
                        .font(.system(size: 7))
                    if let c = line.color { Circle().fill(c).frame(width: 4, height: 4) }
                    Text(line.text).font(.system(size: 8))
                        .strikethrough(line.status == .moved || line.status == .cancelled)
                        .lineLimit(1)
                }
            }
            if day.items.count > 9 {
                Text("+\(day.items.count - 9) iş").font(.system(size: 7)).foregroundStyle(.secondary)
            }
            if !day.note.isEmpty {
                Text(day.note).font(.system(size: 7).italic()).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(6)
        .frame(maxWidth: .infinity, minHeight: 118, maxHeight: 118, alignment: .topLeading)
        .background(day.isWeekend ? Color.teal.opacity(0.07) : Color.clear)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.15)).frame(height: 0.5) }
    }
}

// MARK: - JSON yedek

struct AjanBackup: Codable {
    struct Item: Codable {
        var uid, title, dayISO, statusRaw: String
        var minuteOfDay: Int?
        var orgShortName, movedFromISO: String?
        var order: Int
        var createdAt: Date
        // v2
        var detail: String?
        var priority: Int?
        var reminderOffsets: String?
        var tagUIDs: String?
        var seriesUID: String?
        var completedAt: Date?
        var carriedCount: Int?
        // v4
        var contactName: String?
        var contactPhone: String?
        var contactEmail: String?
        var address: String?
        var latitude: Double?
        var longitude: Double?
        // Faz 8
        var waitingSinceISO: String?
    }
    struct TagDTO: Codable { var uid, name, colorHex, symbol: String; var order: Int }
    struct SubDTO: Codable { var uid, parentUID, title: String; var done: Bool; var order: Int }
    struct SeriesDTO: Codable {
        var uid, title, ruleJSON, startISO: String
        var minuteOfDay: Int?
        var orgShortName: String?
        var tagUIDs, reminderOffsets, detail, skippedISOs: String
        var priority: Int
        var isActive: Bool
    }
    struct Note: Codable { var dayISO, text: String; var water: Int }
    struct Leave: Codable { var startISO, endISO, typeRaw, note: String; var isDraft: Bool? = nil }
    struct Org: Codable { var name, shortName, colorHex: String; var address: String? = nil }
    struct HabitDTO: Codable { var uid, name, symbol, colorHex: String; var order: Int }
    struct Check: Codable { var habitUID, dayISO: String }

    var version = 4
    var exportedAt = Date()
    var v4: V4? = nil
    var tags: [TagDTO]? = nil
    var subtasks: [SubDTO]? = nil
    var series: [SeriesDTO]? = nil
    var items: [Item]
    var notes: [Note]
    var leaves: [Leave]
    var orgs: [Org]
    var workedWeekends: [String]
    var habits: [HabitDTO]
    var habitChecks: [Check]
    var settings: [String: String]

    static let settingKeys = [SettingsKey.leaveOpeningBalance, SettingsKey.leaveOpeningDate, SettingsKey.leaveAnnualDays,
                              SettingsKey.disabledHolidayCategories, SettingsKey.waterGoal,
                              SettingsKey.defaultReminder, SettingsKey.carryMode]

    @MainActor
    static func export(context: ModelContext) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ajan-yedek-\(CivilDate.today().iso).json")
        try encoded(context: context, includeAttachments: false).write(to: url, options: .atomic)
        return url
    }

    @MainActor
    static func encoded(context: ModelContext, includeAttachments: Bool) throws -> Data {
        let base = AjanBackup(
            items: try context.fetch(FetchDescriptor<AgendaItem>()).map {
                Item(uid: $0.uid, title: $0.title, dayISO: $0.dayISO, statusRaw: $0.statusRaw, minuteOfDay: $0.minuteOfDay,
                     orgShortName: $0.orgShortName, movedFromISO: $0.movedFromISO, order: $0.order, createdAt: $0.createdAt,
                     detail: $0.detail, priority: $0.priority, reminderOffsets: $0.reminderOffsets, tagUIDs: $0.tagUIDs,
                     seriesUID: $0.seriesUID, completedAt: $0.completedAt, carriedCount: $0.carriedCount,
                     contactName: $0.contactName, contactPhone: $0.contactPhone, contactEmail: $0.contactEmail,
                     address: $0.address, latitude: $0.latitude, longitude: $0.longitude, waitingSinceISO: $0.waitingSinceISO)
            },
            notes: try context.fetch(FetchDescriptor<DayNote>()).map { Note(dayISO: $0.dayISO, text: $0.text, water: $0.water) },
            leaves: try context.fetch(FetchDescriptor<LeaveEntry>()).map {
                Leave(startISO: $0.startISO, endISO: $0.endISO, typeRaw: $0.typeRaw, note: $0.note, isDraft: $0.isDraft)
            },
            orgs: try context.fetch(FetchDescriptor<OrgEntry>()).map {
                Org(name: $0.name, shortName: $0.shortName, colorHex: $0.colorHex, address: $0.address)
            },
            workedWeekends: try context.fetch(FetchDescriptor<WorkedWeekend>()).map(\.dayISO),
            habits: try context.fetch(FetchDescriptor<Habit>()).map {
                HabitDTO(uid: $0.uid, name: $0.name, symbol: $0.symbol, colorHex: $0.colorHex, order: $0.order)
            },
            habitChecks: try context.fetch(FetchDescriptor<HabitCheck>()).map { Check(habitUID: $0.habitUID, dayISO: $0.dayISO) },
            settings: Dictionary(uniqueKeysWithValues: settingKeys.compactMap { key in
                AppGroup.defaults.object(forKey: key).map { (key, "\($0)") }
            })
        )
        var backup = base
        backup.tags = try context.fetch(FetchDescriptor<TagEntry>()).map {
            TagDTO(uid: $0.uid, name: $0.name, colorHex: $0.colorHex, symbol: $0.symbol, order: $0.order)
        }
        backup.subtasks = try context.fetch(FetchDescriptor<SubTask>()).map {
            SubDTO(uid: $0.uid, parentUID: $0.parentUID, title: $0.title, done: $0.done, order: $0.order)
        }
        backup.series = try context.fetch(FetchDescriptor<RecurringSeries>()).map {
            SeriesDTO(uid: $0.uid, title: $0.title, ruleJSON: $0.ruleJSON, startISO: $0.startISO, minuteOfDay: $0.minuteOfDay,
                      orgShortName: $0.orgShortName, tagUIDs: $0.tagUIDs, reminderOffsets: $0.reminderOffsets,
                      detail: $0.detail, skippedISOs: $0.skippedISOs, priority: $0.priority, isActive: $0.isActive)
        }
        backup.v4 = try V4.make(context: context, includeAttachments: includeAttachments)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(backup)
    }

    /// Mevcut verinin üzerine ekler; aynı kayıtlar (uid / gün / kısaltma) tekrar eklenmez.
    @MainActor
    static func importFile(_ url: URL, context: ModelContext) throws -> Int {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let b = try decoder.decode(AjanBackup.self, from: Data(contentsOf: url))
        var added = 0

        let itemUIDs = Set(try context.fetch(FetchDescriptor<AgendaItem>()).map(\.uid))
        for i in b.items where !itemUIDs.contains(i.uid) {
            let item = AgendaItem(title: i.title, day: CivilDate(iso: i.dayISO) ?? .today(),
                                  minuteOfDay: i.minuteOfDay, orgShortName: i.orgShortName, order: i.order)
            item.uid = i.uid
            item.statusRaw = i.statusRaw
            item.movedFromISO = i.movedFromISO
            item.createdAt = i.createdAt
            item.detail = i.detail ?? ""
            item.priority = i.priority ?? 0
            item.reminderOffsets = i.reminderOffsets ?? ""
            item.tagUIDs = i.tagUIDs ?? ""
            item.seriesUID = i.seriesUID
            item.completedAt = i.completedAt
            item.carriedCount = i.carriedCount ?? 0
            item.contactName = i.contactName ?? ""
            item.contactPhone = i.contactPhone ?? ""
            item.contactEmail = i.contactEmail ?? ""
            item.address = i.address ?? ""
            item.latitude = i.latitude
            item.longitude = i.longitude
            item.waitingSinceISO = i.waitingSinceISO
            context.insert(item)
            added += 1
        }

        let tagUIDs = Set(try context.fetch(FetchDescriptor<TagEntry>()).map(\.uid))
        for t in b.tags ?? [] where !tagUIDs.contains(t.uid) {
            let tag = TagEntry(name: t.name, colorHex: t.colorHex, symbol: t.symbol, order: t.order)
            tag.uid = t.uid
            context.insert(tag)
            added += 1
        }

        let subUIDs = Set(try context.fetch(FetchDescriptor<SubTask>()).map(\.uid))
        for st in b.subtasks ?? [] where !subUIDs.contains(st.uid) {
            let sub = SubTask(parentUID: st.parentUID, title: st.title, order: st.order)
            sub.uid = st.uid
            sub.done = st.done
            context.insert(sub)
            added += 1
        }

        let seriesUIDs = Set(try context.fetch(FetchDescriptor<RecurringSeries>()).map(\.uid))
        for sd in b.series ?? [] where !seriesUIDs.contains(sd.uid) {
            let rs = RecurringSeries(title: sd.title, rule: RecurrenceRule.decode(sd.ruleJSON) ?? .everyDay,
                                     start: CivilDate(iso: sd.startISO) ?? .today())
            rs.uid = sd.uid
            rs.minuteOfDay = sd.minuteOfDay
            rs.orgShortName = sd.orgShortName
            rs.tagUIDs = sd.tagUIDs
            rs.reminderOffsets = sd.reminderOffsets
            rs.detail = sd.detail
            rs.skippedISOs = sd.skippedISOs
            rs.priority = sd.priority
            rs.isActive = sd.isActive
            context.insert(rs)
            added += 1
        }

        let existingNotes = try context.fetch(FetchDescriptor<DayNote>())
        for n in b.notes {
            if let note = existingNotes.first(where: { $0.dayISO == n.dayISO }) {
                if note.text.isEmpty { note.text = n.text }
                note.water = max(note.water, n.water)
            } else {
                let note = DayNote(day: CivilDate(iso: n.dayISO) ?? .today(), text: n.text)
                note.water = n.water
                context.insert(note)
                added += 1
            }
        }

        let leaveKeys = Set(try context.fetch(FetchDescriptor<LeaveEntry>()).map { "\($0.startISO)|\($0.endISO)|\($0.typeRaw)" })
        for l in b.leaves where !leaveKeys.contains("\(l.startISO)|\(l.endISO)|\(l.typeRaw)") {
            guard let s = CivilDate(iso: l.startISO), let e = CivilDate(iso: l.endISO) else { continue }
            let entry = LeaveEntry(start: s, end: e, type: LeaveType(rawValue: l.typeRaw) ?? .annual, note: l.note)
            entry.isDraft = l.isDraft ?? false
            context.insert(entry)
            added += 1
        }

        let orgKeys = Set(try context.fetch(FetchDescriptor<OrgEntry>()).map(\.shortName))
        for o in b.orgs where !orgKeys.contains(o.shortName) {
            let org = OrgEntry(name: o.name, shortName: o.shortName, colorHex: o.colorHex)
            org.address = o.address ?? ""
            context.insert(org)
            added += 1
        }

        let workedKeys = Set(try context.fetch(FetchDescriptor<WorkedWeekend>()).map(\.dayISO))
        for w in b.workedWeekends where !workedKeys.contains(w) {
            if let d = CivilDate(iso: w) { context.insert(WorkedWeekend(day: d)); added += 1 }
        }

        let habitUIDs = Set(try context.fetch(FetchDescriptor<Habit>()).map(\.uid))
        for h in b.habits where !habitUIDs.contains(h.uid) {
            let habit = Habit(name: h.name, symbol: h.symbol, colorHex: h.colorHex, order: h.order)
            habit.uid = h.uid
            context.insert(habit)
            added += 1
        }

        let checkKeys = Set(try context.fetch(FetchDescriptor<HabitCheck>()).map { "\($0.habitUID)|\($0.dayISO)" })
        for c in b.habitChecks where !checkKeys.contains("\(c.habitUID)|\(c.dayISO)") {
            if let d = CivilDate(iso: c.dayISO) { context.insert(HabitCheck(habitUID: c.habitUID, day: d)); added += 1 }
        }

        if let v4 = b.v4 { added += try v4.restore(context: context) }

        for (key, value) in b.settings {
            if key == SettingsKey.waterGoal, let v = Int(value) {
                AppGroup.defaults.set(v, forKey: key)
            } else if [SettingsKey.leaveOpeningBalance, SettingsKey.leaveAnnualDays].contains(key), let v = Double(value) {
                AppGroup.defaults.set(v, forKey: key)
            } else if key == SettingsKey.defaultReminder || key == SettingsKey.carryMode {
                AppGroup.defaults.set(value, forKey: key)
            } else if AjanBackup.settingKeys.contains(key) {
                AppGroup.defaults.set(value, forKey: key)
            }
        }

        try context.save()
        AppGroup.reloadWidgets()
        return added
    }
}

/// Paylaşım sayfası (PDF / JSON dosyası için).
struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}
