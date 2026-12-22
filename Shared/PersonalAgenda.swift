import Foundation
import SwiftData
import AjandaCore

/// Özel gün türleri.
enum PersonalDateKind: String, CaseIterable, Identifiable {
    case birthday, anniversary, memorial, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .birthday: "Doğum günü"
        case .anniversary: "Yıldönümü"
        case .memorial: "Anma günü"
        case .other: "Diğer"
        }
    }
    var symbol: String {
        switch self {
        case .birthday: "gift"
        case .anniversary: "heart"
        case .memorial: "leaf"
        case .other: "star"
        }
    }
    var colorHex: String {
        switch self {
        case .birthday: "#D1335B"
        case .anniversary: "#E0457B"
        case .memorial: "#5C6B7A"
        case .other: "#7A5AF8"
        }
    }
}

/// Fatura türleri.
enum BillCategory: String, CaseIterable, Identifiable {
    case electric, water, gas, internet, phone, rent, dues, subscription, card, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .electric: "Elektrik"
        case .water: "Su"
        case .gas: "Doğalgaz"
        case .internet: "İnternet"
        case .phone: "Telefon"
        case .rent: "Kira"
        case .dues: "Aidat"
        case .subscription: "Abonelik"
        case .card: "Kredi kartı"
        case .other: "Diğer"
        }
    }
    var symbol: String {
        switch self {
        case .electric: "bolt"
        case .water: "drop"
        case .gas: "flame"
        case .internet: "wifi"
        case .phone: "phone"
        case .rent: "house"
        case .dues: "building.2"
        case .subscription: "play.rectangle"
        case .card: "creditcard"
        case .other: "doc.text"
        }
    }
    var isSubscription: Bool { self == .subscription }
}

/// Gün şeridinde görünen kayıt (doğum günü, fatura, araç tarihi, cihaz garantisi).
struct PersonalEvent: Hashable, Identifiable {
    enum Kind: String { case date, bill, vehicle, asset }

    var kind: Kind
    var refUID: String
    var day: CivilDate
    var title: String
    var symbol: String
    var colorHex: String
    var overdue = false
    var phone = ""
    var autoPay = false
    /// Yalnızca cihaz bitişlerinde: garanti mi bakım mı
    var assetExpiry: AssetExpiryKind?
    var id: String { "\(kind.rawValue)-\(refUID)\(assetExpiry?.rawValue ?? "")-\(day.iso)" }
}

enum PersonalAgenda {
    /// Gecikmiş fatura ve araç tarihleri için geriye bakılan gün
    static let overdueLookback = 45

    /// `from...through` aralığındaki kişisel kayıtlar. `today` aralıktaysa gecikenler de bugüne eklenir.
    static func events(from: CivilDate, through: CivilDate, context: ModelContext, calendar: WorkCalendar,
                       today: CivilDate = .today()) -> [PersonalEvent] {
        var out: [PersonalEvent] = []
        let showOverdue = from <= today && today <= through

        // Özel günler
        let dates = (try? context.fetch(FetchDescriptor<PersonalDate>())) ?? []
        for p in dates {
            let kind = PersonalDateKind(rawValue: p.kindRaw) ?? .other
            var y = from.year
            while y <= through.year {
                let occ = p.annual.occurrence(in: y)
                if occ >= from && occ <= through {
                    out.append(PersonalEvent(kind: .date, refUID: p.uid, day: occ, title: title(for: p, kind: kind, year: y),
                                             symbol: kind.symbol, colorHex: kind.colorHex, phone: p.contactPhone))
                }
                y += 1
            }
        }

        // Faturalar
        let bills = ((try? context.fetch(FetchDescriptor<Bill>())) ?? []).filter(\.isActive)
        let payments = (try? context.fetch(FetchDescriptor<BillPayment>())) ?? []
        let paid = Set(payments.filter { $0.paidISO != nil }.map { "\($0.billUID)|\($0.dueISO)" })
        let lookFrom = showOverdue ? min(from, today.adding(days: -overdueLookback)) : from
        for b in bills {
            let cat = BillCategory(rawValue: b.categoryRaw) ?? .other
            for due in b.rule.occurrences(start: b.start, from: lookFrom, through: through, calendar: calendar) {
                guard !paid.contains("\(b.uid)|\(due.iso)") else { continue }
                if due >= from {
                    out.append(PersonalEvent(kind: .bill, refUID: b.uid, day: due,
                                             title: b.isAutoPay ? "\(b.name) (otomatik ödeme)" : "\(b.name) son gün",
                                             symbol: cat.symbol, colorHex: "#E08A00", autoPay: b.isAutoPay))
                } else if showOverdue, due < today, !b.isAutoPay {
                    out.append(PersonalEvent(kind: .bill, refUID: b.uid, day: today,
                                             title: "\(b.name) gecikti (\(due.shortTurkish))",
                                             symbol: cat.symbol, colorHex: "#D1335B", overdue: true))
                }
            }
        }

        // Araç tarihleri
        let vehicles = Dictionary(((try? context.fetch(FetchDescriptor<Vehicle>())) ?? []).map { ($0.uid, $0) },
                                  uniquingKeysWith: { a, _ in a })
        let vdates = ((try? context.fetch(FetchDescriptor<VehicleDate>())) ?? []).filter { $0.doneISO == nil }
        for v in vdates {
            let name = vehicles[v.vehicleUID]?.name ?? "Araç"
            if v.due >= from && v.due <= through {
                out.append(PersonalEvent(kind: .vehicle, refUID: v.uid, day: v.due, title: "\(name) · \(v.kind.title)",
                                         symbol: v.kind.symbol, colorHex: "#2A9D8F"))
            } else if showOverdue, v.due < today, v.due >= today.adding(days: -overdueLookback) {
                out.append(PersonalEvent(kind: .vehicle, refUID: v.uid, day: today,
                                         title: "\(name) · \(v.kind.title) gecikti (\(v.due.shortTurkish))",
                                         symbol: v.kind.symbol, colorHex: "#D1335B", overdue: true))
            }
        }

        // Kurum cihaz ve devrelerinin garanti / bakım bitişleri
        for a in (try? context.fetch(FetchDescriptor<OrgAsset>())) ?? [] {
            for e in a.expiries where e.day >= from && e.day <= through {
                out.append(PersonalEvent(kind: .asset, refUID: a.uid, day: e.day,
                                         title: "\(a.orgShortName) · \(a.name) · \(e.kind.title) bitiyor",
                                         symbol: "shield.lefthalf.filled", colorHex: "#5C6B7A", assetExpiry: e.kind))
            }
        }
        return out.sorted { ($0.day, $0.overdue ? 0 : 1, $0.title) < ($1.day, $1.overdue ? 0 : 1, $1.title) }
    }

    static func title(for p: PersonalDate, kind: PersonalDateKind, year: Int) -> String {
        let years = p.annual.years(in: year)
        switch kind {
        case .birthday:
            if let n = years { return "\(p.name) \(n) yaşında" }
            return "\(p.name) doğum günü"
        case .anniversary:
            if let n = years, n > 0 { return "\(p.name) · \(n). yıl" }
            return "\(p.name) yıldönümü"
        case .memorial:
            return "\(p.name) anma günü"
        case .other:
            return p.name
        }
    }

    /// Sabah özetine eklenecek kısa metin.
    static func digestLine(_ list: [PersonalEvent]) -> String? {
        let shown = list.filter { !$0.autoPay }
        guard !shown.isEmpty else { return nil }
        return shown.prefix(3).map(\.title).joined(separator: ", ") + (shown.count > 3 ? " ve \(shown.count - 3) kayıt daha" : "")
    }
}
