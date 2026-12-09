import SwiftUI
import SwiftData
import AjandaCore

struct LeaveScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\LeaveEntry.startISO, order: .reverse)]) private var leaves: [LeaveEntry]
    @Query private var worked: [WorkedWeekend]
    @AppStorage(SettingsKey.disabledHolidayCategories, store: AppGroup.defaults) private var disabledCategories = ""
    @AppStorage(SettingsKey.leaveOpeningBalance, store: AppGroup.defaults) private var openingBalance = 10.0
    @AppStorage(SettingsKey.leaveOpeningDate, store: AppGroup.defaults) private var openingDateISO = "2026-12-08"
    @AppStorage(SettingsKey.leaveAnnualDays, store: AppGroup.defaults) private var annualDays = 20.0
    @State private var showingAdd = false

    private var calculator: LeaveCalculator {
        LeaveCalculator(policy: LeavePolicy(annualDays: annualDays,
                                            openingBalance: openingBalance,
                                            openingDate: CivilDate(iso: openingDateISO) ?? .today()),
                        calendar: makeWorkCalendar(disabledCategories: disabledCategories, workedWeekends: worked))
    }

    var body: some View {
        NavigationStack {
            let summary = calculator.summary(on: .today(), records: leaves.filter { !$0.isDraft }.map(\.record))
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(summary.balance.formatted(.number.precision(.fractionLength(0...1))))
                                .font(.system(size: 56, weight: .bold, design: .rounded))
                                .contentTransition(.numericText())
                            Text("gün kaldı").font(.title3).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 16) {
                            stat("Kullanılan", summary.used)
                            stat("Planlanan", summary.planned)
                            stat("Planlar sonrası", summary.balanceAfterPlanned)
                        }
                        Label("\(summary.nextRenewal.day) \(summary.nextRenewal.monthName) \(String(summary.nextRenewal.year)): +\(Int(annualDays)) gün",
                              systemImage: "arrow.clockwise")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }

                OvertimeCard()

                BridgeSection(calculator: calculator, leaves: leaves, balance: summary.balanceAfterPlanned)

                Section("İzinler") {
                    if leaves.isEmpty {
                        Text("Henüz izin yok. Operasyon devam ediyor.").foregroundStyle(.secondary)
                    }
                    ForEach(leaves) { leave in
                        let record = leave.record
                        let charged = calculator.chargeableDays(record)
                        let off = calculator.totalDaysOff(record)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(leave.type.title + (leave.isDraft ? " · taslak" : "")).font(.headline)
                                    .foregroundStyle(leave.isDraft ? .secondary : .primary)
                                Spacer()
                                Text(record.type.consumesAnnualBalance
                                     ? "\(charged.formatted(.number.precision(.fractionLength(0...1)))) gün"
                                     : "bakiyeden düşmez")
                                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Text("\(leave.start.day) \(leave.start.monthName) – \(leave.end.day) \(leave.end.monthName) \(String(leave.end.year))")
                                .font(.subheadline)
                            if off > Int(charged.rounded(.up)) {
                                Text("\(charged.formatted(.number.precision(.fractionLength(0...1)))) gün izinle \(off) gün tatil")
                                    .font(.caption.weight(.semibold)).foregroundStyle(.green)
                            }
                            if !leave.note.isEmpty {
                                Text(leave.note).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { idx in idx.map { leaves[$0] }.forEach { context.delete($0) } }
                }
            }
            .navigationTitle("İzin")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { YearPlanScreen() } label: { Label("Yıl planı", systemImage: "calendar") }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("İzin ekle", systemImage: "plus") { showingAdd = true }
                }
            }
            .sheet(isPresented: $showingAdd) {
                AddLeaveSheet(calculator: calculator)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private func stat(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.formatted(.number.precision(.fractionLength(0...1)))).font(.headline.monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct AddLeaveSheet: View {
    let calculator: LeaveCalculator
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var start = Date()
    @State private var end = Date()
    @State private var type: LeaveType = .annual
    @State private var note = ""
    @State private var draft = false

    private var record: LeaveRecord {
        LeaveRecord(start: CivilDate(date: start), end: CivilDate(date: max(start, end)), type: type, note: note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Tür", selection: $type) {
                    ForEach(LeaveType.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                DatePicker("Başlangıç", selection: $start, displayedComponents: .date)
                DatePicker("Bitiş", selection: $end, in: start..., displayedComponents: .date)
                TextField("Not", text: $note)
                Toggle("Taslak (yalnızca yıl planında)", isOn: $draft)
                Section {
                    let charged = calculator.chargeableDays(record)
                    LabeledContent("Bakiyeden düşecek", value: type.consumesAnnualBalance
                                   ? "\(charged.formatted(.number.precision(.fractionLength(0...1)))) gün" : "—")
                    LabeledContent("Kesintisiz tatil", value: "\(calculator.totalDaysOff(record)) gün")
                } footer: {
                    if type == .compensatory {
                        Text("Telafi izni yıllık izinden düşmez, mesai kayıtlarından kazanılan bakiyeden düşer.")
                    } else if draft {
                        Text("Taslak izin bakiyeden düşmez; kesinleşince taslağı kaldır.")
                    }
                }
            }
            .keyboardDone()
            .environment(\.locale, Locale(identifier: "tr_TR"))
            .navigationTitle("İzin ekle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        let r = record
                        let l = LeaveEntry(start: r.start, end: r.end, type: r.type, note: r.note)
                        l.isDraft = draft
                        context.insert(l)
                        try? context.save()
                        AppGroup.reloadWidgets()
                        NotificationScheduler.scheduleRebuild()
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Köprü fırsatları: tatil ile hafta sonu arasındaki kısa iş günleri.
struct BridgeSection: View {
    let calculator: LeaveCalculator
    let leaves: [LeaveEntry]
    let balance: Double
    @Environment(\.modelContext) private var context
    @State private var showAll = false

    var body: some View {
        let records = leaves.map(\.record)
        let all = BridgeAdvisor(calendar: calculator.calendar).suggestions(from: .today(), days: 365)
            .filter { b in !records.contains { $0.start <= b.leaveEnd && $0.end >= b.leaveStart } }
        let best = bestPerHoliday(all)
        if !best.isEmpty {
            Section {
                ForEach(showAll ? best : Array(best.prefix(3))) { b in
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(b.holidayName + (b.isEstimated ? " (tahmini)" : "")).font(.headline)
                            Text(b.headline).font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                            Text("İzin: \(range(b.leaveStart, b.leaveEnd)) · Tatil: \(range(b.offStart, b.offEnd))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Planla") {
                            context.insert(LeaveEntry(start: b.leaveStart, end: b.leaveEnd, type: .annual,
                                                      note: "Köprü: \(b.holidayName)"))
                            try? context.save()
                            AppGroup.reloadWidgets()
                            NotificationScheduler.scheduleRebuild()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(b.cost > balance)
                    }
                }
                if best.count > 3 {
                    Button(showAll ? "Daha az göster" : "Tümünü göster (\(best.count))") { withAnimation { showAll.toggle() } }
                }
            } header: {
                Text("Köprü fırsatları")
            } footer: {
                Text("Önümüzdeki 12 ay. Planla'ya dokununca planlı izin olarak eklenir; bakiye hemen güncellenir. Fırsattan bir ay önce bildirim gelir.")
            }
        }
    }

    /// Aynı tatil için en verimli (gün başına en çok tatil) öneri.
    private func bestPerHoliday(_ list: [BridgeSuggestion]) -> [BridgeSuggestion] {
        var best: [String: BridgeSuggestion] = [:]
        for b in list {
            let key = "\(b.holidayName)-\(b.offStart.year)"
            if let old = best[key] {
                let a = Double(b.totalDays) / b.cost, o = Double(old.totalDays) / old.cost
                if a > o || (a == o && b.totalDays > old.totalDays) { best[key] = b }
            } else {
                best[key] = b
            }
        }
        return best.values.sorted { $0.leaveStart < $1.leaveStart }
    }

    private func range(_ a: CivilDate, _ b: CivilDate) -> String {
        a == b ? "\(a.shortTurkish) \(a.weekday.turkishName)" : "\(a.shortTurkish) – \(b.shortTurkish)"
    }
}
