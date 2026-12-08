import SwiftUI
import SwiftData
import AjandaCore

@main
struct AjanApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(for: AjanSchema.models)
    }
}

/// Ekranlar arası paylaşılan gezinme durumu (seçili gün).
@Observable
final class Navigator {
    var selectedTab: AppTab = .day
    var selectedDay: CivilDate = .today()

    func open(_ day: CivilDate) {
        selectedDay = day
        selectedTab = .day
    }
}

enum AppTab: Hashable { case day, week, month, leave, settings }

struct RootView: View {
    @State private var nav = Navigator()
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.didSeedOrganizations) private var didSeed = false

    var body: some View {
        TabView(selection: $nav.selectedTab) {
            Tab("Gün", systemImage: "sun.max", value: AppTab.day) { DayScreen() }
            Tab("Hafta", systemImage: "calendar.day.timeline.left", value: AppTab.week) { WeekScreen() }
            Tab("Ay", systemImage: "calendar", value: AppTab.month) { MonthScreen() }
            Tab("İzin", systemImage: "beach.umbrella", value: AppTab.leave) { LeaveScreen() }
            Tab("Ayarlar", systemImage: "gearshape", value: AppTab.settings) { SettingsScreen() }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .environment(nav)
        .task { seedIfNeeded() }
    }

    private func seedIfNeeded() {
        guard !didSeed else { return }
        for (name, short, color) in AjanSchema.seedOrganizations {
            context.insert(OrgEntry(name: name, shortName: short, colorHex: color))
        }
        didSeed = true
    }
}
