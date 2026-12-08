import Foundation

/// Hızlı ekleme satırını görev başlıklarına çevirir.
///
/// - "KOM: Kars, Ardahan, Iğdır" → ["Kars KOM", "Ardahan KOM", "Iğdır KOM"]
/// - Birden çok satır → her satır ayrı görev
/// - Diğer her şey → tek görev
public enum QuickEntryParser {
    public static func titles(from input: String) -> [String] {
        input
            .split(whereSeparator: \.isNewline)
            .flatMap { parseLine(String($0)) }
    }

    static func parseLine(_ raw: String) -> [String] {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return [] }
        guard let colon = line.firstIndex(of: ":") else { return [line] }
        let suffix = line[..<colon].trimmingCharacters(in: .whitespaces)
        let items = line[line.index(after: colon)...]
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        // "Toplantı: 19:00" gibi saat içeren ya da tek öğeli satırlar bölünmez.
        guard !suffix.isEmpty, items.count >= 2, !suffix.contains(" ") || suffix.count <= 12 else {
            return [line]
        }
        return items.map { "\($0) \(suffix)" }
    }
}
