import SwiftUI
import SwiftData
import AjandaCore

/// Görev, not, alt görev ve taranmış sayfalarda Türkçe duyarlı arama.
struct SearchScreen: View {
    @Environment(Navigator.self) private var nav
    @Query private var items: [AgendaItem]
    @Query private var notes: [DayNote]
    @Query private var subtasks: [SubTask]
    @Query private var scans: [PageScan]
    @Query private var attachments: [TaskAttachment]
    @Query private var workLogs: [WorkLog]
    @Query(sort: [SortDescriptor(\TagEntry.order)]) private var tags: [TagEntry]
    @Query private var orgs: [OrgEntry]
    @AppStorage(SettingsKey.recentSearches, store: AppGroup.defaults) private var recentRaw = ""

    @State private var query = ""
    @State private var tagUID = ""
    @State private var org = ""
    @State private var status: StatusFilter = .all
    @State private var range: RangeFilter = .all
    @State private var openItem: AgendaItem?

    enum StatusFilter: String, CaseIterable, Identifiable {
        case all, open, waiting, done
        var id: String { rawValue }
        var title: String { switch self { case .all: "Tümü"; case .open: "Açık"; case .waiting: "Cevap bekleyen"; case .done: "Tamamlanan" } }
    }

    enum RangeFilter: String, CaseIterable, Identifiable {
        case all, month, quarter, upcoming
        var id: String { rawValue }
        var title: String {
            switch self { case .all: "Tüm zamanlar"; case .month: "Son 30 gün"; case .quarter: "Son 3 ay"; case .upcoming: "Gelecek" }
        }
    }

    struct Hit: Identifiable {
        enum Kind { case item(AgendaItem), note, scan, subtask(AgendaItem) }
        let id: String
        let day: CivilDate
        let kind: Kind
        let title: String
        let detail: String?
    }

    private var recent: [String] { recentRaw.split(separator: "\n").map(String.init) }

    private var hasFilter: Bool { !tagUID.isEmpty || !org.isEmpty || status != .all || range != .all }

    private func inRange(_ d: CivilDate) -> Bool {
        let today = CivilDate.today()
        switch range {
        case .all: return true
        case .month: return d >= today.adding(days: -30) && d <= today
        case .quarter: return d >= today.adding(days: -92) && d <= today
        case .upcoming: return d >= today
        }
    }

    private func itemPasses(_ i: AgendaItem) -> Bool {
        if !tagUID.isEmpty, !i.hasTag(tagUID) { return false }
        if !org.isEmpty, i.orgShortName != org { return false }
        switch status {
        case .all: break
        case .open: if i.status != .open { return false }
        case .waiting: if i.status != .waiting { return false }
        case .done: if i.status != .done { return false }
        }
        return inRange(i.day)
    }

    private var hits: [Hit] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty || hasFilter else { return [] }
        let match: (String) -> Bool = { q.isEmpty ? true : SearchText.matches(q, in: $0) }
        var out: [Hit] = []
        let byUID = Dictionary(items.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        for i in items where itemPasses(i) && (match(i.title) || match(i.detail) || (i.orgShortName.map(match) ?? false)
                                                   || (!q.isEmpty && (match(i.contactName) || match(i.address)))) {
            out.append(Hit(id: "i" + i.uid, day: i.day, kind: .item(i), title: i.title,
                           detail: i.detail.isEmpty ? nil : SearchText.snippet(q, in: i.detail)))
        }
        if !q.isEmpty {
            for s in subtasks where match(s.title) {
                guard let parent = byUID[s.parentUID], itemPasses(parent) else { continue }
                out.append(Hit(id: "s" + s.uid, day: parent.day, kind: .subtask(parent), title: s.title, detail: "Adım · \(parent.title)"))
            }
            for a in attachments where a.parentKindRaw == "item" && (match(a.ocrText) || match(a.fileName)) {
                guard let parent = byUID[a.parentUID], itemPasses(parent) else { continue }
                out.append(Hit(id: "a" + a.uid, day: parent.day, kind: .subtask(parent), title: a.fileName,
                               detail: "Ek · \(parent.title)" + (a.ocrText.isEmpty ? "" : " · " + SearchText.snippet(q, in: a.ocrText))))
            }
            for l in workLogs where match(l.summary) || match(l.materials) {
                guard let parent = byUID[l.itemUID], itemPasses(parent) else { continue }
                out.append(Hit(id: "w" + l.uid, day: l.day, kind: .subtask(parent), title: l.summary.isEmpty ? l.materials : l.summary,
                               detail: "İş kaydı · \(parent.title)"))
            }
            if tagUID.isEmpty && org.isEmpty && status == .all {
                for n in notes where match(n.text) {
                    guard let d = CivilDate(iso: n.dayISO), inRange(d) else { continue }
                    out.append(Hit(id: "n" + n.dayISO, day: d, kind: .note, title: "Günün notu",
                                   detail: SearchText.snippet(q, in: n.text)))
                }
                for s in scans where match(s.ocrText) {
                    guard let d = CivilDate(iso: s.dayISO), inRange(d) else { continue }
                    out.append(Hit(id: "p\(s.persistentModelID.hashValue)", day: d, kind: .scan, title: "Taranan sayfa",
                                   detail: SearchText.snippet(q, in: s.ocrText)))
                }
            }
        }
        return out.sorted { $0.day > $1.day }
    }

    var body: some View {
        NavigationStack {
            List {
                filterSection
                let results = hits
                if query.isEmpty && !hasFilter {
                    suggestions
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    let groups = Dictionary(grouping: results, by: \.day)
                    ForEach(groups.keys.sorted(by: >), id: \.self) { day in
                        Section {
                            ForEach(groups[day] ?? []) { hit in row(hit) }
                        } header: {
                            Text(day.longTurkish)
                        }
                    }
                }
            }
            .navigationTitle("Ara")
            .searchable(text: $query, prompt: "Görev, not, kişi, ek, taranan sayfa…")
            .onSubmit(of: .search) { remember(query) }
            .sheet(item: $openItem) { TaskDetailSheet(item: $0) }
        }
    }

    private var filterSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        Picker("Durum", selection: $status) { ForEach(StatusFilter.allCases) { Text($0.title).tag($0) } }
                    } label: { filterChip(status == .all ? "Durum" : status.title, "circle.dashed", active: status != .all) }
                    Menu {
                        Picker("Zaman", selection: $range) { ForEach(RangeFilter.allCases) { Text($0.title).tag($0) } }
                    } label: { filterChip(range == .all ? "Zaman" : range.title, "calendar", active: range != .all) }
                    Menu {
                        Picker("Etiket", selection: $tagUID) {
                            Text("Tümü").tag("")
                            ForEach(tags) { Text($0.name).tag($0.uid) }
                        }
                    } label: { filterChip(tags.first { $0.uid == tagUID }?.name ?? "Etiket", "tag", active: !tagUID.isEmpty) }
                    Menu {
                        Picker("Kurum", selection: $org) {
                            Text("Tümü").tag("")
                            ForEach(orgs) { Text($0.shortName).tag($0.shortName) }
                        }
                    } label: { filterChip(org.isEmpty ? "Kurum" : org, "building.2", active: !org.isEmpty) }
                    if hasFilter {
                        Button("Temizle") { tagUID = ""; org = ""; status = .all; range = .all }.font(.subheadline)
                    }
                }
            }
        }
    }

    private var suggestions: some View {
        Group {
            Section("Hazır aramalar") {
                Button("Açık kalan tüm işler", systemImage: "circle") { status = .open; range = .all }
                Button("Gelecekteki işler", systemImage: "calendar.badge.clock") { range = .upcoming; status = .open }
                Button("Son 30 günde tamamlananlar", systemImage: "checkmark.circle") { status = .done; range = .month }
            }
            if !recent.isEmpty {
                Section {
                    ForEach(recent, id: \.self) { r in
                        Button(r, systemImage: "clock.arrow.circlepath") { query = r }
                    }
                } header: {
                    HStack {
                        Text("Son aramalar")
                        Spacer()
                        Button("Temizle") { recentRaw = "" }.font(.caption).textCase(nil)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ hit: Hit) -> some View {
        Button {
            remember(query)
            switch hit.kind {
            case .item(let i), .subtask(let i): openItem = i
            case .note, .scan: nav.open(hit.day)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon(hit)).foregroundStyle(.secondary).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.title).foregroundStyle(.primary)
                        .strikethrough(isStruck(hit))
                    if let d = hit.detail { Text(d).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer()
                Button { nav.open(hit.day) } label: { Image(systemName: "arrow.right.circle") }
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor)
            }
        }
        .buttonStyle(.plain)
    }

    private func isStruck(_ hit: Hit) -> Bool {
        if case .item(let i) = hit.kind { return i.status == .cancelled || i.status == .moved }
        return false
    }

    private func icon(_ hit: Hit) -> String {
        switch hit.kind {
        case .item(let i): i.status == .done ? "checkmark.circle.fill" : "circle"
        case .subtask: "checklist"
        case .note: "note.text"
        case .scan: "doc.viewfinder"
        }
    }

    private func filterChip(_ title: String, _ symbol: String, active: Bool) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background((active ? Color.accentColor : Color.secondary).opacity(active ? 0.2 : 0.1), in: Capsule())
            .foregroundStyle(active ? Color.accentColor : .primary)
    }

    private func remember(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        recentRaw = ([t] + recent.filter { $0 != t }).prefix(6).joined(separator: "\n")
    }
}
