import SwiftUI
import SwiftData
import WidgetKit
import AjandaCore

@Observable
@MainActor
final class ShareDraft {
    var loaded = false
    var title = ""
    var detail = ""
    var date = Date()
    var hasTime = false
    var org = ""
    var waiting = false

    func load(_ text: String) {
        if let task = SharedTextParser.parse(text, today: .today()) {
            title = task.title
            detail = task.detail
            let day = task.day ?? .today()
            date = LocalMoment(day: day, minute: task.minuteOfDay ?? Prefs.untimedMinute).date()
            hasTime = task.minuteOfDay != nil
        }
        loaded = true
    }

    /// Görevi ortak depoya yazar. iCloud'a uygulama bir sonraki açılışta gönderir.
    func save() async throws {
        let context = AjanStore.shared.mainContext
        let moment = LocalMoment(date: date)
        let parsed = ParsedTask(title: title.trimmingCharacters(in: .whitespacesAndNewlines), day: moment.day,
                                minuteOfDay: hasTime ? moment.minute : nil)
        guard let item = AgendaOps.create([parsed], defaultDay: moment.day, context: context).first else { return }
        item.detail = detail
        if !org.isEmpty { item.orgShortName = org }
        if waiting { item.status = .waiting }
        try context.save()
        WidgetCenter.shared.reloadAllTimelines()
        await NotificationScheduler.addItem(item, context: context)
    }
}

struct ShareForm: View {
    @Bindable var draft: ShareDraft
    let onDone: () -> Void
    let onCancel: () -> Void
    @State private var orgs: [String] = []
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Görev", text: $draft.title, axis: .vertical).font(.headline)
                    TextField("Not", text: $draft.detail, axis: .vertical).lineLimit(2...8)
                }
                Section {
                    DatePicker("Gün", selection: $draft.date, displayedComponents: .date)
                    Toggle("Saat", isOn: $draft.hasTime)
                    if draft.hasTime {
                        DatePicker("Saat", selection: $draft.date, displayedComponents: .hourAndMinute)
                    }
                    Picker("Kurum", selection: $draft.org) {
                        Text("Otomatik").tag("")
                        ForEach(orgs, id: \.self) { Text($0).tag($0) }
                    }
                    Toggle("Cevap bekliyorum", isOn: $draft.waiting)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .environment(\.locale, Locale(identifier: "tr_TR"))
            .navigationTitle("Ajan'a ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç", action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ekle", action: save)
                        .disabled(!draft.loaded || saving || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .task {
                let list = try? AjanStore.shared.mainContext.fetch(FetchDescriptor<OrgEntry>(sortBy: [SortDescriptor(\.shortName)]))
                orgs = (list ?? []).map(\.shortName)
            }
        }
    }

    private func save() {
        saving = true
        Task {
            do {
                try await draft.save()
                onDone()
            } catch {
                self.error = "Görev kaydedilemedi: \(error.localizedDescription)"
                saving = false
            }
        }
    }
}
