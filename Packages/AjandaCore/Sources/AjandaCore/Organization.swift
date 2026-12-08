import Foundation

/// Selim'in elle yönettiği kurum listesi (EGM, BOTAŞ, MEB...).
public struct Organization: Hashable, Codable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// Görev başlığında aranan kısaltma, örn. "EGM"
    public var shortName: String
    /// "#RRGGBB"
    public var colorHex: String

    public init(id: UUID = UUID(), name: String, shortName: String, colorHex: String) {
        self.id = id
        self.name = name
        self.shortName = shortName
        self.colorHex = colorHex
    }
}

public enum TurkishText {
    static let locale = Locale(identifier: "tr_TR")

    /// Türkçe kurallarına göre küçük harf (I→ı, İ→i) ve aksan duyarlı karşılaştırma için.
    public static func fold(_ s: String) -> String {
        s.lowercased(with: locale).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct OrganizationMatcher: Sendable {
    public var organizations: [Organization]

    public init(organizations: [Organization]) {
        self.organizations = organizations
    }

    /// Başlığın ilk kelimesi bir kurumun kısaltması veya adıyla eşleşirse o kurum.
    /// "EGM DWDM arıza" → EGM, "Ziraat HPE Cisco" → Ziraat.
    public func match(title: String) -> Organization? {
        guard let first = title.split(whereSeparator: { $0 == " " || $0 == "\t" }).first else { return nil }
        let key = TurkishText.fold(String(first))
        return organizations.first {
            TurkishText.fold($0.shortName) == key || TurkishText.fold($0.name) == key
        }
    }

    /// Yazarken öneri listesi: girilen ön eke uyan kurumlar.
    public func suggestions(prefix: String) -> [Organization] {
        let p = TurkishText.fold(prefix)
        guard !p.isEmpty else { return [] }
        return organizations.filter {
            TurkishText.fold($0.shortName).hasPrefix(p) || TurkishText.fold($0.name).hasPrefix(p)
        }
    }
}
