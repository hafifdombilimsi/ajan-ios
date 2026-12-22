import Foundation
import SwiftData
import AjandaCore

/// Yedek v4: Faz 6 ve Faz 7 kayıtları. Eski (v1-v3) yedeklerde bu bölüm yoktur.
extension AjanBackup {
    struct V4: Codable {
        struct Template: Codable {
            var uid, name, title, detail, stepsText, tagUIDs, reminderOffsets, contactName, contactPhone, address: String
            var orgShortName: String?
            var priority, order, useCount: Int
            var minuteOfDay: Int?
        }
        struct Overtime: Codable { var uid, dayISO, kindRaw, note: String; var minutes: Int }
        struct Attachment: Codable {
            var uid, parentUID, parentKindRaw, fileName, typeRaw, ocrText: String
            var data: Data?
            var thumbnail: Data?
        }
        struct Contact: Codable { var uid, orgShortName, name, role, phone, email, note: String; var order: Int }
        struct Site: Codable { var uid, orgShortName, name, address, note: String; var latitude, longitude: Double? }
        struct Asset: Codable {
            var uid, orgShortName, kindRaw, name, identifier, detail: String
            var siteUID: String?
            // Faz 8; eski yedeklerde yok
            var warrantyEndISO, maintenanceEndISO, expiryReminders: String?
        }
        struct Note: Codable { var uid, orgShortName, text: String; var isSecret: Bool }
        struct Log: Codable {
            var uid, itemUID, dayISO, summary, materials, assetUIDs: String
            var orgShortName, siteUID: String?
            var minutes: Int
        }
        struct ExpenseDTO: Codable {
            var uid, dayISO, categoryRaw, currency, note: String
            var amountKurus: Int
            var orgShortName, itemUID: String?
            var isReimbursable, reimbursed: Bool
        }
        struct Trip: Codable { var uid, startISO, endISO, place, note: String; var orgShortName: String? }
        struct DateDTO: Codable {
            var uid, kindRaw, name, contactPhone, note: String
            var month, day, remindDaysBefore: Int
            var year: Int?
        }
        struct BillDTO: Codable {
            var uid, name, categoryRaw, ruleJSON, startISO: String
            var amountKurus: Int?
            var isAutoPay, isActive: Bool
            var remindDaysBefore: Int
        }
        struct Payment: Codable { var uid, billUID, dueISO: String; var paidISO: String?; var amountKurus: Int? }
        struct VehicleDTO: Codable { var uid, name, plate, note: String }
        struct VDate: Codable { var uid, vehicleUID, kindRaw, dueISO, reminders, note: String; var doneISO: String? }

        var templates: [Template] = []
        var overtime: [Overtime] = []
        var attachments: [Attachment] = []
        var contacts: [Contact] = []
        var sites: [Site] = []
        var assets: [Asset] = []
        var notes: [Note] = []
        var logs: [Log] = []
        var expenses: [ExpenseDTO] = []
        var trips: [Trip] = []
        var dates: [DateDTO] = []
        var bills: [BillDTO] = []
        var payments: [Payment] = []
        var vehicles: [VehicleDTO] = []
        var vehicleDates: [VDate] = []

        @MainActor
        static func make(context: ModelContext, includeAttachments: Bool) throws -> V4 {
            var v = V4()
            v.templates = try context.fetch(FetchDescriptor<TaskTemplate>()).map {
                Template(uid: $0.uid, name: $0.name, title: $0.title, detail: $0.detail, stepsText: $0.stepsText,
                         tagUIDs: $0.tagUIDs, reminderOffsets: $0.reminderOffsets, contactName: $0.contactName,
                         contactPhone: $0.contactPhone, address: $0.address, orgShortName: $0.orgShortName,
                         priority: $0.priority, order: $0.order, useCount: $0.useCount, minuteOfDay: $0.minuteOfDay)
            }
            v.overtime = try context.fetch(FetchDescriptor<OvertimeEntry>()).map {
                Overtime(uid: $0.uid, dayISO: $0.dayISO, kindRaw: $0.kindRaw, note: $0.note, minutes: $0.minutes)
            }
            v.attachments = try context.fetch(FetchDescriptor<TaskAttachment>()).map {
                Attachment(uid: $0.uid, parentUID: $0.parentUID, parentKindRaw: $0.parentKindRaw, fileName: $0.fileName,
                           typeRaw: $0.typeRaw, ocrText: $0.ocrText,
                           data: includeAttachments ? $0.data : nil, thumbnail: includeAttachments ? $0.thumbnail : nil)
            }.filter { includeAttachments || !$0.ocrText.isEmpty }
            v.contacts = try context.fetch(FetchDescriptor<OrgContact>()).map {
                Contact(uid: $0.uid, orgShortName: $0.orgShortName, name: $0.name, role: $0.role, phone: $0.phone,
                        email: $0.email, note: $0.note, order: $0.order)
            }
            v.sites = try context.fetch(FetchDescriptor<OrgSite>()).map {
                Site(uid: $0.uid, orgShortName: $0.orgShortName, name: $0.name, address: $0.address, note: $0.note,
                     latitude: $0.latitude, longitude: $0.longitude)
            }
            v.assets = try context.fetch(FetchDescriptor<OrgAsset>()).map {
                Asset(uid: $0.uid, orgShortName: $0.orgShortName, kindRaw: $0.kindRaw, name: $0.name,
                      identifier: $0.identifier, detail: $0.detail, siteUID: $0.siteUID, warrantyEndISO: $0.warrantyEndISO,
                      maintenanceEndISO: $0.maintenanceEndISO, expiryReminders: $0.expiryReminders)
            }
            v.notes = try context.fetch(FetchDescriptor<OrgNote>()).map {
                Note(uid: $0.uid, orgShortName: $0.orgShortName, text: $0.text, isSecret: $0.isSecret)
            }
            v.logs = try context.fetch(FetchDescriptor<WorkLog>()).map {
                Log(uid: $0.uid, itemUID: $0.itemUID, dayISO: $0.dayISO, summary: $0.summary, materials: $0.materials,
                    assetUIDs: $0.assetUIDs, orgShortName: $0.orgShortName, siteUID: $0.siteUID, minutes: $0.minutes)
            }
            v.expenses = try context.fetch(FetchDescriptor<Expense>()).map {
                ExpenseDTO(uid: $0.uid, dayISO: $0.dayISO, categoryRaw: $0.categoryRaw, currency: $0.currency, note: $0.note,
                           amountKurus: $0.amountKurus, orgShortName: $0.orgShortName, itemUID: $0.itemUID,
                           isReimbursable: $0.isReimbursable, reimbursed: $0.reimbursed)
            }
            v.trips = try context.fetch(FetchDescriptor<DutyTrip>()).map {
                Trip(uid: $0.uid, startISO: $0.startISO, endISO: $0.endISO, place: $0.place, note: $0.note,
                     orgShortName: $0.orgShortName)
            }
            v.dates = try context.fetch(FetchDescriptor<PersonalDate>()).map {
                DateDTO(uid: $0.uid, kindRaw: $0.kindRaw, name: $0.name, contactPhone: $0.contactPhone, note: $0.note,
                        month: $0.month, day: $0.day, remindDaysBefore: $0.remindDaysBefore, year: $0.year)
            }
            v.bills = try context.fetch(FetchDescriptor<Bill>()).map {
                BillDTO(uid: $0.uid, name: $0.name, categoryRaw: $0.categoryRaw, ruleJSON: $0.ruleJSON, startISO: $0.startISO,
                        amountKurus: $0.amountKurus, isAutoPay: $0.isAutoPay, isActive: $0.isActive,
                        remindDaysBefore: $0.remindDaysBefore)
            }
            v.payments = try context.fetch(FetchDescriptor<BillPayment>()).map {
                Payment(uid: $0.uid, billUID: $0.billUID, dueISO: $0.dueISO, paidISO: $0.paidISO, amountKurus: $0.amountKurus)
            }
            v.vehicles = try context.fetch(FetchDescriptor<Vehicle>()).map {
                VehicleDTO(uid: $0.uid, name: $0.name, plate: $0.plate, note: $0.note)
            }
            v.vehicleDates = try context.fetch(FetchDescriptor<VehicleDate>()).map {
                VDate(uid: $0.uid, vehicleUID: $0.vehicleUID, kindRaw: $0.kindRaw, dueISO: $0.dueISO,
                      reminders: $0.reminders, note: $0.note, doneISO: $0.doneISO)
            }
            return v
        }

        /// Var olmayan (uid'si farklı) kayıtları ekler.
        @MainActor
        func restore(context: ModelContext) throws -> Int {
            var added = 0
            func uids<T: PersistentModel>(_ type: T.Type, _ key: (T) -> String) throws -> Set<String> {
                Set(try context.fetch(FetchDescriptor<T>()).map(key))
            }

            let t0 = try uids(TaskTemplate.self) { $0.uid }
            for t in templates where !t0.contains(t.uid) {
                let m = TaskTemplate(name: t.name, title: t.title, order: t.order)
                m.uid = t.uid; m.detail = t.detail; m.stepsText = t.stepsText; m.tagUIDs = t.tagUIDs
                m.reminderOffsets = t.reminderOffsets; m.contactName = t.contactName; m.contactPhone = t.contactPhone
                m.address = t.address; m.orgShortName = t.orgShortName; m.priority = t.priority
                m.useCount = t.useCount; m.minuteOfDay = t.minuteOfDay
                context.insert(m); added += 1
            }
            let t1 = try uids(OvertimeEntry.self) { $0.uid }
            for o in overtime where !t1.contains(o.uid) {
                guard let d = CivilDate(iso: o.dayISO) else { continue }
                let m = OvertimeEntry(day: d, minutes: o.minutes, kind: OvertimeKind(rawValue: o.kindRaw) ?? .weekday, note: o.note)
                m.uid = o.uid
                context.insert(m); added += 1
            }
            let t2 = try uids(TaskAttachment.self) { $0.uid }
            for a in attachments where !t2.contains(a.uid) && a.data != nil {
                let m = TaskAttachment(parentUID: a.parentUID, parentKind: a.parentKindRaw, fileName: a.fileName,
                                       type: a.typeRaw, data: a.data)
                m.uid = a.uid; m.thumbnail = a.thumbnail; m.ocrText = a.ocrText
                context.insert(m); added += 1
            }
            let t3 = try uids(OrgContact.self) { $0.uid }
            for c in contacts where !t3.contains(c.uid) {
                let m = OrgContact(org: c.orgShortName, name: c.name)
                m.uid = c.uid; m.role = c.role; m.phone = c.phone; m.email = c.email; m.note = c.note; m.order = c.order
                context.insert(m); added += 1
            }
            let t4 = try uids(OrgSite.self) { $0.uid }
            for s in sites where !t4.contains(s.uid) {
                let m = OrgSite(org: s.orgShortName, name: s.name)
                m.uid = s.uid; m.address = s.address; m.note = s.note; m.latitude = s.latitude; m.longitude = s.longitude
                context.insert(m); added += 1
            }
            let t5 = try uids(OrgAsset.self) { $0.uid }
            for a in assets where !t5.contains(a.uid) {
                let m = OrgAsset(org: a.orgShortName, name: a.name, kind: a.kindRaw)
                m.uid = a.uid; m.identifier = a.identifier; m.detail = a.detail; m.siteUID = a.siteUID
                m.warrantyEndISO = a.warrantyEndISO; m.maintenanceEndISO = a.maintenanceEndISO
                m.expiryReminders = a.expiryReminders ?? "30,7"
                context.insert(m); added += 1
            }
            let t6 = try uids(OrgNote.self) { $0.uid }
            for n in notes where !t6.contains(n.uid) {
                let m = OrgNote(org: n.orgShortName, text: n.text, isSecret: n.isSecret)
                m.uid = n.uid
                context.insert(m); added += 1
            }
            let t7 = try uids(WorkLog.self) { $0.uid }
            for l in logs where !t7.contains(l.uid) {
                let m = WorkLog(itemUID: l.itemUID, day: CivilDate(iso: l.dayISO) ?? .today(), org: l.orgShortName)
                m.uid = l.uid; m.summary = l.summary; m.materials = l.materials; m.assetUIDs = l.assetUIDs
                m.siteUID = l.siteUID; m.minutes = l.minutes
                context.insert(m); added += 1
            }
            let t8 = try uids(Expense.self) { $0.uid }
            for e in expenses where !t8.contains(e.uid) {
                let m = Expense(day: CivilDate(iso: e.dayISO) ?? .today(), amount: e.amountKurus,
                                category: ExpenseCategory(rawValue: e.categoryRaw) ?? .other)
                m.uid = e.uid; m.currency = e.currency; m.note = e.note; m.orgShortName = e.orgShortName
                m.itemUID = e.itemUID; m.isReimbursable = e.isReimbursable; m.reimbursed = e.reimbursed
                context.insert(m); added += 1
            }
            let t9 = try uids(DutyTrip.self) { $0.uid }
            for t in trips where !t9.contains(t.uid) {
                guard let s = CivilDate(iso: t.startISO), let e = CivilDate(iso: t.endISO) else { continue }
                let m = DutyTrip(start: s, end: e, place: t.place)
                m.uid = t.uid; m.note = t.note; m.orgShortName = t.orgShortName
                context.insert(m); added += 1
            }
            let t10 = try uids(PersonalDate.self) { $0.uid }
            for d in dates where !t10.contains(d.uid) {
                let m = PersonalDate(kind: d.kindRaw, name: d.name, month: d.month, day: d.day, year: d.year)
                m.uid = d.uid; m.contactPhone = d.contactPhone; m.note = d.note; m.remindDaysBefore = d.remindDaysBefore
                context.insert(m); added += 1
            }
            let t11 = try uids(Bill.self) { $0.uid }
            for b in bills where !t11.contains(b.uid) {
                let m = Bill(name: b.name, category: b.categoryRaw, rule: RecurrenceRule.decode(b.ruleJSON) ?? .monthly(day: 15),
                             start: CivilDate(iso: b.startISO) ?? .today())
                m.uid = b.uid; m.amountKurus = b.amountKurus; m.isAutoPay = b.isAutoPay; m.isActive = b.isActive
                m.remindDaysBefore = b.remindDaysBefore
                context.insert(m); added += 1
            }
            let t12 = try uids(BillPayment.self) { $0.uid }
            for p in payments where !t12.contains(p.uid) {
                let m = BillPayment(billUID: p.billUID, due: CivilDate(iso: p.dueISO) ?? .today())
                m.uid = p.uid; m.paidISO = p.paidISO; m.amountKurus = p.amountKurus
                context.insert(m); added += 1
            }
            let t13 = try uids(Vehicle.self) { $0.uid }
            for v in vehicles where !t13.contains(v.uid) {
                let m = Vehicle(name: v.name, plate: v.plate)
                m.uid = v.uid; m.note = v.note
                context.insert(m); added += 1
            }
            let t14 = try uids(VehicleDate.self) { $0.uid }
            for v in vehicleDates where !t14.contains(v.uid) {
                let m = VehicleDate(vehicleUID: v.vehicleUID, kind: VehicleDateKind(rawValue: v.kindRaw) ?? .other,
                                    due: CivilDate(iso: v.dueISO) ?? .today())
                m.uid = v.uid; m.reminders = v.reminders; m.note = v.note; m.doneISO = v.doneISO
                context.insert(m); added += 1
            }
            return added
        }
    }
}
