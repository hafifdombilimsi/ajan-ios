import SwiftUI
import SwiftData
import AppIntents
import AjandaCore

@main
struct AjanApp: App {
    init() {
        SyncMonitor.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(AjanStore.shared)
    }
}

/// Ekranlar arası paylaşılan gezinme durumu.
@Observable
final class Navigator {
    var selectedTab: AppTab = .day
    var selectedDay: CivilDate = .today()
    /// Kontrol Merkezi / widget'tan gelince hızlı ekleme alanına odaklan
    var focusQuickAdd = false

    func open(_ day: CivilDate) {
        selectedDay = day
        selectedTab = .day
    }

    func handle(_ url: URL) {
        guard url.scheme == "ajan" else { return }
        switch url.host() {
        case "day":
            if let iso = url.pathComponents.last, let d = CivilDate(iso: iso) { open(d) }
        case "leave":
            selectedTab = .leave
        case "add":
            open(.today())
            focusQuickAdd = true
        default:
            break
        }
    }
}

enum AppTab: Hashable { case day, week, month, leave, summary }

struct RootView: View {
    @State private var nav = Navigator()
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(SettingsKey.didSeedOrganizations, store: AppGroup.defaults) private var didSeed = false

    var body: some View {
        TabView(selection: $nav.selectedTab) {
            Tab("Gün", systemImage: "sun.max", value: AppTab.day) { DayScreen() }
            Tab("Hafta", systemImage: "calendar.day.timeline.left", value: AppTab.week) { WeekScreen() }
            Tab("Ay", systemImage: "calendar", value: AppTab.month) { MonthScreen() }
            Tab("İzin", systemImage: "beach.umbrella", value: AppTab.leave) { LeaveScreen() }
            Tab("Özet", systemImage: "chart.bar.xaxis", value: AppTab.summary) { SummaryScreen() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .environment(nav)
        .task {
            seedIfNeeded()
            removeDuplicateOrganizations()
        }
        .onOpenURL { nav.handle($0) }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                if AppGroup.defaults.bool(forKey: SettingsKey.pendingQuickAdd) {
                    AppGroup.defaults.set(false, forKey: SettingsKey.pendingQuickAdd)
                    nav.open(.today())
                    nav.focusQuickAdd = true
                }
                // Gece yarısı geçtiyse "bugün" sayfası bugüne kaysın
                if nav.selectedDay == .today().adding(days: -1) { nav.selectedDay = .today() }
                removeDuplicateOrganizations()
            case .background:
                try? context.save()
                AppGroup.reloadWidgets()
            default:
                break
            }
        }
    }

    /// İki cihaz da başlangıç kurumlarını eklemişse iCloud birleşmesinden sonra çiftleri temizler.
    private func removeDuplicateOrganizations() {
        guard let orgs = try? context.fetch(FetchDescriptor<OrgEntry>(sortBy: [SortDescriptor(\.createdAt)])) else { return }
        var seen = Set<String>()
        for org in orgs {
            let key = TurkishText.fold(org.shortName)
            if seen.contains(key) { context.delete(org) } else { seen.insert(key) }
        }
    }

    private func seedIfNeeded() {
        guard !didSeed else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<OrgEntry>())) ?? 0
        if existing == 0 {
            for (name, short, color) in AjanSchema.seedOrganizations {
                context.insert(OrgEntry(name: name, shortName: short, colorHex: color))
            }
        }
        didSeed = true
    }
}

/// Siri ve Kısayollar uygulamasında hazır gelen komutlar.
struct AjanShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddTaskIntent(),
                    phrases: ["\(.applicationName)'a görev ekle", "\(.applicationName) ile görev ekle",
                              "\(.applicationName) görev ekle"],
                    shortTitle: "Görev ekle", systemImageName: "plus.circle")
        AppShortcut(intent: TodaySummaryIntent(),
                    phrases: ["\(.applicationName) bugün ne var", "\(.applicationName)'da bugün ne var"],
                    shortTitle: "Bugün ne var?", systemImageName: "list.bullet")
    }
}
