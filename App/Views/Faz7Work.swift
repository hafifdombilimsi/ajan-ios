import SwiftUI
import SwiftData
import UIKit
import AjandaCore

// MARK: - Kurum dosyası

struct OrgsScreen: View {
    @Query(sort: [SortDescriptor(\OrgEntry.createdAt)]) private var orgs: [OrgEntry]
    @Query private var assets: [OrgAsset]

    /// Önümüzdeki 90 günde bitecek garanti ve bakımlar
    private var expiring: [(asset: OrgAsset, day: CivilDate)] {
        let today = CivilDate.today(), end = today.adding(days: 90)
        return assets.compactMap { a in
            a.expiries.first { $0.day >= today && $0.day <= end }.map { (asset: a, day: $0.day) }
        }
        .sorted { $0.day < $1.day }
    }

    var body: some View {
        let soon = expiring
        List {
            if orgs.isEmpty {
                Text("Henüz kurum yok. Ayarlar > Kurumlar'dan ekleyebilirsin.").foregroundStyle(.secondary)
            }
            if !soon.isEmpty {
                Section("90 gün içinde biten garanti ve bakımlar") {
                    ForEach(soon, id: \.asset.uid) { e in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(e.asset.orgShortName) · \(e.asset.name)")
                            AssetExpiryLabels(asset: e.asset)
                        }
                    }
                }
            }
            ForEach(orgs) { o in
                NavigationLink { OrgFileView(org: o) } label: {
                    HStack {
                        Circle().fill(Color(hex: o.colorHex)).frame(width: 12, height: 12)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(o.shortName).font(.headline)
                            if o.name != o.shortName { Text(o.name).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Kurumlar")
    }
}

struct OrgFileView: View {
    @Bindable var org: OrgEntry
    @Environment(\.modelContext) private var context
    @Query private var contacts: [OrgContact]
    @Query private var sites: [OrgSite]
    @Query private var assets: [OrgAsset]
    @Query private var notes: [OrgNote]
    @Query private var items: [AgendaItem]
    @Query private var logs: [WorkLog]
    @Query private var expenses: [Expense]
    @State private var editingContact: OrgContact?
    @State private var editingSite: OrgSite?
    @State private var editingAsset: OrgAsset?
    @State private var editingNote: OrgNote?
    @State private var adding: AddKind?
    @State private var unlockedSecrets = false
    @State private var openItem: AgendaItem?

    enum AddKind: String, Identifiable { case contact, site, asset, note, secret; var id: String { rawValue } }

    init(org: OrgEntry) {
        self.org = org
        let s = org.shortName
        _contacts = Query(filter: #Predicate<OrgContact> { $0.orgShortName == s }, sort: [SortDescriptor(\.order), SortDescriptor(\.name)])
        _sites = Query(filter: #Predicate<OrgSite> { $0.orgShortName == s }, sort: [SortDescriptor(\.name)])
        _assets = Query(filter: #Predicate<OrgAsset> { $0.orgShortName == s }, sort: [SortDescriptor(\.name)])
        _notes = Query(filter: #Predicate<OrgNote> { $0.orgShortName == s }, sort: [SortDescriptor(\.updatedAt, order: .reverse)])
        _items = Query(filter: #Predicate<AgendaItem> { $0.orgShortName == s }, sort: [SortDescriptor(\.dayISO, order: .reverse)])
        _logs = Query(filter: #Predicate<WorkLog> { $0.orgShortName == s }, sort: [SortDescriptor(\.dayISO, order: .reverse)])
        _expenses = Query(filter: #Predicate<Expense> { $0.orgShortName == s }, sort: [SortDescriptor(\.dayISO, order: .reverse)])
    }

    var body: some View {
        List {
            Section("Adres") {
                AddressField(address: $org.address)
            }

            Section {
                ForEach(contacts) { c in
                    HStack {
                        Button { editingContact = c } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.name).foregroundStyle(.primary)
                                Text([c.role, c.phone].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        Spacer()
                        ContactButtons(phone: c.phone, email: c.email)
                    }
                }
                .onDelete { idx in idx.map { contacts[$0] }.forEach { context.delete($0) } }
            } header: {
                header("Muhataplar", .contact)
            }

            Section {
                ForEach(sites) { s in
                    Button { editingSite = s } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).foregroundStyle(.primary)
                            if !s.address.isEmpty { Text(s.address).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
                .onDelete { idx in idx.map { sites[$0] }.forEach { context.delete($0) } }
            } header: {
                header("Yerleşkeler / şubeler", .site)
            }

            Section {
                ForEach(assets) { a in
                    Button { editingAsset = a } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.name).foregroundStyle(.primary)
                            Text([a.identifier, sites.first { $0.uid == a.siteUID }?.name ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                            AssetExpiryLabels(asset: a)
                        }
                    }
                }
                .onDelete { idx in idx.map { assets[$0] }.forEach { context.delete($0) } }
            } header: {
                header("Cihaz ve devreler", .asset)
            }

            Section {
                ForEach(notes) { n in
                    if n.isSecret && !unlockedSecrets {
                        Button("Gizli not · görmek için dokun", systemImage: "lock.fill") {
                            Task { unlockedSecrets = await AppLock.authenticate(reason: "Gizli notu görmek için") }
                        }
                    } else {
                        Button { editingNote = n } label: {
                            HStack(alignment: .top) {
                                if n.isSecret { Image(systemName: "lock.open").foregroundStyle(.orange) }
                                Text(n.text).foregroundStyle(.primary).lineLimit(4)
                            }
                        }
                    }
                }
                .onDelete { idx in idx.map { notes[$0] }.forEach { context.delete($0) } }
            } header: {
                HStack {
                    Text("Notlar")
                    Spacer()
                    Menu("Ekle", systemImage: "plus") {
                        Button("Not", systemImage: "note.text") { adding = .note }
                        Button("Gizli not (şifre vb.)", systemImage: "lock") { adding = .secret }
                    }
                    .font(.caption).textCase(nil)
                }
            } footer: {
                Text("Gizli notlar \(AppLock.biometryName) ile açılır, aramada ve bildirimlerde görünmez.")
            }

            Section("Geçmiş işler") {
                let done = items.filter { $0.status == .done }.count
                LabeledContent("Toplam", value: "\(items.count) iş · \(done) biten")
                ForEach(items.prefix(15)) { item in
                    Button { openItem = item } label: {
                        HStack {
                            Image(systemName: item.status == .done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(item.status == .done ? Color.accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).foregroundStyle(.primary).lineLimit(2)
                                Text(item.day.longTurkish).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if items.count > 15 {
                    NavigationLink("Tümünü gör (\(items.count))") { OrgItemsView(org: org.shortName, items: items) }
                }
            }

            if !logs.isEmpty {
                Section("İş kayıtları") {
                    LabeledContent("Toplam süre", value: DurationText.text(logs.reduce(0) { $0 + $1.minutes }))
                    ForEach(logs.prefix(10)) { l in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.summary.isEmpty ? "İş kaydı" : l.summary).lineLimit(2)
                            Text("\(l.day.shortTurkish) · \(DurationText.text(l.minutes))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    NavigationLink("Faaliyet raporu") { ActivityReportView(initialOrg: org.shortName) }
                }
            }

            if !expenses.isEmpty {
                Section("Masraflar") {
                    LabeledContent("Toplam", value: Money.format(expenses.reduce(0) { $0 + $1.amountKurus }))
                    ForEach(expenses.prefix(10)) { e in
                        LabeledContent("\(e.day.shortTurkish) · \(e.category.title)", value: Money.format(e.amountKurus))
                    }
                }
            }
        }
        .keyboardDone()
        .navigationTitle(org.shortName)
        .onDisappear { try? context.save() }
        .sheet(item: $editingContact) { OrgContactEditor(org: org.shortName, contact: $0) }
        .sheet(item: $editingSite) { OrgSiteEditor(org: org.shortName, site: $0) }
        .sheet(item: $editingAsset) { OrgAssetEditor(org: org.shortName, asset: $0, sites: sites) }
        .sheet(item: $editingNote) { OrgNoteEditor(org: org.shortName, note: $0, secret: $0.isSecret) }
        .sheet(item: $adding) { kind in
            switch kind {
            case .contact: OrgContactEditor(org: org.shortName, contact: nil)
            case .site: OrgSiteEditor(org: org.shortName, site: nil)
            case .asset: OrgAssetEditor(org: org.shortName, asset: nil, sites: sites)
            case .note: OrgNoteEditor(org: org.shortName, note: nil, secret: false)
            case .secret: OrgNoteEditor(org: org.shortName, note: nil, secret: true)
            }
        }
        .sheet(item: $openItem) { TaskDetailSheet(item: $0) }
    }

    private func header(_ title: String, _ kind: AddKind) -> some View {
        HStack {
            Text(title)
            Spacer()
            Button("Ekle", systemImage: "plus") { adding = kind }.font(.caption).textCase(nil)
        }
    }
}

/// Kurum kayıtları için ortak düzenleyici kabuğu.
struct SimpleEditor<Content: View>: View {
    let title: String
    var canSave = true
    let onSave: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { content }
                .keyboardDone()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Kaydet") { onSave(); dismiss() }.disabled(!canSave)
                    }
                }
        }
    }
}

struct OrgContactEditor: View {
    let org: String
    let contact: OrgContact?
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var role = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var note = ""

    var body: some View {
        SimpleEditor(title: contact == nil ? "Yeni muhatap" : "Muhatap", canSave: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
            let c = contact ?? {
                let n = OrgContact(org: org, name: "")
                context.insert(n)
                return n
            }()
            c.name = name.trimmingCharacters(in: .whitespaces)
            c.role = role
            c.phone = phone
            c.email = email
            c.note = note
            try? context.save()
        } content: {
            TextField("Ad soyad", text: $name).textContentType(.name)
            TextField("Görevi (ör. Bilgi işlem sorumlusu)", text: $role)
            TextField("Telefon", text: $phone).keyboardType(.phonePad)
            TextField("E-posta", text: $email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
            TextField("Not", text: $note, axis: .vertical)
            Button("Rehberden doldur", systemImage: "person.crop.circle.badge.plus") {
                ContactPickerPresenter.present { p in
                    name = p.name
                    phone = p.phones.first ?? ""
                    email = p.emails.first ?? ""
                }
            }
        }
        .onAppear {
            guard let c = contact else { return }
            name = c.name; role = c.role; phone = c.phone; email = c.email; note = c.note
        }
    }
}

struct OrgSiteEditor: View {
    let org: String
    let site: OrgSite?
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var address = ""
    @State private var note = ""

    var body: some View {
        SimpleEditor(title: site == nil ? "Yeni yerleşke" : "Yerleşke", canSave: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
            let s = site ?? {
                let n = OrgSite(org: org, name: "")
                context.insert(n)
                return n
            }()
            s.name = name.trimmingCharacters(in: .whitespaces)
            s.address = address
            s.note = note
            try? context.save()
        } content: {
            TextField("Ad (ör. Merkez bina)", text: $name)
            AddressField(address: $address, lat: site?.latitude, lon: site?.longitude)
            TextField("Not (kat, giriş, kapı kodu…)", text: $note, axis: .vertical)
        }
        .onAppear {
            guard let s = site else { return }
            name = s.name; address = s.address; note = s.note
        }
    }
}

struct OrgAssetEditor: View {
    let org: String
    let asset: OrgAsset?
    let sites: [OrgSite]
    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var identifier = ""
    @State private var detail = ""
    @State private var siteUID = ""
    @State private var kind = AssetKind.device
    @State private var warrantyEnd: Date?
    @State private var maintenanceEnd: Date?
    @State private var reminders: Set<Int> = [30, 7]

    var body: some View {
        SimpleEditor(title: asset == nil ? "Yeni cihaz / devre" : kind.title, canSave: !name.trimmingCharacters(in: .whitespaces).isEmpty) {
            let a = asset ?? {
                let n = OrgAsset(org: org, name: "", kind: "device")
                context.insert(n)
                return n
            }()
            a.name = name.trimmingCharacters(in: .whitespaces)
            a.identifier = identifier
            a.detail = detail
            a.siteUID = siteUID.isEmpty ? nil : siteUID
            a.kindRaw = kind.rawValue
            a.warrantyEndISO = warrantyEnd.map { CivilDate(date: $0).iso }
            a.maintenanceEndISO = maintenanceEnd.map { CivilDate(date: $0).iso }
            a.expiryReminders = reminders.sorted(by: >).map(String.init).joined(separator: ",")
            PersonalOps.finish(context)
        } content: {
            Picker("Tür", selection: $kind) {
                ForEach(AssetKind.allCases) { Text($0.title).tag($0) }
            }
            TextField("Ad (ör. Yazıcı 2. kat)", text: $name)
            TextField("Seri no / devre no / IP", text: $identifier).textInputAutocapitalization(.never)
            if !sites.isEmpty {
                Picker("Yerleşke", selection: $siteUID) {
                    Text("Yok").tag("")
                    ForEach(sites) { Text($0.name).tag($0.uid) }
                }
            }
            TextField("Açıklama", text: $detail, axis: .vertical)
            Section("Bitiş tarihleri") {
                OptionalDateRow(title: "Garanti", date: $warrantyEnd)
                OptionalDateRow(title: "Bakım anlaşması", date: $maintenanceEnd)
            }
            if warrantyEnd != nil || maintenanceEnd != nil {
                Section("Hatırlat") {
                    ForEach([30, 14, 7, 1], id: \.self) { d in
                        Toggle("\(d) gün önce", isOn: Binding { reminders.contains(d) } set: { on in
                            if on { reminders.insert(d) } else { reminders.remove(d) }
                        })
                    }
                }
            }
        }
        .onAppear {
            guard let a = asset else { return }
            name = a.name; identifier = a.identifier; detail = a.detail; siteUID = a.siteUID ?? ""
            kind = AssetKind(rawValue: a.kindRaw) ?? .other
            warrantyEnd = a.warrantyEndISO.flatMap { CivilDate(iso: $0) }?.noonDate
            maintenanceEnd = a.maintenanceEndISO.flatMap { CivilDate(iso: $0) }?.noonDate
            reminders = Set(a.expiryReminderDays)
        }
    }
}

struct OrgNoteEditor: View {
    let org: String
    let note: OrgNote?
    let secret: Bool
    @Environment(\.modelContext) private var context
    @State private var text = ""

    var body: some View {
        SimpleEditor(title: secret ? "Gizli not" : "Not", canSave: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
            let n = note ?? {
                let x = OrgNote(org: org, text: "", isSecret: secret)
                context.insert(x)
                return x
            }()
            n.text = text
            n.updatedAt = Date()
            try? context.save()
        } content: {
            TextField(secret ? "Wi-Fi şifresi, sunucu bilgisi…" : "Not", text: $text, axis: .vertical).lineLimit(4...12)
        }
        .onAppear { text = note?.text ?? "" }
    }
}

// MARK: - İş kaydı

struct WorkLogSheet: View {
    let item: AgendaItem
    let log: WorkLog?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var sites: [OrgSite]
    @Query private var assets: [OrgAsset]
    @Query private var worked: [WorkedWeekend]
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""
    @State private var uid = UUID().uuidString
    @State private var summary = ""
    @State private var minutes = 60
    @State private var materials = ""
    @State private var siteUID = ""
    @State private var assetUIDs: Set<String> = []
    @State private var addOvertime = false
    @State private var saved = false

    init(item: AgendaItem, log: WorkLog?) {
        self.item = item
        self.log = log
        let org = item.orgShortName ?? "-"
        _sites = Query(filter: #Predicate<OrgSite> { $0.orgShortName == org }, sort: [SortDescriptor(\.name)])
        _assets = Query(filter: #Predicate<OrgAsset> { $0.orgShortName == org }, sort: [SortDescriptor(\.name)])
    }

    private var calendar: WorkCalendar { makeWorkCalendar(disabledCategories: disabledCategories, workedWeekends: worked) }

    var body: some View {
        let kind = OvertimeKind.of(item.day, calendar: calendar)
        NavigationStack {
            Form {
                Section {
                    Text(item.title).font(.headline)
                    TextField("Ne yapıldı?", text: $summary, axis: .vertical).lineLimit(2...8)
                }
                Section("Süre") {
                    Stepper(DurationText.text(minutes), value: $minutes, in: 0...(24 * 60), step: 15)
                    HStack {
                        ForEach([30, 60, 120, 240], id: \.self) { m in
                            Button(DurationText.text(m)) { minutes = m }
                                .buttonStyle(.bordered).tint(minutes == m ? .accentColor : .secondary).font(.caption)
                        }
                    }
                }
                if !sites.isEmpty || !assets.isEmpty {
                    Section("Yer ve cihaz") {
                        if !sites.isEmpty {
                            Picker("Yerleşke", selection: $siteUID) {
                                Text("Seçilmedi").tag("")
                                ForEach(sites) { Text($0.name).tag($0.uid) }
                            }
                        }
                        ForEach(assets.filter { siteUID.isEmpty || $0.siteUID == nil || $0.siteUID == siteUID }) { a in
                            Toggle(a.name, isOn: Binding { assetUIDs.contains(a.uid) } set: { on in
                                if on { assetUIDs.insert(a.uid) } else { assetUIDs.remove(a.uid) }
                            })
                        }
                    }
                }
                Section("Kullanılan malzeme") {
                    TextField("ör. 2 adet toner, 10 m kablo", text: $materials, axis: .vertical)
                }
                AttachmentsSection(parentUID: uid, parentKind: "worklog", title: "Fotoğraflar")
                if log == nil, kind != .weekday {
                    Section {
                        Toggle("Fazla mesai olarak da ekle", isOn: $addOvertime)
                    } footer: {
                        Text("\(kind.title) çalışması" + (Prefs.overtimeRules.daysPerWorkedDay[kind, default: 0] > 0 ? ", telafi izni kazandırır." : "."))
                    }
                }
            }
            .keyboardDone()
            .navigationTitle(log == nil ? "İş kaydı" : "İş kaydını düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet") { save(kind) } }
            }
            .onAppear {
                guard let l = log else {
                    addOvertime = kind == .sunday || kind == .holiday
                    return
                }
                uid = l.uid
                summary = l.summary
                minutes = l.minutes
                materials = l.materials
                siteUID = l.siteUID ?? ""
                assetUIDs = Set(l.assetUIDs.split(separator: ",").map(String.init))
            }
            .onDisappear {
                // Vazgeçildiyse yeni kayda eklenen fotoğrafları temizle
                guard log == nil, !saved else { return }
                let u = uid
                let orphans = (try? context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.parentUID == u }))) ?? []
                orphans.forEach { context.delete($0) }
                try? context.save()
            }
        }
    }

    private func save(_ kind: OvertimeKind) {
        let l = log ?? {
            let n = WorkLog(itemUID: item.uid, day: item.day, org: item.orgShortName)
            n.uid = uid
            context.insert(n)
            return n
        }()
        l.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        l.minutes = minutes
        l.materials = materials
        l.siteUID = siteUID.isEmpty ? nil : siteUID
        l.assetUIDs = assetUIDs.sorted().joined(separator: ",")
        if log == nil, addOvertime, kind != .weekday {
            let o = OvertimeEntry(day: item.day, minutes: max(minutes, 60), kind: kind, note: item.title)
            context.insert(o)
        }
        saved = true
        try? context.save()
        AppGroup.reloadWidgets()
        dismiss()
    }
}

/// Görev ayrıntısında iş kayıtları ve masraflar.
struct ItemWorkSection: View {
    let item: AgendaItem
    @Environment(\.modelContext) private var context
    @Query private var logs: [WorkLog]
    @Query private var expenses: [Expense]
    @State private var editingLog: WorkLog?
    @State private var addingLog = false
    @State private var editingExpense: Expense?
    @State private var addingExpense = false

    init(item: AgendaItem) {
        self.item = item
        let uid = item.uid
        _logs = Query(filter: #Predicate<WorkLog> { $0.itemUID == uid }, sort: [SortDescriptor(\.createdAt)])
        _expenses = Query(filter: #Predicate<Expense> { $0.itemUID == uid }, sort: [SortDescriptor(\.createdAt)])
    }

    var body: some View {
        Section {
            ForEach(logs) { l in
                Button { editingLog = l } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.summary.isEmpty ? "İş kaydı" : l.summary).foregroundStyle(.primary).lineLimit(3)
                        Text("\(l.day.shortTurkish) · \(DurationText.text(l.minutes))\(l.materials.isEmpty ? "" : " · \(l.materials)")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { idx in idx.map { logs[$0] }.forEach { context.delete($0) } }
            ForEach(expenses) { e in
                Button { editingExpense = e } label: {
                    LabeledContent {
                        Text(Money.format(e.amountKurus)).monospacedDigit()
                    } label: {
                        Label(e.note.isEmpty ? e.category.title : e.note, systemImage: e.category.symbol).foregroundStyle(.primary)
                    }
                }
            }
            .onDelete { idx in idx.map { expenses[$0] }.forEach { context.delete($0) } }
            HStack {
                Button("İş kaydı", systemImage: "wrench.and.screwdriver") { addingLog = true }.buttonStyle(.borderless)
                Spacer()
                Button("Masraf", systemImage: "turkishlirasign.circle") { addingExpense = true }.buttonStyle(.borderless)
            }
        } header: {
            Text("Yapılan iş ve masraf")
        }
        .sheet(item: $editingLog) { WorkLogSheet(item: item, log: $0) }
        .sheet(isPresented: $addingLog) { WorkLogSheet(item: item, log: nil) }
        .sheet(item: $editingExpense) { ExpenseEditor(expense: $0, preset: nil) }
        .sheet(isPresented: $addingExpense) {
            ExpenseEditor(expense: nil, preset: ExpensePreset(note: item.title, category: .other, org: item.orgShortName,
                                                              itemUID: item.uid, day: item.day))
        }
    }
}

// MARK: - Faaliyet raporu

enum ReportRange: String, CaseIterable, Identifiable {
    case thisMonth, lastMonth, thisYear, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .thisMonth: "Bu ay"
        case .lastMonth: "Geçen ay"
        case .thisYear: "Bu yıl"
        case .custom: "Özel"
        }
    }
    func bounds(custom: (Date, Date)) -> (CivilDate, CivilDate) {
        let t = CivilDate.today()
        switch self {
        case .thisMonth:
            return (CivilDate(t.year, t.month, 1), CivilDate(t.year, t.month, 1).addingMonthsClamped(1).adding(days: -1))
        case .lastMonth:
            let s = CivilDate(t.year, t.month, 1).addingMonthsClamped(-1)
            return (s, CivilDate(t.year, t.month, 1).adding(days: -1))
        case .thisYear:
            return (CivilDate(t.year, 1, 1), CivilDate(t.year, 12, 31))
        case .custom:
            let a = CivilDate(date: custom.0), b = CivilDate(date: custom.1)
            return (min(a, b), max(a, b))
        }
    }
}

struct ActivityReportView: View {
    var initialOrg: String? = nil
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\WorkLog.dayISO)]) private var logs: [WorkLog]
    @Query private var items: [AgendaItem]
    @Query(sort: [SortDescriptor(\OrgEntry.createdAt)]) private var orgs: [OrgEntry]
    @Query private var sites: [OrgSite]
    @AppStorage(SettingsKey.profileName, store: AppGroup.defaults) private var profileName = ""
    @AppStorage(SettingsKey.profileTitle, store: AppGroup.defaults) private var profileTitle = ""
    @State private var range = ReportRange.thisMonth
    @State private var customFrom = Date()
    @State private var customTo = Date()
    @State private var org = ""
    @State private var includeDone = true
    @State private var includePhotos = false
    @State private var shared: SharedFile?

    struct Row: Identifiable {
        var id: String
        var day: CivilDate
        var org: String
        var title: String
        var summary: String
        var minutes: Int
        var materials: String
        var place: String
        var logUID: String?
    }

    private var rows: [Row] {
        let (from, through) = range.bounds(custom: (customFrom, customTo))
        let f = from.iso, t = through.iso
        let titles = Dictionary(items.map { ($0.uid, $0) }, uniquingKeysWith: { a, _ in a })
        let siteNames = Dictionary(sites.map { ($0.uid, $0.name) }, uniquingKeysWith: { a, _ in a })
        var out: [Row] = logs.filter { $0.dayISO >= f && $0.dayISO <= t && (org.isEmpty || $0.orgShortName == org) }.map { l in
            Row(id: l.uid, day: l.day, org: l.orgShortName ?? WorkLogSummary.noOrg, title: titles[l.itemUID]?.title ?? "",
                summary: l.summary, minutes: l.minutes, materials: l.materials,
                place: l.siteUID.flatMap { siteNames[$0] } ?? "", logUID: l.uid)
        }
        if includeDone {
            let logged = Set(logs.map(\.itemUID))
            out += items.filter {
                $0.status == .done && $0.dayISO >= f && $0.dayISO <= t && $0.orgShortName != nil
                    && (org.isEmpty || $0.orgShortName == org) && !logged.contains($0.uid)
            }.map {
                Row(id: $0.uid, day: $0.day, org: $0.orgShortName ?? "", title: $0.title, summary: "", minutes: 0,
                    materials: "", place: $0.address, logUID: nil)
            }
        }
        return out.sorted { ($0.day, $0.org) < ($1.day, $1.org) }
    }

    var body: some View {
        let bounds = range.bounds(custom: (customFrom, customTo))
        let from = bounds.0, through = bounds.1
        let list = rows
        let totals = WorkLogSummary.totals(list.map { WorkLogRecord(day: $0.day, org: $0.org, minutes: $0.minutes) })
        List {
            Section {
                Picker("Dönem", selection: $range) {
                    ForEach(ReportRange.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if range == .custom {
                    DatePicker("Başlangıç", selection: $customFrom, displayedComponents: .date)
                    DatePicker("Bitiş", selection: $customTo, displayedComponents: .date)
                }
                Picker("Kurum", selection: $org) {
                    Text("Tümü").tag("")
                    ForEach(orgs) { Text($0.shortName).tag($0.shortName) }
                }
                Toggle("İş kaydı olmayan biten işleri de ekle", isOn: $includeDone)
                Toggle("Fotoğrafları PDF'e ekle", isOn: $includePhotos)
            } footer: {
                Text("\(from.longTurkish) – \(through.longTurkish)")
            }
            Section("Özet") {
                LabeledContent("İş sayısı", value: "\(totals.count)")
                LabeledContent("Toplam süre", value: DurationText.text(totals.minutes))
                ForEach(totals.byOrg.keys.sorted(), id: \.self) { k in
                    let v = totals.byOrg[k]!
                    LabeledContent(k, value: "\(v.count) iş · \(DurationText.text(v.minutes))")
                }
            }
            Section("İşler") {
                if list.isEmpty { Text("Bu dönemde kayıt yok.").foregroundStyle(.secondary) }
                ForEach(list) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title.isEmpty ? r.summary : r.title).lineLimit(2)
                        if !r.summary.isEmpty && !r.title.isEmpty { Text(r.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(3) }
                        Text([r.day.shortTurkish, r.org, r.minutes > 0 ? DurationText.text(r.minutes) : ""].filter { !$0.isEmpty }
                            .joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if profileName.isEmpty {
                Section {
                    TextField("Adın soyadın (rapor başlığı için)", text: $profileName)
                    TextField("Unvanın", text: $profileTitle)
                }
            }
        }
        .keyboardDone()
        .navigationTitle("Faaliyet raporu")
        .toolbar {
            Menu("Paylaş", systemImage: "square.and.arrow.up") {
                Button("PDF", systemImage: "doc.richtext") { exportPDF(list, totals, from, through) }
                Button("Excel (CSV)", systemImage: "tablecells") { exportCSV(list, from) }
            }
            .disabled(list.isEmpty)
        }
        .onAppear { if let initialOrg, org.isEmpty { org = initialOrg } }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
    }

    private var subtitle: String {
        [profileName, profileTitle].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func exportPDF(_ list: [Row], _ totals: WorkLogTotals, _ from: CivilDate, _ through: CivilDate) {
        var summary = ["Dönem: \(from.dotted) – \(through.dotted)", "Toplam: \(totals.count) iş, \(DurationText.text(totals.minutes))"]
        if !org.isEmpty { summary.append("Kurum: \(org)") }
        let byOrg = ReportPDF.Table(title: "Kurum bazında", columns: ["Kurum", "İş", "Süre"], widths: [0.5, 0.2, 0.3],
                                    rows: totals.byOrg.keys.sorted().map { k in
                                        let v = totals.byOrg[k]!
                                        return [k, "\(v.count)", DurationText.text(v.minutes)]
                                    })
        let detail = ReportPDF.Table(title: "İşler", columns: ["Tarih", "Kurum", "İş / yapılan", "Yer", "Süre"],
                                     widths: [0.12, 0.12, 0.5, 0.14, 0.12],
                                     rows: list.map { r in
                                         let text = [r.title, r.summary, r.materials.isEmpty ? "" : "Malzeme: \(r.materials)"]
                                             .filter { !$0.isEmpty }.joined(separator: "\n")
                                         return [r.day.dotted, r.org, text, r.place, r.minutes > 0 ? DurationText.text(r.minutes) : "-"]
                                     })
        var images: [UIImage] = []
        if includePhotos {
            let uids = Set(list.compactMap(\.logUID))
            let all = (try? context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.parentKindRaw == "worklog" }))) ?? []
            images = all.filter { uids.contains($0.parentUID) && $0.typeRaw == "image" }.prefix(24)
                .compactMap { $0.data.flatMap(UIImage.init(data:)) }
        }
        if let url = try? ReportPDF.make(fileName: "Faaliyet-raporu-\(from.iso).pdf", title: "Faaliyet raporu",
                                         subtitle: subtitle.isEmpty ? "\(from.dotted) – \(through.dotted)" : subtitle,
                                         summary: summary, tables: [byOrg, detail], images: images) {
            shared = SharedFile(url: url)
        }
    }

    private func exportCSV(_ list: [Row], _ from: CivilDate) {
        if let url = try? ReportPDF.csv(fileName: "Faaliyet-raporu-\(from.iso).csv",
                                        header: ["Tarih", "Kurum", "İş", "Yapılan", "Malzeme", "Yer", "Dakika"],
                                        rows: list.map { [$0.day.dotted, $0.org, $0.title, $0.summary, $0.materials, $0.place, "\($0.minutes)"] }) {
            shared = SharedFile(url: url)
        }
    }
}

// MARK: - Masraflar

struct ExpensePreset: Identifiable {
    var id = UUID()
    var note = ""
    var category = ExpenseCategory.other
    var org: String? = nil
    var itemUID: String? = nil
    var day: CivilDate = .today()
}

struct ExpensesScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\Expense.dayISO, order: .reverse)]) private var expenses: [Expense]
    @Query(sort: [SortDescriptor(\DutyTrip.startISO, order: .reverse)]) private var trips: [DutyTrip]
    @AppStorage(SettingsKey.perDiemDaily, store: AppGroup.defaults) private var perDiem = 0
    @AppStorage(SettingsKey.profileName, store: AppGroup.defaults) private var profileName = ""
    @State private var month = CivilDate(CivilDate.today().year, CivilDate.today().month, 1)
    @State private var editing: Expense?
    @State private var adding = false
    @State private var editingTrip: DutyTrip?
    @State private var addingTrip = false
    @State private var onlyPending = false
    @State private var shared: SharedFile?

    private var monthEnd: CivilDate { month.addingMonthsClamped(1).adding(days: -1) }

    var body: some View {
        let f = month.iso, t = monthEnd.iso
        let list = expenses.filter { $0.dayISO >= f && $0.dayISO <= t && (!onlyPending || ($0.isReimbursable && !$0.reimbursed)) }
        let s = ExpenseLedger.summary(list.map(\.record))
        let monthTrips = trips.filter { $0.startISO <= t && $0.endISO >= f }
        let tripDays = ExpenseLedger.perDiemDays(monthTrips.map { (start: $0.start, end: $0.end) }, from: month, through: monthEnd)
        List {
            Section {
                HStack {
                    Button { month = month.addingMonthsClamped(-1) } label: { Image(systemName: "chevron.left") }
                    Spacer()
                    Text(OrgReport.monthTitle(String(month.iso.prefix(7)))).font(.headline)
                    Spacer()
                    Button { month = month.addingMonthsClamped(1) } label: { Image(systemName: "chevron.right") }
                }
                .buttonStyle(.borderless)
                LabeledContent("Toplam", value: Money.format(s.total))
                if s.pendingReimbursement > 0 {
                    LabeledContent("Geri ödenecek", value: Money.format(s.pendingReimbursement))
                }
                if tripDays > 0 {
                    LabeledContent("Görev günü", value: perDiem > 0 ? "\(tripDays) gün · \(Money.format(tripDays * perDiem))" : "\(tripDays) gün")
                }
                Toggle("Yalnızca geri ödenmeyenler", isOn: $onlyPending)
            }
            if !s.byCategory.isEmpty {
                Section("Türe göre") {
                    ForEach(ExpenseCategory.allCases.filter { s.byCategory[$0] != nil }, id: \.self) { c in
                        LabeledContent { Text(Money.format(s.byCategory[c] ?? 0)).monospacedDigit() } label: {
                            Label(c.title, systemImage: c.symbol)
                        }
                    }
                }
            }
            Section("Harcamalar") {
                if list.isEmpty { Text("Bu ay masraf yok.").foregroundStyle(.secondary) }
                ForEach(list) { e in
                    Button { editing = e } label: { ExpenseRow(expense: e) }
                        .swipeActions(edge: .leading) {
                            if e.isReimbursable {
                                Button(e.reimbursed ? "Ödenmedi" : "Ödendi") { e.reimbursed.toggle(); try? context.save() }.tint(.green)
                            }
                        }
                }
                .onDelete { idx in idx.map { list[$0] }.forEach { context.delete($0) }; try? context.save() }
            }
            Section {
                ForEach(monthTrips) { tr in
                    Button { editingTrip = tr } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tr.place.isEmpty ? "Görev" : tr.place).foregroundStyle(.primary)
                            Text("\(tr.start.shortTurkish) – \(tr.end.shortTurkish)\(tr.orgShortName.map { " · \($0)" } ?? "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in idx.map { monthTrips[$0] }.forEach { context.delete($0) }; try? context.save() }
            } header: {
                HStack {
                    Text("Görevlendirmeler (harcırah)")
                    Spacer()
                    Button("Ekle", systemImage: "plus") { addingTrip = true }.font(.caption).textCase(nil)
                }
            } footer: {
                Text(perDiem > 0 ? "Günlük harcırah: \(Money.format(perDiem)). Ayarlardan değiştirebilirsin."
                     : "Günlük harcırah tutarını Ayarlar > Masraf'tan girersen toplam hesaplanır.")
            }
        }
        .navigationTitle("Masraflar")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Ekle", systemImage: "plus") { adding = true }
            }
            ToolbarItem(placement: .secondaryAction) {
                Menu("Paylaş", systemImage: "square.and.arrow.up") {
                    Button("PDF", systemImage: "doc.richtext") { exportPDF(list, s, tripDays) }
                    Button("Excel (CSV)", systemImage: "tablecells") { exportCSV(list) }
                }
            }
        }
        .sheet(item: $editing) { ExpenseEditor(expense: $0, preset: nil) }
        .sheet(isPresented: $adding) { ExpenseEditor(expense: nil, preset: nil) }
        .sheet(item: $editingTrip) { DutyTripEditor(trip: $0) }
        .sheet(isPresented: $addingTrip) { DutyTripEditor(trip: nil) }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
    }

    private func exportPDF(_ list: [Expense], _ s: ExpenseSummary, _ tripDays: Int) {
        var summary = ["Toplam: \(Money.format(s.total))"]
        if s.pendingReimbursement > 0 { summary.append("Geri ödenecek: \(Money.format(s.pendingReimbursement))") }
        if tripDays > 0 {
            summary.append("Görev günü: \(tripDays)" + (perDiem > 0 ? " · Harcırah: \(Money.format(tripDays * perDiem))" : ""))
        }
        let rows = list.sorted { $0.dayISO < $1.dayISO }.map {
            [$0.day.dotted, $0.category.title, $0.orgShortName ?? "", $0.note,
             $0.isReimbursable ? ($0.reimbursed ? "Ödendi" : "Bekliyor") : "-", Money.format($0.amountKurus)]
        }
        let uids = Set(list.map(\.uid))
        let receipts = ((try? context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.parentKindRaw == "expense" }))) ?? [])
            .filter { uids.contains($0.parentUID) && $0.typeRaw == "image" }.prefix(24)
            .compactMap { $0.data.flatMap(UIImage.init(data:)) }
        let title = OrgReport.monthTitle(String(month.iso.prefix(7)))
        if let url = try? ReportPDF.make(fileName: "Masraf-\(month.iso.prefix(7)).pdf", title: "Masraf beyanı",
                                         subtitle: [profileName, title].filter { !$0.isEmpty }.joined(separator: " · "),
                                         summary: summary,
                                         tables: [.init(columns: ["Tarih", "Tür", "Kurum", "Açıklama", "Geri ödeme", "Tutar"],
                                                        widths: [0.12, 0.16, 0.12, 0.32, 0.12, 0.16], rows: rows,
                                                        footer: ["", "", "", "Toplam", "", Money.format(s.total)])],
                                         images: Array(receipts)) {
            shared = SharedFile(url: url)
        }
    }

    private func exportCSV(_ list: [Expense]) {
        if let url = try? ReportPDF.csv(fileName: "Masraf-\(month.iso.prefix(7)).csv",
                                        header: ["Tarih", "Tür", "Kurum", "Açıklama", "Geri ödenecek", "Ödendi", "Tutar"],
                                        rows: list.sorted { $0.dayISO < $1.dayISO }.map {
                                            [$0.day.dotted, $0.category.title, $0.orgShortName ?? "", $0.note,
                                             $0.isReimbursable ? "Evet" : "Hayır", $0.reimbursed ? "Evet" : "Hayır",
                                             Money.format($0.amountKurus, currency: "").trimmingCharacters(in: .whitespaces)]
                                        }) {
            shared = SharedFile(url: url)
        }
    }
}

struct ExpenseRow: View {
    let expense: Expense

    var body: some View {
        HStack {
            Image(systemName: expense.category.symbol).foregroundStyle(.orange).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(expense.note.isEmpty ? expense.category.title : expense.note).foregroundStyle(.primary).lineLimit(1)
                Text([expense.day.shortTurkish, expense.orgShortName ?? "",
                      expense.isReimbursable ? (expense.reimbursed ? "geri ödendi" : "geri ödenecek") : ""]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(Money.format(expense.amountKurus)).monospacedDigit().foregroundStyle(.primary)
        }
    }
}

struct ExpenseEditor: View {
    let expense: Expense?
    let preset: ExpensePreset?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\OrgEntry.createdAt)]) private var orgs: [OrgEntry]
    @State private var uid = UUID().uuidString
    @State private var amount = ""
    @State private var category = ExpenseCategory.other
    @State private var date = Date()
    @State private var org = ""
    @State private var note = ""
    @State private var reimbursable = false
    @State private var reimbursed = false
    @State private var scanning = false
    @State private var hint: String?
    @State private var saved = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tutar (₺)", text: $amount).keyboardType(.decimalPad).font(.title2.monospacedDigit())
                    Picker("Tür", selection: $category) {
                        ForEach(ExpenseCategory.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    DatePicker("Tarih", selection: $date, displayedComponents: .date)
                    TextField("Açıklama", text: $note)
                    Picker("Kurum", selection: $org) {
                        Text("Yok").tag("")
                        ForEach(orgs) { Text($0.shortName).tag($0.shortName) }
                    }
                } footer: {
                    if let hint { Text(hint) }
                }
                Section {
                    Toggle("Kurumdan geri alınacak", isOn: $reimbursable)
                    if reimbursable { Toggle("Geri ödendi", isOn: $reimbursed) }
                }
                if DocumentScanner.isSupported {
                    Section {
                        Button("Fişi tara (tutarı okusun)", systemImage: "doc.text.viewfinder") { scanning = true }
                    }
                }
                AttachmentsSection(parentUID: uid, parentKind: "expense", title: "Fiş / fatura")
            }
            .keyboardDone()
            .navigationTitle(expense == nil ? "Yeni masraf" : "Masraf")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }.disabled((Money.parse(amount) ?? 0) <= 0)
                }
            }
            .fullScreenCover(isPresented: $scanning) {
                DocumentScanner { images in
                    scanning = false
                    Task { await readReceipt(images) }
                } onCancel: {
                    scanning = false
                }
                .ignoresSafeArea()
            }
            .onAppear(perform: load)
            .onDisappear {
                guard expense == nil, !saved else { return }
                let u = uid
                let orphans = (try? context.fetch(FetchDescriptor<TaskAttachment>(predicate: #Predicate { $0.parentUID == u }))) ?? []
                orphans.forEach { context.delete($0) }
                try? context.save()
            }
        }
    }

    private func load() {
        if let e = expense {
            uid = e.uid
            amount = Money.format(e.amountKurus, currency: "").trimmingCharacters(in: .whitespaces)
            category = e.category
            date = e.day.noonDate
            org = e.orgShortName ?? ""
            note = e.note
            reimbursable = e.isReimbursable
            reimbursed = e.reimbursed
        } else if let p = preset {
            category = p.category
            note = p.note
            org = p.org ?? ""
            date = p.day.noonDate
            reimbursable = p.org != nil
        }
    }

    private func readReceipt(_ images: [UIImage]) async {
        var text = ""
        for img in images {
            let t = await TextRecognizer.recognize(img, customWords: [])
            text += t + "\n"
            if let a = AttachmentFactory.image(img, parentUID: uid, parentKind: "expense", name: "Fiş") {
                a.ocrText = t
                context.insert(a)
            }
        }
        try? context.save()
        var found: [String] = []
        if let total = ReceiptParser.total(from: text) {
            amount = Money.format(total, currency: "").trimmingCharacters(in: .whitespaces)
            found.append("tutar \(Money.format(total))")
        }
        if let d = ReceiptParser.date(from: text) {
            date = d.noonDate
            found.append("tarih \(d.dotted)")
        }
        hint = found.isEmpty ? "Fişten tutar okunamadı, elle gir." : "Fişten okundu: \(found.joined(separator: ", ")). Kontrol et."
    }

    private func save() {
        let kurus = Money.parse(amount) ?? 0
        let e = expense ?? {
            let n = Expense(day: CivilDate(date: date), amount: kurus, category: category)
            n.uid = uid
            n.itemUID = preset?.itemUID
            context.insert(n)
            return n
        }()
        e.amountKurus = kurus
        e.categoryRaw = category.rawValue
        e.dayISO = CivilDate(date: date).iso
        e.orgShortName = org.isEmpty ? nil : org
        e.note = note
        e.isReimbursable = reimbursable
        e.reimbursed = reimbursable && reimbursed
        saved = true
        try? context.save()
        dismiss()
    }
}

struct DutyTripEditor: View {
    let trip: DutyTrip?
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\OrgEntry.createdAt)]) private var orgs: [OrgEntry]
    @State private var place = ""
    @State private var start = Date()
    @State private var end = Date()
    @State private var org = ""
    @State private var note = ""

    var body: some View {
        SimpleEditor(title: trip == nil ? "Yeni görevlendirme" : "Görevlendirme") {
            let s = CivilDate(date: start), e = max(CivilDate(date: start), CivilDate(date: end))
            let t = trip ?? {
                let n = DutyTrip(start: s, end: e, place: "")
                context.insert(n)
                return n
            }()
            t.place = place
            t.startISO = s.iso
            t.endISO = e.iso
            t.orgShortName = org.isEmpty ? nil : org
            t.note = note
            try? context.save()
        } content: {
            TextField("Yer (ör. Ankara)", text: $place)
            DatePicker("Başlangıç", selection: $start, displayedComponents: .date)
            DatePicker("Bitiş", selection: $end, in: start..., displayedComponents: .date)
            Picker("Kurum", selection: $org) {
                Text("Yok").tag("")
                ForEach(orgs) { Text($0.shortName).tag($0.shortName) }
            }
            TextField("Not", text: $note, axis: .vertical)
        }
        .onAppear {
            guard let t = trip else { return }
            place = t.place; start = t.start.noonDate; end = t.end.noonDate; org = t.orgShortName ?? ""; note = t.note
        }
    }
}
