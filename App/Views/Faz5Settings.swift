import SwiftUI
import SwiftData
import EventKit
import UserNotifications
import AjandaCore

/// Bildirimler, sabah özeti, akşam kapanışı, kaçırılan işler ve izin uyarıları.
struct NotificationSettingsView: View {
    @AppStorage(SettingsKey.notificationsOnDevice, store: AppGroup.defaults) private var onDevice = UIDevice.current.userInterfaceIdiom != .pad
    @AppStorage(SettingsKey.defaultReminder, store: AppGroup.defaults) private var defaultReminder = "15"
    @AppStorage(SettingsKey.snoozeShort, store: AppGroup.defaults) private var snoozeShort = 10
    @AppStorage(SettingsKey.snoozeLong, store: AppGroup.defaults) private var snoozeLong = 60
    @AppStorage(SettingsKey.untimedMinute, store: AppGroup.defaults) private var untimedMinute = 540
    @AppStorage(SettingsKey.morningEnabled, store: AppGroup.defaults) private var morningEnabled = true
    @AppStorage(SettingsKey.morningMinute, store: AppGroup.defaults) private var morningMinute = 480
    @AppStorage(SettingsKey.morningWorkdaysOnly, store: AppGroup.defaults) private var morningWorkdays = true
    @AppStorage(SettingsKey.eveningEnabled, store: AppGroup.defaults) private var eveningEnabled = true
    @AppStorage(SettingsKey.eveningMinute, store: AppGroup.defaults) private var eveningMinute = 1230
    @AppStorage(SettingsKey.carryMode, store: AppGroup.defaults) private var carryMode = CarryMode.ask.rawValue
    @AppStorage(SettingsKey.carryLookback, store: AppGroup.defaults) private var lookback = 7
    @AppStorage(SettingsKey.carrySkipNonWorkdays, store: AppGroup.defaults) private var skipNonWorkdays = true
    @AppStorage(SettingsKey.leaveRenewalReminder, store: AppGroup.defaults) private var renewal = true
    @AppStorage(SettingsKey.leaveBridgeReminder, store: AppGroup.defaults) private var bridge = true
    @AppStorage(SettingsKey.weeklyReviewEnabled, store: AppGroup.defaults) private var weeklyEnabled = true
    @AppStorage(SettingsKey.weeklyReviewWeekday, store: AppGroup.defaults) private var weeklyWeekday = 1
    @AppStorage(SettingsKey.weeklyReviewMinute, store: AppGroup.defaults) private var weeklyMinute = 1200
    @AppStorage(SettingsKey.personalReminderMinute, store: AppGroup.defaults) private var personalMinute = 540
    @AppStorage(SettingsKey.activityReportNotice, store: AppGroup.defaults) private var reportNotice = true
    @AppStorage(SettingsKey.hideNotificationTitles, store: AppGroup.defaults) private var hideTitles = false
    @State private var status: UNAuthorizationStatus = .notDetermined
    @State private var pendingCount = 0

    var body: some View {
        Form {
            Section {
                if status == .denied {
                    Label("Bildirim izni kapalı", systemImage: "bell.slash").foregroundStyle(.red)
                    Button("iOS Ayarları'nı aç") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                    }
                } else if status == .notDetermined {
                    Button("Bildirimlere izin ver", systemImage: "bell.badge") {
                        Task { await NotificationScheduler.requestAuthorization(); await refresh() }
                    }
                }
                Toggle("Bu cihazda bildirim", isOn: $onDevice)
                if pendingCount > 0 {
                    LabeledContent("Planlı bildirim", value: "\(pendingCount)")
                }
            } footer: {
                Text("iPhone ve iPad aynı anda ötmesin diye cihaz başına ayrı. Bu ayar iCloud'a eşitlenmez.")
            }

            Section("Hatırlatma") {
                Picker("Saatli görevde varsayılan", selection: $defaultReminder) {
                    Text("Yok").tag("")
                    Text("Zamanında").tag("0")
                    Text("5 dk önce").tag("5")
                    Text("15 dk önce").tag("15")
                    Text("30 dk önce").tag("30")
                    Text("1 saat önce").tag("60")
                    Text("1 saat ve 15 dk önce").tag("15,60")
                }
                DatePicker("Saatsiz görev saati", selection: minuteBinding($untimedMinute), displayedComponents: .hourAndMinute)
                Picker("Kısa erteleme", selection: $snoozeShort) {
                    ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) dk").tag($0) }
                }
                Picker("Uzun erteleme", selection: $snoozeLong) {
                    ForEach([30, 60, 120, 180], id: \.self) { Text(ReminderOffsets.duration($0)).tag($0) }
                }
            }

            Section {
                Toggle("Sabah özeti", isOn: $morningEnabled)
                if morningEnabled {
                    DatePicker("Saat", selection: minuteBinding($morningMinute), displayedComponents: .hourAndMinute)
                    Toggle("Yalnızca iş günleri", isOn: $morningWorkdays)
                }
                Toggle("Akşam kapanışı", isOn: $eveningEnabled)
                if eveningEnabled {
                    DatePicker("Saat", selection: minuteBinding($eveningMinute), displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Gün ritmi")
            } footer: {
                Text("Sabah: günün işleri, ilk toplantı, dünden kalanlar. Akşam: biten/açık işler ve yarının ilki; açıkları tek dokunuşla yarına taşırsın. Resmi tatilde sabah özeti yalnızca tatil mesajıdır.")
            }

            Section {
                Toggle("Haftalık değerlendirme", isOn: $weeklyEnabled)
                if weeklyEnabled {
                    Picker("Gün", selection: $weeklyWeekday) {
                        Text("Cuma").tag(6)
                        Text("Cumartesi").tag(7)
                        Text("Pazar").tag(1)
                        Text("Pazartesi").tag(2)
                    }
                    DatePicker("Saat", selection: minuteBinding($weeklyMinute), displayedComponents: .hourAndMinute)
                }
                DatePicker("Kişisel hatırlatma saati", selection: minuteBinding($personalMinute), displayedComponents: .hourAndMinute)
                Toggle("Ay sonu faaliyet raporu hatırlatması", isOn: $reportNotice)
                Toggle("Kilit ekranında görev adlarını gizle", isOn: $hideTitles)
            } header: {
                Text("Hafta ve kişisel")
            } footer: {
                Text("Haftalık değerlendirme o günün akşam kapanışının yerine gelir. Doğum günü, fatura ve araç hatırlatmaları kişisel saatte gelir.")
            }

            Section {
                Picker("Kaçırılan işler", selection: $carryMode) {
                    ForEach(CarryMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Stepper("Geriye \(lookback) gün bak", value: $lookback, in: 1...30)
                Toggle("Tatilde sonraki iş gününe taşı", isOn: $skipNonWorkdays)
            } header: {
                Text("Kaçırılan işler")
            } footer: {
                Text("Sor: Gün ekranında kart ve sabah bildiriminde düğme çıkar. Otomatik: ilk açılışta bugüne taşınır. Tekrarlayan işler taşınmaz.")
            }

            Section("İzin") {
                Toggle("Yenileme öncesi bakiye uyarısı", isOn: $renewal)
                Toggle("Köprü fırsatı bildirimi", isOn: $bridge)
            }
        }
        .environment(\.locale, Locale(identifier: "tr_TR"))
        .navigationTitle("Bildirimler")
        .task { await refresh() }
        .onDisappear {
            NotificationScheduler.registerCategories()
            NotificationScheduler.scheduleRebuild()
        }
    }

    private func refresh() async {
        status = await NotificationScheduler.authorizationStatus()
        pendingCount = await UNUserNotificationCenter.current().pendingNotificationRequests().count
    }

    private func minuteBinding(_ b: Binding<Int>) -> Binding<Date> {
        Binding { LocalMoment(day: .today(), minute: b.wrappedValue).date() } set: { b.wrappedValue = LocalMoment(date: $0).minute }
    }
}

/// Etiket listesi ve düzenleyici.
struct TagsSettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\TagEntry.order)]) private var tags: [TagEntry]
    @AppStorage(SettingsKey.orgAutoTag, store: AppGroup.defaults) private var orgAutoTag = true
    @State private var editing: TagEntry?
    @State private var adding = false

    var body: some View {
        Form {
            Section {
                ForEach(tags) { tag in
                    Button { editing = tag } label: {
                        Label(tag.name, systemImage: tag.symbol).foregroundStyle(Color(hex: tag.colorHex))
                    }
                }
                .onDelete { idx in idx.map { tags[$0] }.forEach { context.delete($0) } }
                .onMove { from, to in
                    var list = tags
                    list.move(fromOffsets: from, toOffset: to)
                    for (i, t) in list.enumerated() { t.order = i }
                }
                Button("Etiket ekle", systemImage: "plus") { adding = true }
            } footer: {
                Text("Hızlı eklemede #iş, #ev yazarak etiket verebilirsin. Ekranların üstündeki çiplerle filtrelenir.")
            }
            Section {
                Toggle("Kurum eşleşince İş etiketi", isOn: $orgAutoTag)
            } footer: {
                Text("Görev bir kurumla başlıyorsa (EGM, BOTAŞ…) ve etiket yazılmadıysa İş etiketi eklenir.")
            }
        }
        .navigationTitle("Etiketler")
        .toolbar { EditButton() }
        .sheet(item: $editing) { TagEditor(tag: $0, nextOrder: tags.count) }
        .sheet(isPresented: $adding) { TagEditor(tag: nil, nextOrder: tags.count) }
    }
}

struct TagEditor: View {
    let tag: TagEntry?
    let nextOrder: Int
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var color = Color.blue
    @State private var symbol = "tag"

    private let symbols = ["tag", "briefcase", "person", "house", "heart", "cart", "book", "car", "airplane",
                           "graduationcap", "wrench.and.screwdriver", "network", "phone", "star", "flag", "leaf"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ad", text: $name)
                ColorPicker("Renk", selection: $color, supportsOpacity: false)
                Section("Simge") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                        ForEach(symbols, id: \.self) { s in
                            Image(systemName: s)
                                .font(.title3)
                                .frame(width: 40, height: 40)
                                .background(symbol == s ? color.opacity(0.25) : .clear, in: Circle())
                                .foregroundStyle(symbol == s ? color : .secondary)
                                .onTapGesture { symbol = s }
                        }
                    }
                }
            }
            .navigationTitle(tag == nil ? "Yeni etiket" : "Etiket")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let tag { name = tag.name; color = Color(hex: tag.colorHex); symbol = tag.symbol }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        if let tag {
                            tag.name = n; tag.colorHex = color.hexString; tag.symbol = symbol
                        } else {
                            context.insert(TagEntry(name: n, colorHex: color.hexString, symbol: symbol, order: nextOrder))
                        }
                        AppGroup.reloadWidgets()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Tekrarlayan seriler.
struct SeriesListView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\RecurringSeries.title)]) private var series: [RecurringSeries]
    @State private var editing: RecurringSeries?

    var body: some View {
        Form {
            if series.isEmpty {
                Text("Henüz tekrarlayan iş yok. Hızlı eklemede \"her pazartesi rapor\" yaz ya da görev detayından tekrar ekle.")
                    .foregroundStyle(.secondary)
            }
            ForEach(series) { s in
                Button { editing = s } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(s.title).foregroundStyle(s.isActive ? .primary : .secondary)
                            if !s.isActive { Text("durduruldu").font(.caption).foregroundStyle(.orange) }
                        }
                        Text(s.rule.summary + (s.minuteOfDay.map { " · \($0.clockText)" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .onDelete { idx in
                for s in idx.map({ series[$0] }) {
                    SeriesEngine.removeFuture(s, context: context)
                    context.delete(s)
                }
                try? context.save()
                AppGroup.reloadWidgets()
                NotificationScheduler.scheduleRebuild()
            }
        }
        .navigationTitle("Tekrarlayan işler")
        .sheet(item: $editing) { SeriesEditor(series: $0) }
    }
}

/// Görünecek takvimler ve takvime yazma.
struct CalendarSettingsView: View {
    @AppStorage(SettingsKey.calendarWrite, store: AppGroup.defaults) private var write = false
    @AppStorage(SettingsKey.calendarWriteTarget, store: AppGroup.defaults) private var target = ""
    private let store = CalendarStore.shared

    var body: some View {
        Form {
            Section {
                ForEach(store.calendars, id: \.calendarIdentifier) { cal in
                    Toggle(isOn: Binding {
                        !store.hiddenIDs.contains(cal.calendarIdentifier)
                    } set: { on in
                        var h = store.hiddenIDs
                        if on { h.remove(cal.calendarIdentifier) } else { h.insert(cal.calendarIdentifier) }
                        store.hiddenIDs = h
                    }) {
                        Label {
                            Text(cal.title)
                        } icon: {
                            Circle().fill(Color(cgColor: cal.cgColor)).frame(width: 12, height: 12)
                        }
                    }
                }
            } header: {
                Text("Görünen takvimler")
            } footer: {
                Text("Ajan Türkiye tatillerini zaten gösteriyor; çift görünmesin diye iOS tatil takvimini kapatabilirsin.")
            }
            Section {
                Toggle("Saatli görevleri takvime de ekle", isOn: $write)
                if write {
                    Picker("Takvim", selection: $target) {
                        Text("Varsayılan").tag("")
                        ForEach(store.calendars.filter(\.allowsContentModifications), id: \.calendarIdentifier) {
                            Text($0.title).tag($0.calendarIdentifier)
                        }
                    }
                }
            } footer: {
                Text("Etkinliğe alarm eklenmez, hatırlatma Ajan'dan gelir. Etkinliği göreve çevirmek için Gün ekranında etkinliğe uzun bas.")
            }
        }
        .navigationTitle("Takvimler")
        .onDisappear {
            store.writeWidgetSnapshot()
            AppGroup.reloadWidgets()
            NotificationScheduler.scheduleRebuild()
        }
    }
}
