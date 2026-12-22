import SwiftUI
import SwiftData
import Contacts
import AjandaCore

// MARK: - Kişisel işlemler

@MainActor
enum PersonalOps {
    static func calendar(context: ModelContext) -> WorkCalendar {
        let worked = (try? context.fetch(FetchDescriptor<WorkedWeekend>())) ?? []
        let disabled = AppGroup.defaults.string(forKey: SettingsKey.disabledHolidayCategories) ?? ""
        return makeWorkCalendar(disabledCategories: disabled, workedWeekends: worked)
    }

    static func payment(billUID: String, due: CivilDate, context: ModelContext) -> BillPayment? {
        let iso = due.iso
        let d = FetchDescriptor<BillPayment>(predicate: #Predicate { $0.billUID == billUID && $0.dueISO == iso })
        return (try? context.fetch(d))?.first
    }

    /// Faturayı ödendi işaretler (ya da geri alır).
    static func setPaid(billUID: String, due: CivilDate, paid: Bool, amount: Int? = nil, context: ModelContext) {
        if let p = payment(billUID: billUID, due: due, context: context) {
            p.paidISO = paid ? CivilDate.today().iso : nil
            if let amount { p.amountKurus = amount }
        } else if paid {
            let p = BillPayment(billUID: billUID, due: due)
            p.paidISO = CivilDate.today().iso
            p.amountKurus = amount
            context.insert(p)
        }
        finish(context)
    }

    /// Araç tarihini yapıldı işaretler, sıradakini oluşturur.
    @discardableResult
    static func markDone(_ v: VehicleDate, on day: CivilDate = .today(), context: ModelContext) -> VehicleDate? {
        v.doneISO = day.iso
        var created: VehicleDate?
        if let next = VehicleSchedule.next(kind: v.kind, done: day, previousDue: v.due, calendar: calendar(context: context)) {
            let n = VehicleDate(vehicleUID: v.vehicleUID, kind: v.kind, due: next)
            n.reminders = v.reminders
            context.insert(n)
            created = n
        }
        finish(context)
        return created
    }

    static func finish(_ context: ModelContext) {
        try? context.save()
        AppGroup.reloadWidgets()
        NotificationScheduler.scheduleRebuild()
    }

    /// Rehberdeki doğum günlerini içe aktarır. Eklenen kayıt sayısını döner.
    static func importBirthdays(context: ModelContext) async -> Int? {
        let store = CNContactStore()
        guard (try? await store.requestAccess(for: .contacts)) == true else { return nil }
        let found: [(String, DateComponents, String)] = await Task.detached {
            let keys = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactBirthdayKey, CNContactPhoneNumbersKey] as [CNKeyDescriptor]
            let req = CNContactFetchRequest(keysToFetch: keys)
            var out: [(String, DateComponents, String)] = []
            try? CNContactStore().enumerateContacts(with: req) { c, _ in
                guard let b = c.birthday, b.month != nil, b.day != nil else { return }
                let name = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                guard !name.isEmpty else { return }
                out.append((name, b, c.phoneNumbers.first?.value.stringValue ?? ""))
            }
            return out
        }.value
        let existing = (try? context.fetch(FetchDescriptor<PersonalDate>())) ?? []
        let keys = Set(existing.map { "\($0.name.lowercased())|\($0.month)|\($0.day)" })
        var added = 0
        for (name, b, phone) in found {
            guard let m = b.month, let d = b.day, !keys.contains("\(name.lowercased())|\(m)|\(d)") else { continue }
            let p = PersonalDate(kind: PersonalDateKind.birthday.rawValue, name: name, month: m, day: d, year: b.year)
            p.contactPhone = phone
            context.insert(p)
            added += 1
        }
        finish(context)
        return added
    }
}

// MARK: - Gün ekranı şeridi

/// Gün sayfasının üstünde doğum günü, fatura ve araç kayıtları.
struct PersonalStrip: View {
    let day: CivilDate
    @Environment(\.modelContext) private var context
    @Query private var dates: [PersonalDate]
    @Query private var bills: [Bill]
    @Query private var payments: [BillPayment]
    @Query private var vdates: [VehicleDate]
    @AppStorage(SettingsKey.personalStrip, store: AppGroup.defaults) private var enabled = true

    var body: some View {
        // @Query'ler değişince yeniden hesaplanır
        let _ = (dates.count, bills.count, payments.count, vdates.count)
        let events = enabled ? PersonalAgenda.events(from: day, through: day, context: context,
                                                     calendar: PersonalOps.calendar(context: context)) : []
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(events) { e in
                    PersonalEventRow(event: e)
                }
            }
            .padding(10)
            .background(.thinMaterial, in: .rect(cornerRadius: 14))
        }
    }
}

struct PersonalEventRow: View {
    let event: PersonalEvent
    @Environment(\.modelContext) private var context

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: event.symbol).foregroundStyle(Color(hex: event.colorHex)).frame(width: 22)
            Text(event.title).font(.subheadline).lineLimit(2)
            Spacer(minLength: 4)
            switch event.kind {
            case .date:
                if !event.phone.isEmpty { ContactButtons(phone: event.phone) }
            case .bill:
                if !event.autoPay {
                    Button("Ödendi") { payBill() }.buttonStyle(.bordered).controlSize(.small)
                }
            case .vehicle:
                Button("Yapıldı") { doneVehicle() }.buttonStyle(.bordered).controlSize(.small)
            case .asset:
                EmptyView()
            }
        }
    }

    private func payBill() {
        // Gecikmişse asıl vadeyi bul
        let uid = event.refUID
        guard let bill = (try? context.fetch(FetchDescriptor<Bill>(predicate: #Predicate { $0.uid == uid })))?.first else { return }
        let cal = PersonalOps.calendar(context: context)
        let from = event.overdue ? event.day.adding(days: -PersonalAgenda.overdueLookback) : event.day
        let dues = bill.rule.occurrences(start: bill.start, from: from, through: event.day, calendar: cal)
        let due = dues.first { PersonalOps.payment(billUID: uid, due: $0, context: context)?.paidISO == nil } ?? event.day
        PersonalOps.setPaid(billUID: uid, due: due, paid: true, amount: bill.amountKurus, context: context)
    }

    private func doneVehicle() {
        let uid = event.refUID
        if let v = (try? context.fetch(FetchDescriptor<VehicleDate>(predicate: #Predicate { $0.uid == uid })))?.first {
            PersonalOps.markDone(v, context: context)
        }
    }
}

// MARK: - Kişisel ekranı

struct PersonalScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\PersonalDate.month), SortDescriptor(\PersonalDate.day)]) private var dates: [PersonalDate]
    @Query(sort: [SortDescriptor(\Bill.name)]) private var bills: [Bill]
    @Query private var payments: [BillPayment]
    @Query(sort: [SortDescriptor(\Vehicle.name)]) private var vehicles: [Vehicle]
    @Query private var vdates: [VehicleDate]
    @State private var editingDate: PersonalDate?
    @State private var addingDate = false
    @State private var editingBill: Bill?
    @State private var addingBill = false
    @State private var addingVehicle = false
    @State private var message: String?

    var body: some View {
        let _ = (payments.count, vdates.count)
        let today = CivilDate.today()
        let upcoming = PersonalAgenda.events(from: today, through: today.adding(days: 30), context: context,
                                             calendar: PersonalOps.calendar(context: context))
        List {
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            Section("Önümüzdeki 30 gün") {
                if upcoming.isEmpty {
                    Text("Yaklaşan kayıt yok.").foregroundStyle(.secondary)
                }
                ForEach(upcoming) { e in
                    VStack(alignment: .leading, spacing: 2) {
                        PersonalEventRow(event: e)
                        Text(e.day == today ? "Bugün" : "\(e.day.shortTurkish) \(e.day.weekday.turkishName) · \(today.days(to: e.day)) gün sonra")
                            .font(.caption).foregroundStyle(.secondary).padding(.leading, 30)
                    }
                }
            }

            Section {
                ForEach(dates) { p in
                    Button { editingDate = p } label: {
                        HStack {
                            let kind = PersonalDateKind(rawValue: p.kindRaw) ?? .other
                            Image(systemName: kind.symbol).foregroundStyle(Color(hex: kind.colorHex)).frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).foregroundStyle(.primary)
                                Text(dateLine(p, kind)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { idx in idx.map { dates[$0] }.forEach { context.delete($0) }; PersonalOps.finish(context) }
            } header: {
                HStack {
                    Text("Özel günler")
                    Spacer()
                    Menu("Ekle", systemImage: "plus") {
                        Button("Yeni özel gün", systemImage: "gift") { addingDate = true }
                        Button("Rehberden doğum günlerini al", systemImage: "person.crop.circle") { importContacts() }
                    }
                    .font(.caption).textCase(nil)
                }
            }

            Section {
                ForEach(bills) { b in
                    NavigationLink { BillDetailView(bill: b) } label: { BillRow(bill: b) }
                }
                .onDelete { idx in
                    idx.map { bills[$0] }.forEach { b in
                        payments.filter { $0.billUID == b.uid }.forEach { context.delete($0) }
                        context.delete(b)
                    }
                    PersonalOps.finish(context)
                }
            } header: {
                HStack {
                    Text("Faturalar ve abonelikler")
                    Spacer()
                    Button("Ekle", systemImage: "plus") { addingBill = true }.font(.caption).textCase(nil)
                }
            } footer: {
                let monthly = bills.filter { $0.isActive && $0.rule.kind == .monthlyDay }.compactMap(\.amountKurus).reduce(0, +)
                if monthly > 0 { Text("Aylık sabit giderler: \(Money.format(monthly))") }
            }

            Section {
                ForEach(vehicles) { v in
                    NavigationLink { VehicleView(vehicle: v) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(v.name)
                            let next = vdates.filter { $0.vehicleUID == v.uid && $0.doneISO == nil }.min { $0.dueISO < $1.dueISO }
                            Text([v.plate, next.map { "\($0.kind.title): \($0.due.shortTurkish)" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in
                    idx.map { vehicles[$0] }.forEach { v in
                        vdates.filter { $0.vehicleUID == v.uid }.forEach { context.delete($0) }
                        context.delete(v)
                    }
                    PersonalOps.finish(context)
                }
            } header: {
                HStack {
                    Text("Araçlar")
                    Spacer()
                    Button("Ekle", systemImage: "plus") { addingVehicle = true }.font(.caption).textCase(nil)
                }
            }
        }
        .navigationTitle("Kişisel")
        .sheet(item: $editingDate) { PersonalDateEditor(entry: $0) }
        .sheet(isPresented: $addingDate) { PersonalDateEditor(entry: nil) }
        .sheet(item: $editingBill) { BillEditor(bill: $0) }
        .sheet(isPresented: $addingBill) { BillEditor(bill: nil) }
        .sheet(isPresented: $addingVehicle) { VehicleEditor(vehicle: nil) }
    }

    private func dateLine(_ p: PersonalDate, _ kind: PersonalDateKind) -> String {
        let d = CivilDate(2000, p.month, p.day)
        var parts = ["\(p.day) \(d.monthName)", kind.title]
        if let y = p.year { parts.append("\(y)") }
        if p.remindDaysBefore > 0 { parts.append("\(p.remindDaysBefore) gün önce hatırlat") }
        return parts.joined(separator: " · ")
    }

    private func importContacts() {
        Task {
            if let n = await PersonalOps.importBirthdays(context: context) {
                message = n == 0 ? "Rehberde yeni doğum günü bulunamadı." : "\(n) doğum günü eklendi."
            } else {
                message = "Rehbere erişim izni yok. Ayarlar > Ajan > Kişiler'den açabilirsin."
            }
        }
    }
}

struct PersonalDateEditor: View {
    let entry: PersonalDate?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var kind = PersonalDateKind.birthday
    @State private var name = ""
    @State private var date = Date()
    @State private var knowsYear = false
    @State private var phone = ""
    @State private var remind = 0
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Tür", selection: $kind) {
                    ForEach(PersonalDateKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                TextField(kind == .birthday ? "Kimin doğum günü?" : "Ad", text: $name)
                DatePicker("Tarih", selection: $date, displayedComponents: .date)
                Toggle("Yılı biliyorum", isOn: $knowsYear)
                Section {
                    TextField("Telefon", text: $phone).keyboardType(.phonePad)
                    Button("Rehberden seç", systemImage: "person.crop.circle.badge.plus") {
                        ContactPickerPresenter.present { c in
                            if name.isEmpty { name = c.name }
                            phone = c.phones.first ?? phone
                            if let b = c.birthday, let m = b.month, let d = b.day {
                                date = CivilDate(b.year ?? 2000, m, d).noonDate
                                knowsYear = b.year != nil
                            }
                        }
                    }
                } footer: {
                    Text("Telefon varsa o gün tek dokunuşla arayabilir ya da mesaj atabilirsin.")
                }
                Picker("Hatırlat", selection: $remind) {
                    Text("Aynı gün").tag(0)
                    Text("1 gün önce").tag(1)
                    Text("3 gün önce").tag(3)
                    Text("1 hafta önce").tag(7)
                }
                TextField("Not (hediye fikri vb.)", text: $note, axis: .vertical)
            }
            .keyboardDone()
            .navigationTitle(entry == nil ? "Yeni özel gün" : "Özel gün")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard let e = entry else { return }
                kind = PersonalDateKind(rawValue: e.kindRaw) ?? .other
                name = e.name
                date = CivilDate(e.year ?? 2000, e.month, e.day).noonDate
                knowsYear = e.year != nil
                phone = e.contactPhone
                remind = e.remindDaysBefore
                note = e.note
            }
        }
    }

    private func save() {
        let d = CivilDate(date: date)
        let e = entry ?? {
            let n = PersonalDate(kind: kind.rawValue, name: "", month: d.month, day: d.day, year: nil)
            context.insert(n)
            return n
        }()
        e.kindRaw = kind.rawValue
        e.name = name.trimmingCharacters(in: .whitespaces)
        e.month = d.month
        e.day = d.day
        e.year = knowsYear ? d.year : nil
        e.contactPhone = phone
        e.remindDaysBefore = remind
        e.note = note
        PersonalOps.finish(context)
        dismiss()
    }
}

// MARK: - Faturalar

struct BillRow: View {
    let bill: Bill
    @Environment(\.modelContext) private var context

    var body: some View {
        let cat = BillCategory(rawValue: bill.categoryRaw) ?? .other
        let today = CivilDate.today()
        let next = bill.rule.occurrences(start: bill.start, from: today, through: today.adding(days: 400),
                                         calendar: PersonalOps.calendar(context: context)).first
        HStack {
            Image(systemName: cat.symbol).foregroundStyle(.orange).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(bill.name).foregroundStyle(bill.isActive ? .primary : .secondary)
                Text([bill.rule.summary, next.map { "sıradaki \($0.shortTurkish)" }, bill.isAutoPay ? "otomatik ödeme" : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let a = bill.amountKurus { Text(Money.format(a)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
        }
    }
}

struct BillDetailView: View {
    let bill: Bill
    @Environment(\.modelContext) private var context
    @Query private var payments: [BillPayment]
    @State private var editing = false

    init(bill: Bill) {
        self.bill = bill
        let uid = bill.uid
        _payments = Query(filter: #Predicate<BillPayment> { $0.billUID == uid }, sort: [SortDescriptor(\.dueISO, order: .reverse)])
    }

    var body: some View {
        let today = CivilDate.today()
        let cal = PersonalOps.calendar(context: context)
        let dues = bill.rule.occurrences(start: bill.start, from: today.adding(days: -90), through: today.adding(days: 60), calendar: cal)
        let paid = Set(payments.filter { $0.paidISO != nil }.map(\.dueISO))
        List {
            Section {
                BillRow(bill: bill)
            }
            Section("Son ödemeler") {
                ForEach(dues.reversed(), id: \.self) { due in
                    let isPaid = paid.contains(due.iso)
                    Button {
                        PersonalOps.setPaid(billUID: bill.uid, due: due, paid: !isPaid, amount: bill.amountKurus, context: context)
                    } label: {
                        HStack {
                            Image(systemName: isPaid ? "checkmark.circle.fill" : (due < today ? "exclamationmark.circle" : "circle"))
                                .foregroundStyle(isPaid ? .green : (due < today && !bill.isAutoPay ? .red : .secondary))
                            Text("\(due.shortTurkish) \(due.weekday.turkishName)").foregroundStyle(.primary)
                            Spacer()
                            if isPaid, let p = payments.first(where: { $0.dueISO == due.iso }), let iso = p.paidISO,
                               let d = CivilDate(iso: iso) {
                                Text("ödendi \(d.shortTurkish)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(bill.name)
        .toolbar { Button("Düzenle") { editing = true } }
        .sheet(isPresented: $editing) { BillEditor(bill: bill) }
    }
}

struct BillEditor: View {
    let bill: Bill?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var category = BillCategory.electric
    @State private var rule = RecurrenceRule.monthly(day: CivilDate.today().day)
    @State private var start = Date()
    @State private var amount = ""
    @State private var autoPay = false
    @State private var remind = 2
    @State private var active = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ad (ör. Elektrik, Netflix)", text: $name)
                    Picker("Tür", selection: $category) {
                        ForEach(BillCategory.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                    }
                    TextField("Tutar (isteğe bağlı)", text: $amount).keyboardType(.decimalPad)
                    DatePicker("İlk son ödeme günü", selection: $start, displayedComponents: .date)
                }
                RecurrenceEditor(rule: $rule, start: CivilDate(date: start))
                Section {
                    Toggle("Otomatik ödeme talimatı var", isOn: $autoPay)
                    Picker("Hatırlat", selection: $remind) {
                        Text("Aynı gün").tag(0)
                        Text("1 gün önce").tag(1)
                        Text("2 gün önce").tag(2)
                        Text("3 gün önce").tag(3)
                        Text("1 hafta önce").tag(7)
                    }
                    if bill != nil { Toggle("Etkin", isOn: $active) }
                } footer: {
                    Text(autoPay ? "Otomatik ödemede yalnızca bilgi olarak gösterilir, gecikti uyarısı verilmez."
                         : "Ödemeyi gün ekranındaki “Ödendi” ile işaretleyebilirsin.")
                }
            }
            .keyboardDone()
            .navigationTitle(bill == nil ? "Yeni fatura" : "Fatura")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard let b = bill else { return }
                name = b.name
                category = BillCategory(rawValue: b.categoryRaw) ?? .other
                rule = b.rule
                start = b.start.noonDate
                amount = b.amountKurus.map { Money.format($0, currency: "") }?.trimmingCharacters(in: .whitespaces) ?? ""
                autoPay = b.isAutoPay
                remind = b.remindDaysBefore
                active = b.isActive
            }
        }
    }

    private func save() {
        let s = CivilDate(date: start)
        let b = bill ?? {
            let n = Bill(name: "", category: category.rawValue, rule: rule, start: s)
            context.insert(n)
            return n
        }()
        b.name = name.trimmingCharacters(in: .whitespaces)
        b.categoryRaw = category.rawValue
        b.ruleJSON = rule.encoded()
        b.startISO = s.iso
        b.amountKurus = Money.parse(amount)
        b.isAutoPay = autoPay
        b.remindDaysBefore = remind
        b.isActive = active
        PersonalOps.finish(context)
        dismiss()
    }
}

// MARK: - Araçlar

struct VehicleView: View {
    let vehicle: Vehicle
    @Environment(\.modelContext) private var context
    @Query private var dates: [VehicleDate]
    @Query private var expenses: [Expense]
    @State private var editing = false
    @State private var addingDate = false
    @State private var editingDate: VehicleDate?
    @State private var expenseFor: VehicleDate?

    init(vehicle: Vehicle) {
        self.vehicle = vehicle
        let uid = vehicle.uid
        _dates = Query(filter: #Predicate<VehicleDate> { $0.vehicleUID == uid }, sort: [SortDescriptor(\.dueISO)])
        _expenses = Query(filter: #Predicate<Expense> { $0.categoryRaw == "vehicle" || $0.categoryRaw == "fuel" },
                          sort: [SortDescriptor(\.dayISO, order: .reverse)])
    }

    var body: some View {
        let open = dates.filter { $0.doneISO == nil }
        let done = dates.filter { $0.doneISO != nil }.sorted { ($0.doneISO ?? "") > ($1.doneISO ?? "") }
        let today = CivilDate.today()
        List {
            Section {
                if open.isEmpty { Text("Takip edilen tarih yok.").foregroundStyle(.secondary) }
                ForEach(open) { v in
                    HStack {
                        Button { editingDate = v } label: {
                            HStack {
                                Image(systemName: v.kind.symbol).foregroundStyle(v.due < today ? .red : .teal).frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(v.kind.title).foregroundStyle(.primary)
                                    Text(v.due < today ? "\(v.due.longTurkish) · \(v.due.days(to: today)) gün geçti"
                                         : "\(v.due.longTurkish) · \(today.days(to: v.due)) gün kaldı")
                                        .font(.caption).foregroundStyle(v.due < today ? .red : .secondary)
                                }
                            }
                        }
                        Spacer()
                        Button("Yapıldı") {
                            PersonalOps.markDone(v, context: context)
                            expenseFor = v
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    }
                }
                .onDelete { idx in idx.map { open[$0] }.forEach { context.delete($0) }; PersonalOps.finish(context) }
            } header: {
                HStack {
                    Text("Yaklaşan")
                    Spacer()
                    Button("Ekle", systemImage: "plus") { addingDate = true }.font(.caption).textCase(nil)
                }
            } footer: {
                Text("“Yapıldı” deyince bir sonraki tarih kendiliğinden oluşur (muayene 2 yıl, sigorta/kasko 1 yıl, MTV Ocak/Temmuz).")
            }
            if !done.isEmpty {
                Section("Geçmiş") {
                    ForEach(done.prefix(20)) { v in
                        LabeledContent(v.kind.title, value: CivilDate(iso: v.doneISO ?? "")?.shortTurkish ?? "")
                    }
                }
            }
            if !expenses.isEmpty {
                Section("Araç ve yakıt masrafları") {
                    ForEach(expenses.prefix(15)) { e in
                        LabeledContent("\(e.day.shortTurkish) · \(e.category.title)\(e.note.isEmpty ? "" : " · \(e.note)")",
                                       value: Money.format(e.amountKurus))
                    }
                }
            }
        }
        .navigationTitle(vehicle.name)
        .toolbar { Button("Düzenle") { editing = true } }
        .sheet(isPresented: $editing) { VehicleEditor(vehicle: vehicle) }
        .sheet(isPresented: $addingDate) { VehicleDateEditor(vehicleUID: vehicle.uid, entry: nil) }
        .sheet(item: $editingDate) { VehicleDateEditor(vehicleUID: vehicle.uid, entry: $0) }
        .confirmationDialog("Masraf eklensin mi?", isPresented: Binding { expenseFor != nil } set: { if !$0 { expenseFor = nil } },
                            titleVisibility: .visible) {
            Button("Masraf ekle") {
                expensePreset = ExpensePreset(note: expenseFor.map { "\(vehicle.name) · \($0.kind.title)" } ?? vehicle.name,
                                              category: .vehicle)
                expenseFor = nil
            }
            Button("Gerek yok", role: .cancel) { expenseFor = nil }
        }
        .sheet(item: $expensePreset) { ExpenseEditor(expense: nil, preset: $0) }
    }

    @State private var expensePreset: ExpensePreset?
}

struct VehicleEditor: View {
    let vehicle: Vehicle?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var plate = ""
    @State private var note = ""
    @State private var inspection: Date?
    @State private var insurance: Date?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ad (ör. Arabam)", text: $name)
                TextField("Plaka", text: $plate).textInputAutocapitalization(.characters)
                TextField("Not", text: $note, axis: .vertical)
                if vehicle == nil {
                    Section {
                        optionalDate("Muayene tarihi", $inspection)
                        optionalDate("Trafik sigortası bitişi", $insurance)
                    } footer: {
                        Text("MTV tarihleri (Ocak ve Temmuz sonu) kendiliğinden eklenir.")
                    }
                }
            }
            .keyboardDone()
            .navigationTitle(vehicle == nil ? "Yeni araç" : "Araç")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard let v = vehicle else { return }
                name = v.name
                plate = v.plate
                note = v.note
            }
        }
    }

    @ViewBuilder
    private func optionalDate(_ title: String, _ value: Binding<Date?>) -> some View {
        if let d = value.wrappedValue {
            HStack {
                DatePicker(title, selection: Binding { d } set: { value.wrappedValue = $0 }, displayedComponents: .date)
                Button { value.wrappedValue = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        } else {
            Button("\(title) ekle", systemImage: "calendar.badge.plus") { value.wrappedValue = Date() }
        }
    }

    private func save() {
        let v = vehicle ?? {
            let n = Vehicle(name: "", plate: "")
            context.insert(n)
            return n
        }()
        v.name = name.trimmingCharacters(in: .whitespaces)
        v.plate = plate.uppercased()
        v.note = note
        if vehicle == nil {
            let cal = PersonalOps.calendar(context: context)
            func add(_ kind: VehicleDateKind, _ due: CivilDate) {
                let d = VehicleDate(vehicleUID: v.uid, kind: kind, due: due)
                d.reminders = kind.defaultReminders.map(String.init).joined(separator: ",")
                context.insert(d)
            }
            if let i = inspection { add(.inspection, CivilDate(date: i)) }
            if let i = insurance { add(.trafficInsurance, CivilDate(date: i)) }
            add(.mtv, VehicleSchedule.mtvDue(after: .today(), calendar: cal))
        }
        PersonalOps.finish(context)
        dismiss()
    }
}

struct VehicleDateEditor: View {
    let vehicleUID: String
    let entry: VehicleDate?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var kind = VehicleDateKind.inspection
    @State private var due = Date()
    @State private var reminders: Set<Int> = [30, 7]
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Picker("Tür", selection: $kind) {
                    ForEach(VehicleDateKind.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                DatePicker("Son tarih", selection: $due, displayedComponents: .date)
                Section("Hatırlat") {
                    ForEach([30, 14, 7, 1], id: \.self) { d in
                        Toggle("\(d) gün önce", isOn: Binding { reminders.contains(d) } set: { on in
                            if on { reminders.insert(d) } else { reminders.remove(d) }
                        })
                    }
                }
                TextField("Not", text: $note, axis: .vertical)
            }
            .keyboardDone()
            .navigationTitle(entry == nil ? "Yeni tarih" : kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Kaydet") { save() } }
            }
            .onChange(of: kind) { _, k in if entry == nil { reminders = Set(k.defaultReminders) } }
            .onAppear {
                guard let e = entry else { return }
                kind = e.kind
                due = e.due.noonDate
                reminders = Set(e.reminderDays)
                note = e.note
            }
        }
    }

    private func save() {
        let e = entry ?? {
            let n = VehicleDate(vehicleUID: vehicleUID, kind: kind, due: CivilDate(date: due))
            context.insert(n)
            return n
        }()
        e.kindRaw = kind.rawValue
        e.dueISO = CivilDate(date: due).iso
        e.reminders = reminders.sorted(by: >).map(String.init).joined(separator: ",")
        e.note = note
        PersonalOps.finish(context)
        dismiss()
    }
}
