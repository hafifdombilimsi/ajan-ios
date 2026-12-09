import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import AjandaCore

struct SettingsScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\OrgEntry.shortName)]) private var orgs: [OrgEntry]
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""
    @AppStorage(SettingsKey.leaveOpeningBalance, store: AppGroup.defaults) private var openingBalance = 10.0
    @AppStorage(SettingsKey.leaveOpeningDate, store: AppGroup.defaults) private var openingDateISO = "2026-12-08"
    @AppStorage(SettingsKey.leaveAnnualDays, store: AppGroup.defaults) private var annualDays = 20.0
    @AppStorage(SettingsKey.calendarEnabled, store: AppGroup.defaults) private var calendarEnabled = false
    @AppStorage(SettingsKey.waterGoal, store: AppGroup.defaults) private var waterGoal = 7
    @Query(sort: [SortDescriptor(\Habit.order)]) private var habits: [Habit]
    @State private var editingHabit: Habit?
    @State private var addingHabit = false
    @State private var shared: SharedFile?
    @State private var importing = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss
    @State private var editingOrg: OrgEntry?
    private let sync = SyncMonitor.shared
    @State private var addingOrg = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(orgs) { org in
                        Button { editingOrg = org } label: {
                            HStack {
                                Circle().fill(Color(hex: org.colorHex)).frame(width: 12, height: 12)
                                Text(org.shortName).font(.headline)
                                if org.name != org.shortName {
                                    Text(org.name).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete { idx in idx.map { orgs[$0] }.forEach { context.delete($0) } }
                    Button("Kurum ekle", systemImage: "plus") { addingOrg = true }
                    NavigationLink { OrgsScreen() } label: {
                        Label("Kurum dosyaları: muhatap, adres, cihaz, not", systemImage: "building.2")
                    }
                } header: {
                    Text("Kurumlar")
                } footer: {
                    Text("Görev ilk kelimesi bir kurumun kısaltmasıyla başlarsa etiket ve renk otomatik gelir.")
                }

                Section {
                    NavigationLink { NotificationSettingsView() } label: {
                        Label("Bildirimler ve gün ritmi", systemImage: "bell.badge")
                    }
                    NavigationLink { TagsSettingsView() } label: { Label("Etiketler", systemImage: "tag") }
                    NavigationLink { SeriesListView() } label: { Label("Tekrarlayan işler", systemImage: "repeat") }
                    NavigationLink { TemplatesSettingsView() } label: { Label("Şablonlar", systemImage: "doc.on.doc") }
                    NavigationLink { OvertimeSettingsView() } label: { Label("Mesai ve telafi izni", systemImage: "clock.badge.checkmark") }
                    NavigationLink { WorkSettingsView() } label: { Label("İş kaydı, rapor ve masraf", systemImage: "doc.text") }
                    NavigationLink { PersonalScreen() } label: { Label("Kişisel: özel günler, faturalar, araç", systemImage: "person.crop.circle") }
                    NavigationLink { SecuritySettingsView() } label: { Label("Gizlilik ve \(AppLock.biometryName) kilidi", systemImage: "lock") }
                } header: {
                    Text("Planlama")
                }

                Section("Özel günler") {
                    ForEach(Holiday.Category.allCases) { cat in
                        Toggle(cat.title, isOn: categoryBinding(cat))
                    }
                }

                Section {
                    Stepper(value: $openingBalance, in: 0...200, step: 0.5) {
                        LabeledContent("Başlangıç bakiyesi", value: openingBalance.formatted(.number.precision(.fractionLength(0...1))) + " gün")
                    }
                    DatePicker("Bakiye tarihi", selection: openingDateBinding, displayedComponents: .date)
                    Stepper(value: $annualDays, in: 0...60) {
                        LabeledContent("Yıllık hak (5 Mart)", value: "\(Int(annualDays)) gün")
                    }
                } header: {
                    Text("İzin")
                } footer: {
                    Text("İzin her yıl 5 Mart'ta yenilenir, kullanılmayan izin devreder. Hafta sonu ve resmi tatiller düşülmez, arifeler yarım gün sayılır.")
                }

                Section {
                    ForEach(habits) { habit in
                        Button { editingHabit = habit } label: {
                            Label(habit.name, systemImage: habit.symbol)
                                .foregroundStyle(Color(hex: habit.colorHex))
                        }
                    }
                    .onDelete { idx in idx.map { habits[$0] }.forEach { context.delete($0) } }
                    .onMove { from, to in
                        var list = habits
                        list.move(fromOffsets: from, toOffset: to)
                        for (i, h) in list.enumerated() { h.order = i }
                    }
                    Button("Alışkanlık ekle", systemImage: "plus") { addingHabit = true }
                    Stepper(value: $waterGoal, in: 1...20) {
                        LabeledContent("Günlük su hedefi", value: "\(waterGoal) bardak")
                    }
                } header: {
                    Text("Günlük takip")
                } footer: {
                    Text("Alışkanlıklar Gün ekranında işaretlenir, Özet'te 30 günlük şerit olarak görünür.")
                }

                Section {
                    Toggle("iOS Takvim etkinliklerini göster", isOn: calendarBinding)
                    if calendarEnabled {
                        NavigationLink("Takvimler ve takvime yazma") { CalendarSettingsView() }
                    }
                } header: {
                    Text("Takvim")
                } footer: {
                    Text("Açıkken etkinlikler Gün ekranında saatli görevlerle tek akışta, Hafta ve Ay'da da görünür; sabah özetine ve widget'lara girer.")
                }

                Section {
                    LabeledContent("Hesap", value: sync.accountStatus)
                    if sync.inProgress {
                        LabeledContent("Durum") { ProgressView() }
                    } else if let date = sync.lastSuccess {
                        LabeledContent("Son eşitleme", value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let error = sync.lastError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Veriler iCloud hesabındaki özel alana eşitlenir; aynı Apple kimliğiyle açılan iPhone ve iPad'de görünür.")
                }

                Section {
                    Button("JSON yedeği dışa aktar", systemImage: "square.and.arrow.up") {
                        do { shared = SharedFile(url: try AjanBackup.export(context: context)) }
                        catch { message = "Yedek alınamadı: \(error.localizedDescription)" }
                    }
                    Button("Yedekten içe aktar", systemImage: "square.and.arrow.down") { importing = true }
                } header: {
                    Text("Yedek")
                } footer: {
                    Text("İçe aktarma mevcut verinin üstüne ekler, aynı kayıtları tekrar eklemez. Taranan sayfa görselleri ve ekler bu yedeğe dahil değildir.")
                }

                BackupSettingsSection()

                Section {
                    LabeledContent("Sürüm", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-")
                    LabeledContent("Build", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-")
                } footer: {
                    Text("Ajan · Görev: bugün.")
                }
            }
            .environment(\.locale, Locale(identifier: "tr_TR"))
            .navigationTitle("Ayarlar")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) { EditButton() }
            }
            .sheet(item: $editingOrg) { OrgEditor(org: $0) }
            .sheet(isPresented: $addingOrg) { OrgEditor(org: nil) }
            .sheet(item: $editingHabit) { HabitEditor(habit: $0, nextOrder: habits.count) }
            .sheet(isPresented: $addingHabit) { HabitEditor(habit: nil, nextOrder: habits.count) }
            .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    do {
                        let n = try AjanBackup.importFile(url, context: context)
                        message = "\(n) kayıt eklendi."
                    } catch {
                        message = "Yedek okunamadı: \(error.localizedDescription)"
                    }
                case .failure(let error):
                    message = error.localizedDescription
                }
            }
            .alert(message ?? "", isPresented: Binding { message != nil } set: { if !$0 { message = nil } }) {
                Button("Tamam", role: .cancel) {}
            }
        }
    }

    private func categoryBinding(_ cat: Holiday.Category) -> Binding<Bool> {
        Binding {
            !disabledCategories.split(separator: ",").contains(Substring(cat.rawValue))
        } set: { on in
            var set = Set(disabledCategories.split(separator: ",").map(String.init))
            if on { set.remove(cat.rawValue) } else { set.insert(cat.rawValue) }
            disabledCategories = set.sorted().joined(separator: ",")
        }
    }

    private var calendarBinding: Binding<Bool> {
        Binding {
            calendarEnabled
        } set: { on in
            if on {
                Task {
                    let granted = await CalendarStore.shared.requestAccess()
                    calendarEnabled = granted
                    if !granted { message = "Takvim izni verilmedi. Ayarlar > Gizlilik > Takvimler'den açabilirsin." }
                }
            } else {
                calendarEnabled = false
            }
        }
    }

    private var openingDateBinding: Binding<Date> {
        Binding {
            (CivilDate(iso: openingDateISO) ?? .today()).noonDate
        } set: {
            openingDateISO = CivilDate(date: $0).iso
        }
    }
}

struct OrgEditor: View {
    let org: OrgEntry?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var shortName = ""
    @State private var name = ""
    @State private var color = Color(hex: "#1E5AFF")

    var body: some View {
        NavigationStack {
            Form {
                TextField("Kısaltma (EGM)", text: $shortName)
                    .textInputAutocapitalization(.characters)
                TextField("Tam ad (isteğe bağlı)", text: $name)
                ColorPicker("Renk", selection: $color, supportsOpacity: false)
            }
            .keyboardDone()
            .navigationTitle(org == nil ? "Yeni kurum" : shortName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet", action: save)
                        .disabled(shortName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let org {
                    shortName = org.shortName
                    name = org.name
                    color = Color(hex: org.colorHex)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        let short = shortName.trimmingCharacters(in: .whitespaces)
        let full = name.trimmingCharacters(in: .whitespaces).isEmpty ? short : name
        if let org {
            org.shortName = short
            org.name = full
            org.colorHex = color.hexString
        } else {
            context.insert(OrgEntry(name: full, shortName: short, colorHex: color.hexString))
        }
        dismiss()
    }
}

struct HabitEditor: View {
    let habit: Habit?
    let nextOrder: Int
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var symbol = "star"
    @State private var color = Color(hex: "#2A9D8F")

    static let symbols = ["star", "figure.run", "book", "pills", "dumbbell", "bed.double", "leaf", "brain.head.profile",
                          "cup.and.saucer", "fork.knife", "figure.walk", "moon.stars", "pencil", "music.note", "heart",
                          "phone.down", "sun.max", "bicycle"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ad (Spor, Kitap...)", text: $name)
                ColorPicker("Renk", selection: $color, supportsOpacity: false)
                    .keyboardDone()
                Section("Simge") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 14) {
                        ForEach(Self.symbols, id: \.self) { s in
                            Image(systemName: s)
                                .font(.title3)
                                .frame(width: 40, height: 40)
                                .foregroundStyle(s == symbol ? Color.white : color)
                                .background(s == symbol ? color : Color.clear, in: .circle)
                                .onTapGesture { symbol = s }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .navigationTitle(habit == nil ? "Yeni alışkanlık" : name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let habit {
                    name = habit.name
                    symbol = habit.symbol
                    color = Color(hex: habit.colorHex)
                }
            }
        }
        .presentationDetents([.large])
    }

    private func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        if let habit {
            habit.name = n
            habit.symbol = symbol
            habit.colorHex = color.hexString
        } else {
            context.insert(Habit(name: n, symbol: symbol, colorHex: color.hexString, order: nextOrder))
        }
        AppGroup.reloadWidgets()
        dismiss()
    }
}

extension CivilDate {
    /// DatePicker için yerel öğlen (saat dilimi kaymasına karşı güvenli).
    var noonDate: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }
}
