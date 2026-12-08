import Foundation

/// Resmi tatil ile hafta sonu arasında kalan kısa iş günlerini bulur:
/// "Cuma 1 gün izinle 4 gün tatil".
public struct BridgeSuggestion: Hashable, Sendable, Identifiable {
    public var leaveStart: CivilDate
    public var leaveEnd: CivilDate
    /// Bakiyeden düşecek gün (yarım günler 0,5)
    public var cost: Double
    public var offStart: CivilDate
    public var offEnd: CivilDate
    public var holidayName: String
    public var isEstimated: Bool

    public var totalDays: Int { offStart.days(to: offEnd) + 1 }
    public var id: String { "\(leaveStart.iso)-\(leaveEnd.iso)" }

    /// "1 gün izinle 4 gün tatil"
    public var headline: String {
        "\(DayCount.text(cost)) gün izinle \(totalDays) gün tatil"
    }
}

public struct BridgeAdvisor: Sendable {
    public var calendar: WorkCalendar
    /// Bir köprü için en fazla kaç iş günü izin
    public var maxCost: Double

    public init(calendar: WorkCalendar, maxCost: Double = 2) {
        self.calendar = calendar
        self.maxCost = maxCost
    }

    struct Block { var start: CivilDate; var end: CivilDate; var holiday: Holiday? }

    public func suggestions(from: CivilDate, days: Int = 365) -> [BridgeSuggestion] {
        let begin = from.adding(days: -10)
        let end = from.adding(days: days + 10)
        // Tatil (izin gerektirmeyen) gün blokları
        var blocks: [Block] = []
        var d = begin
        while d <= end {
            if calendar.workdayFraction(of: d) == 0 {
                var h: Holiday?
                if case .holiday(let x) = calendar.dayType(of: d) { h = x }
                if var last = blocks.last, last.end.adding(days: 1) == d {
                    last.end = d
                    if last.holiday == nil { last.holiday = h }
                    blocks[blocks.count - 1] = last
                } else {
                    blocks.append(Block(start: d, end: d, holiday: h))
                }
            }
            d = d.adding(days: 1)
        }

        func cost(_ a: CivilDate, _ b: CivilDate) -> Double {
            a.through(b).reduce(0) { $0 + calendar.workdayFraction(of: $1) }
        }

        var out: [String: BridgeSuggestion] = [:]
        func add(_ s: BridgeSuggestion) {
            guard s.leaveStart >= from, s.leaveStart <= from.adding(days: days) else { return }
            if let old = out[s.id], old.totalDays >= s.totalDays { return }
            out[s.id] = s
        }

        for (i, b) in blocks.enumerated() {
            guard let h = b.holiday else { continue }
            var left: (CivilDate, CivilDate, Double, CivilDate)?
            var right: (CivilDate, CivilDate, Double, CivilDate)?
            if i > 0 {
                let p = blocks[i - 1]
                let gs = p.end.adding(days: 1), ge = b.start.adding(days: -1)
                let c = cost(gs, ge)
                if c > 0, c <= maxCost { left = (gs, ge, c, p.start) }
            }
            if i + 1 < blocks.count {
                let n = blocks[i + 1]
                let gs = b.end.adding(days: 1), ge = n.start.adding(days: -1)
                let c = cost(gs, ge)
                if c > 0, c <= maxCost { right = (gs, ge, c, n.end) }
            }
            if let l = left {
                add(BridgeSuggestion(leaveStart: l.0, leaveEnd: l.1, cost: l.2, offStart: l.3, offEnd: b.end,
                                     holidayName: h.name, isEstimated: h.isEstimated))
            }
            if let r = right {
                add(BridgeSuggestion(leaveStart: r.0, leaveEnd: r.1, cost: r.2, offStart: b.start, offEnd: r.3,
                                     holidayName: h.name, isEstimated: h.isEstimated))
            }
            if let l = left, let r = right, l.2 + r.2 <= maxCost + 1 {
                add(BridgeSuggestion(leaveStart: l.0, leaveEnd: r.1, cost: l.2 + r.2, offStart: l.3, offEnd: r.3,
                                     holidayName: h.name, isEstimated: h.isEstimated))
            }
        }
        return out.values.sorted { ($0.leaveStart, $0.cost) < ($1.leaveStart, $1.cost) }
    }
}

/// Arama için metin katlama: Türkçe küçük harf + aksansız ("Işık" ve "isik" eşleşir).
public enum SearchText {
    public static func fold(_ s: String) -> String {
        let lower = s.lowercased(with: Locale(identifier: "tr_TR"))
        var out = ""
        out.reserveCapacity(lower.count)
        for ch in lower {
            switch ch {
            case "ı": out.append("i")
            case "ş": out.append("s")
            case "ğ": out.append("g")
            case "ü": out.append("u")
            case "ö": out.append("o")
            case "ç": out.append("c")
            case "â": out.append("a")
            case "î": out.append("i")
            case "û": out.append("u")
            default: out.append(ch)
            }
        }
        return out.folding(options: [.diacriticInsensitive], locale: nil)
    }

    /// Sorgudaki tüm kelimeler metinde geçiyor mu?
    public static func matches(_ query: String, in text: String) -> Bool {
        let words = fold(query).split(separator: " ")
        guard !words.isEmpty else { return false }
        let t = fold(text)
        return words.allSatisfy { t.contains($0) }
    }

    /// Önizleme: eşleşmenin çevresinden kısa bir parça.
    public static func snippet(_ query: String, in text: String, radius: Int = 40) -> String {
        guard let first = fold(query).split(separator: " ").first else { return String(text.prefix(radius * 2)) }
        let folded = fold(text)
        guard folded.count == text.count, let r = folded.range(of: first) else { return String(text.prefix(radius * 2)) }
        let pos = folded.distance(from: folded.startIndex, to: r.lowerBound)
        let start = max(0, pos - radius)
        let chars = Array(text)
        let end = min(chars.count, pos + first.count + radius)
        return (start > 0 ? "…" : "") + String(chars[start..<end]).replacingOccurrences(of: "\n", with: " ")
            + (end < chars.count ? "…" : "")
    }
}

public enum DayCount {
    /// 1 → "1", 1.5 → "1,5"
    public static func text(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        if r == r.rounded() { return String(Int(r)) }
        return String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
    }
}
