import SwiftUI
import SwiftData
import AjandaCore

struct SettingsScreen: View {
    @Environment(\.modelContext) private var context
    @Query(sort: [SortDescriptor(\OrgEntry.shortName)]) private var orgs: [OrgEntry]
    @AppStorage(SettingsKey.disabledHolidayCategories) private var disabledCategories = ""
    @AppStorage(SettingsKey.leaveOpeningBalance) private var openingBalance = 10.0
    @AppStorage(SettingsKey.leaveOpeningDate) private var openingDateISO = "2026-12-08"
    @AppStorage(SettingsKey.leaveAnnualDays) private var annualDays = 20.0
    @State private var editingOrg: OrgEntry?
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
                } header: {
                    Text("Kurumlar")
                } footer: {
                    Text("Görev ilk kelimesi bir kurumun kısaltmasıyla başlarsa etiket ve renk otomatik gelir.")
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
                    LabeledContent("Sürüm", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-")
                    LabeledContent("Build", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-")
                } footer: {
                    Text("Ajan · Görev: bugün.")
                }
            }
            .environment(\.locale, Locale(identifier: "tr_TR"))
            .navigationTitle("Ayarlar")
            .sheet(item: $editingOrg) { OrgEditor(org: $0) }
            .sheet(isPresented: $addingOrg) { OrgEditor(org: nil) }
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

extension CivilDate {
    /// DatePicker için yerel öğlen (saat dilimi kaymasına karşı güvenli).
    var noonDate: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }
}
