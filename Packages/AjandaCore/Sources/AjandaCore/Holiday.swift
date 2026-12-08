import Foundation

public struct Holiday: Hashable, Codable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        /// Tam gün resmi tatil (çalışılmaz, izinden düşmez)
        case fullDay
        /// Öğleden sonra tatil (arife, 28 Ekim)
        case halfDay
        /// Tatil olmayan gün (kandil, anma günü vb.)
        case observance
    }

    /// Ayarlardan ayrı ayrı açılıp kapatılabilen kategoriler.
    public enum Category: String, Codable, Sendable, CaseIterable {
        case national       // Resmi ve milli bayramlar
        case religiousHoliday // Ramazan ve Kurban Bayramı
        case religiousDay   // Kandiller, Kadir Gecesi, Hicri yılbaşı, Aşure...
        case special        // Anma ve özel günler (10 Kasım, Anneler Günü...)

        public var title: String {
            switch self {
            case .national: "Resmi ve milli bayramlar"
            case .religiousHoliday: "Dini bayramlar"
            case .religiousDay: "Dini günler ve kandiller"
            case .special: "Anma ve özel günler"
            }
        }
    }

    public let date: CivilDate
    public let name: String
    public let kind: Kind
    public let category: Category
    /// Diyanet verisi yoksa hesapla bulunan tahmini tarih.
    public var isEstimated: Bool = false

    public var id: String { "\(date.iso)-\(name)" }

    public init(date: CivilDate, name: String, kind: Kind, category: Category, isEstimated: Bool = false) {
        self.date = date
        self.name = name
        self.kind = kind
        self.category = category
        self.isEstimated = isEstimated
    }

    enum CodingKeys: String, CodingKey { case date, name, kind, category, isEstimated }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = try c.decode(CivilDate.self, forKey: .date)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decode(Kind.self, forKey: .kind)
        category = try c.decode(Category.self, forKey: .category)
        isEstimated = try c.decodeIfPresent(Bool.self, forKey: .isEstimated) ?? false
    }
}

/// holidays-tr.json biçimi.
public struct HolidayDataset: Codable, Sendable {
    public var version: Int
    public var source: String
    /// Dosyanın kapsadığı yıllar; bu yıllar dışında dini günler tahmin edilir.
    public var coveredYears: [Int]
    public var holidays: [Holiday]

    public static func bundled() -> HolidayDataset {
        guard let url = Bundle.module.url(forResource: "holidays-tr", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let set = try? JSONDecoder().decode(HolidayDataset.self, from: data) else {
            return HolidayDataset(version: 0, source: "", coveredYears: [], holidays: [])
        }
        return set
    }
}
