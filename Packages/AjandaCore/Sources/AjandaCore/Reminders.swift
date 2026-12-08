import Foundation

/// Görev hatırlatma süreleri: "kaç dakika önce". 0 = zamanında.
public enum ReminderOffsets {
    /// Arayüzde hazır sunulan seçenekler.
    public static let presets: [Int] = [0, 5, 15, 30, 60, 120, 1440]

    /// "0,15,60" → [0, 15, 60] (sıralı, tekrarsız)
    public static func parse(_ raw: String) -> [Int] {
        Array(Set(raw.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            .filter { $0 >= 0 })).sorted()
    }

    public static func format(_ offsets: [Int]) -> String {
        Array(Set(offsets.filter { $0 >= 0 })).sorted().map(String.init).joined(separator: ",")
    }

    /// "Zamanında", "15 dk önce", "1 saat önce", "1 gün önce", "1 gün 2 saat önce"
    public static func title(_ minutes: Int) -> String {
        guard minutes > 0 else { return "Zamanında" }
        return duration(minutes) + " önce"
    }

    /// "15 dk", "1 saat", "2 gün", "1 gün 3 saat"
    public static func duration(_ minutes: Int) -> String {
        let d = minutes / 1440, h = (minutes % 1440) / 60, m = minutes % 60
        var parts: [String] = []
        if d > 0 { parts.append("\(d) gün") }
        if h > 0 { parts.append("\(h) saat") }
        if m > 0 { parts.append("\(m) dk") }
        return parts.isEmpty ? "0 dk" : parts.joined(separator: " ")
    }
}
