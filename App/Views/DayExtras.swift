import SwiftUI
import SwiftData
import UIKit
import EventKit
import AjandaCore

// MARK: - Su takibi

struct WaterRow: View {
    @Binding var glasses: Int
    let goal: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<goal, id: \.self) { i in
                Button {
                    withAnimation(.snappy) { glasses = glasses == i + 1 ? i : i + 1 }
                } label: {
                    Image(systemName: i < glasses ? "cup.and.saucer.fill" : "cup.and.saucer")
                        .font(.title3)
                        .foregroundStyle(i < glasses ? Color.cyan : .secondary)
                        .symbolEffect(.bounce, value: glasses == i + 1)
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text("\(glasses)/\(goal)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Su: \(glasses) / \(goal) bardak")
        .accessibilityAdjustableAction { dir in
            glasses = max(0, min(goal, glasses + (dir == .increment ? 1 : -1)))
        }
    }
}

// MARK: - Alışkanlıklar

struct HabitRow: View {
    let habits: [Habit]
    let checks: [HabitCheck]
    let day: CivilDate
    @Environment(\.modelContext) private var context

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(habits) { habit in
                    let done = checks.contains { $0.habitUID == habit.uid }
                    Button {
                        if done {
                            for c in checks where c.habitUID == habit.uid { context.delete(c) }
                        } else {
                            context.insert(HabitCheck(habitUID: habit.uid, day: day))
                        }
                    } label: {
                        Label(habit.name, systemImage: habit.symbol)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color(hex: habit.colorHex).opacity(done ? 0.25 : 0.08), in: Capsule())
                            .foregroundStyle(done ? Color(hex: habit.colorHex) : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - iOS Takvim (salt okunur)

@Observable
@MainActor
final class CalendarStore {
    static let shared = CalendarStore()
    let store = EKEventStore()
    var authorized = EKEventStore.authorizationStatus(for: .event) == .fullAccess

    func requestAccess() async -> Bool {
        authorized = (try? await store.requestFullAccessToEvents()) ?? false
        return authorized
    }

    func events(on day: CivilDate) -> [EKEvent] {
        guard authorized else { return [] }
        let start = Calendar.current.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) ?? .now
        let end = start.addingTimeInterval(86_400)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
    }
}

struct CalendarEventsSection: View {
    let day: CivilDate
    private let store = CalendarStore.shared

    var body: some View {
        let events = store.events(on: day)
        if !events.isEmpty {
            Section("Takvim") {
                ForEach(events, id: \.eventIdentifier) { e in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(cgColor: e.calendar.cgColor))
                            .frame(width: 4, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.title ?? "Etkinlik")
                            Text(e.isAllDay ? "Tüm gün" : e.startDate.formatted(date: .omitted, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Taramalar

struct ScanThumbnailRow: View {
    let scan: PageScan

    var body: some View {
        HStack(spacing: 12) {
            if let data = scan.imageData, let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: 44, height: 58).clipShape(.rect(cornerRadius: 6))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Taranan sayfa").font(.subheadline.weight(.medium))
                Text(scan.ocrText.isEmpty ? "Metin bulunamadı" : scan.ocrText.replacingOccurrences(of: "\n", with: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}

/// Tarama sonucu: satırları seç, göreve dönüştür.
struct ScanReviewSheet: View {
    let scan: PageScan
    let day: CivilDate
    let orgs: [OrgEntry]
    let nextOrder: Int
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var lines: [String] = []
    @State private var selected: Set<Int> = []
    @State private var showImage = false

    var body: some View {
        NavigationStack {
            List {
                if let data = scan.imageData, let img = UIImage(data: data) {
                    Section {
                        Image(uiImage: img).resizable().scaledToFit()
                            .frame(maxHeight: showImage ? 600 : 160)
                            .clipShape(.rect(cornerRadius: 10))
                            .onTapGesture { withAnimation { showImage.toggle() } }
                    }
                }
                Section {
                    if lines.isEmpty {
                        Text("Okunabilir satır bulunamadı.").foregroundStyle(.secondary)
                    }
                    ForEach(lines.indices, id: \.self) { i in
                        HStack {
                            Image(systemName: selected.contains(i) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected.contains(i) ? Color.accentColor : .secondary)
                            TextField("Satır", text: $lines[i])
                        }
                        .contentShape(.rect)
                        .onTapGesture {
                            if selected.contains(i) { selected.remove(i) } else { selected.insert(i) }
                        }
                    }
                } header: {
                    Text("Görev adayları")
                } footer: {
                    Text("Yanlış okunan satırı düzeltebilirsin. Seçtiklerin \(day.day) \(day.monthName) gününe eklenir.")
                }
            }
            .navigationTitle("Tarama")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("\(selected.count) görev ekle", action: addSelected).disabled(selected.isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(selected.count == lines.count ? "Hiçbiri" : "Tümünü seç") {
                        selected = selected.count == lines.count ? [] : Set(lines.indices)
                    }
                }
            }
            .onAppear { lines = TextRecognizer.candidates(from: scan.ocrText) }
        }
    }

    private func addSelected() {
        let matcher = OrganizationMatcher(organizations: orgs.map(\.organization))
        for (n, i) in selected.sorted().enumerated() {
            let title = lines[i]
            context.insert(AgendaItem(title: title, day: day, minuteOfDay: QuickEntryParser.timeOfDay(in: title),
                                      orgShortName: matcher.match(title: title)?.shortName, order: nextOrder + n))
        }
        try? context.save()
        AppGroup.reloadWidgets()
        dismiss()
    }
}
