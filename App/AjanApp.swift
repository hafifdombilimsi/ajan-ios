import SwiftUI
import AjandaCore

@main
struct AjanApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Faz 0 iskeleti: Liquid Glass sekme çubuğu ve boş ekranlar.
/// Gerçek ekranlar Faz 1'de gelecek.
struct RootView: View {
    var body: some View {
        TabView {
            Tab("Bugün", systemImage: "sun.max") { TodayView() }
            Tab("Hafta", systemImage: "calendar.day.timeline.left") { PlaceholderView(title: "Hafta") }
            Tab("Ay", systemImage: "calendar") { PlaceholderView(title: "Ay") }
            Tab("İzin", systemImage: "beach.umbrella") { PlaceholderView(title: "İzin") }
            Tab(role: .search) { PlaceholderView(title: "Ara") }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}

struct TodayView: View {
    private let today = CivilDate.today()
    private let calendar = WorkCalendar()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(today.longTurkish).font(.title3.weight(.semibold))
                        HStack {
                            Text("Hafta \(today.isoWeek)").foregroundStyle(.secondary)
                            DayBadge(type: calendar.dayType(of: today))
                        }
                    }
                }
                Section("Görevler") {
                    ContentUnavailableView("Bugün görev yok",
                                           systemImage: "checkmark.seal",
                                           description: Text("Ajan izinde."))
                }
                Section("Yaklaşan özel günler") {
                    ForEach(calendar.holidays.upcoming(after: today, limit: 3)) { h in
                        LabeledContent(h.name, value: "\(today.days(to: h.date)) gün")
                    }
                }
            }
            .navigationTitle("Bugün")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Görev ekle", systemImage: "plus") {}
                }
            }
        }
    }
}

struct PlaceholderView: View {
    let title: String
    var body: some View {
        NavigationStack {
            ContentUnavailableView(title, systemImage: "hammer", description: Text("Faz 1'de geliyor"))
                .navigationTitle(title)
        }
    }
}
