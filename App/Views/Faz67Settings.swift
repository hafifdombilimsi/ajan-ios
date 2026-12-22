import SwiftUI
import SwiftData
import AjandaCore

/// Face ID kilidi, bildirim gizliliği, Spotlight.
struct SecuritySettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.lockEnabled, store: AppGroup.defaults) private var lockEnabled = false
    @AppStorage(SettingsKey.lockGraceMinutes, store: AppGroup.defaults) private var grace = 5
    @AppStorage(SettingsKey.hideNotificationTitles, store: AppGroup.defaults) private var hideTitles = false
    @AppStorage(SettingsKey.spotlightEnabled, store: AppGroup.defaults) private var spotlight = true

    var body: some View {
        Form {
            Section {
                Toggle("\(AppLock.biometryName) ile kilitle", isOn: lockBinding)
                if lockEnabled {
                    Picker("Kilitlenme", selection: $grace) {
                        Text("Hemen").tag(0)
                        Text("1 dakika sonra").tag(1)
                        Text("5 dakika sonra").tag(5)
                        Text("15 dakika sonra").tag(15)
                        Text("1 saat sonra").tag(60)
                    }
                }
            } header: {
                Text("Uygulama kilidi")
            } footer: {
                Text("Açıkken uygulama arka plana geçince seçtiğin süreden sonra kilitlenir. Widget'lar ve bildirimler çalışmaya devam eder.")
            }
            Section {
                Toggle("Kilit ekranında görev adlarını gizle", isOn: $hideTitles)
            } footer: {
                Text("Bildirimlerde görev adı yerine “Bir hatırlatman var” yazar.")
            }
            Section {
                Toggle("Spotlight'ta göster", isOn: spotlightBinding)
            } footer: {
                Text("Görevler ve kurum muhatapları iPhone aramasında çıkar. Gizli notlar hiçbir zaman eklenmez.")
            }
        }
        .navigationTitle("Gizlilik ve kilit")
    }

    private var lockBinding: Binding<Bool> {
        Binding { lockEnabled } set: { on in
            Task {
                // Açarken de kapatırken de kimlik doğrula
                if await AppLock.authenticate(reason: on ? "Kilidi açmak için" : "Kilidi kapatmak için") {
                    lockEnabled = on
                }
            }
        }
    }

    private var spotlightBinding: Binding<Bool> {
        Binding { spotlight } set: { on in
            spotlight = on
            if on { SpotlightIndexer.reindex(context: context) } else { SpotlightIndexer.removeAll() }
        }
    }
}

/// Otomatik yedek ayarları.
struct BackupSettingsSection: View {
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.autoBackupEnabled, store: AppGroup.defaults) private var auto = true
    @AppStorage(SettingsKey.autoBackupAttachments, store: AppGroup.defaults) private var attachments = false
    @State private var lastDate = AutoBackup.lastDate
    @State private var working = false
    @State private var result: String?

    var body: some View {
        Section {
            Toggle("Haftalık otomatik yedek", isOn: $auto)
            if auto { Toggle("Ekleri de yedekle", isOn: $attachments) }
            if let lastDate {
                LabeledContent("Son yedek", value: lastDate.formatted(date: .abbreviated, time: .shortened))
            }
            Button {
                working = true
                Task {
                    let place = await AutoBackup.backupNow(context: context)
                    working = false
                    lastDate = AutoBackup.lastDate
                    result = place.map { "Yedeklendi: \($0)" } ?? "Yedek alınamadı."
                }
            } label: {
                HStack {
                    Label("Şimdi yedekle", systemImage: "externaldrive.badge.icloud")
                    if working { Spacer(); ProgressView() }
                }
            }
            .disabled(working)
            if let result { Text(result).font(.caption).foregroundStyle(.secondary) }
        } header: {
            Text("Otomatik yedek")
        } footer: {
            Text("Yedekler iCloud Drive > Ajan > Yedekler klasörüne yazılır, son 8 yedek tutulur. iCloud Drive kapalıysa telefondaki Dosyalar > Ajan klasörüne yazılır.")
        }
    }
}

/// İş kaydı, rapor ve masraf ayarları.
struct WorkSettingsView: View {
    @AppStorage(SettingsKey.profileName, store: AppGroup.defaults) private var name = ""
    @AppStorage(SettingsKey.profileTitle, store: AppGroup.defaults) private var title = ""
    @AppStorage(SettingsKey.workLogPrompt, store: AppGroup.defaults) private var prompt = WorkLogPrompt.orgOnly.rawValue
    @AppStorage(SettingsKey.perDiemDaily, store: AppGroup.defaults) private var perDiem = 0
    @AppStorage(SettingsKey.activityReportNotice, store: AppGroup.defaults) private var notice = true
    @AppStorage(SettingsKey.personalStrip, store: AppGroup.defaults) private var personalStrip = true
    @State private var perDiemText = ""

    var body: some View {
        Form {
            Section {
                TextField("Ad soyad", text: $name).textContentType(.name)
                TextField("Unvan", text: $title).textContentType(.jobTitle)
            } header: {
                Text("Rapor başlığı")
            } footer: {
                Text("PDF raporların üstünde görünür.")
            }
            Section {
                Picker("Görev bitince iş kaydı", selection: $prompt) {
                    ForEach(WorkLogPrompt.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                }
                Toggle("Ay sonu rapor hatırlatması", isOn: $notice)
            } header: {
                Text("İş kaydı")
            } footer: {
                Text("İş kaydı: ne yapıldı, ne kadar sürdü, malzeme ve fotoğraf. Faaliyet raporu bunlardan oluşur.")
            }
            Section {
                TextField("Günlük harcırah (₺)", text: $perDiemText)
                    .keyboardType(.decimalPad)
                    .onChange(of: perDiemText) { _, v in perDiem = Money.parse(v) ?? 0 }
            } header: {
                Text("Masraf")
            } footer: {
                Text("Görevlendirme günleri bu tutarla çarpılır.")
            }
            Section {
                Toggle("Gün ekranında kişisel kayıtlar", isOn: $personalStrip)
            } footer: {
                Text("Doğum günü, fatura, araç tarihleri ve cihaz garanti/bakım bitişleri o günün üstünde görünür.")
            }
        }
        .keyboardDone()
        .navigationTitle("İş ve raporlar")
        .onAppear { if perDiem > 0 { perDiemText = Money.format(perDiem, currency: "").trimmingCharacters(in: .whitespaces) } }
    }
}

/// Özet ekranındaki araçlar kartı.
struct ToolsSection: View {
    @State private var reviewing = false

    var body: some View {
        Section("Araçlar") {
            Button { reviewing = true } label: { Label("Haftayı gözden geçir", systemImage: "calendar.badge.checkmark") }
            NavigationLink { ActivityReportView() } label: { Label("Faaliyet raporu", systemImage: "doc.text.magnifyingglass") }
            NavigationLink { ExpensesScreen() } label: { Label("Masraflar ve harcırah", systemImage: "turkishlirasign.circle") }
            NavigationLink { OvertimeListView() } label: { Label("Mesai kayıtları", systemImage: "clock.badge.checkmark") }
            NavigationLink { YearPlanScreen() } label: { Label("Yıllık izin planı", systemImage: "calendar") }
            NavigationLink { PersonalScreen() } label: { Label("Kişisel: özel günler, faturalar, araç", systemImage: "person.crop.circle") }
            NavigationLink { OrgsScreen() } label: { Label("Kurum dosyaları", systemImage: "building.2") }
        }
        .sheet(isPresented: $reviewing) { WeeklyReviewSheet() }
    }
}
