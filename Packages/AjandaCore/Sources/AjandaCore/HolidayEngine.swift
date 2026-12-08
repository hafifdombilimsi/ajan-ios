import Foundation

/// Türkiye tatil ve özel gün motoru.
/// - Sabit tarihli resmi tatiller ve anma günleri kuralla üretilir.
/// - Dini bayramlar ve günler Diyanet takviminden alınan veri dosyasından gelir.
/// - Veri dosyasının kapsamadığı yıllarda bayramlar Hicri takvimle tahmin edilir.
public struct HolidayEngine: Sendable {
    public var dataset: HolidayDataset
    public var enabledCategories: Set<Holiday.Category>

    public init(dataset: HolidayDataset = .bundled(),
                enabledCategories: Set<Holiday.Category> = Set(Holiday.Category.allCases)) {
        self.dataset = dataset
        self.enabledCategories = enabledCategories
    }

    /// Bir yılın tüm özel günleri, tarihe göre sıralı.
    public func holidays(in year: Int) -> [Holiday] {
        var all = Self.fixedHolidays(year: year)
        if dataset.coveredYears.contains(year) {
            all += dataset.holidays.filter { $0.date.year == year }
        } else {
            all += Self.estimatedReligiousHolidays(year: year)
        }
        return all
            .filter { enabledCategories.contains($0.category) }
            .sorted { ($0.date, $0.name) < ($1.date, $1.name) }
    }

    public func holidays(on date: CivilDate) -> [Holiday] {
        holidays(in: date.year).filter { $0.date == date }
    }

    public func holidays(from start: CivilDate, through end: CivilDate) -> [Holiday] {
        guard start <= end else { return [] }
        return (start.year...end.year)
            .flatMap { holidays(in: $0) }
            .filter { $0.date >= start && $0.date <= end }
    }

    /// Sıradaki özel gün(ler) – "Yaklaşan özel günler" widget'ı için.
    public func upcoming(after date: CivilDate, limit: Int = 3) -> [Holiday] {
        Array(holidays(from: date, through: date.adding(days: 400)).prefix(limit))
    }

    // MARK: Sabit kurallar (2429 sayılı Kanun ve yaygın özel günler)

    static func fixedHolidays(year y: Int) -> [Holiday] {
        func h(_ m: Int, _ d: Int, _ name: String, _ kind: Holiday.Kind, _ cat: Holiday.Category) -> Holiday {
            Holiday(date: CivilDate(y, m, d), name: name, kind: kind, category: cat)
        }
        var list: [Holiday] = [
            h(1, 1, "Yılbaşı", .fullDay, .national),
            h(4, 23, "Ulusal Egemenlik ve Çocuk Bayramı", .fullDay, .national),
            h(5, 1, "Emek ve Dayanışma Günü", .fullDay, .national),
            h(5, 19, "Atatürk'ü Anma, Gençlik ve Spor Bayramı", .fullDay, .national),
            h(8, 30, "Zafer Bayramı", .fullDay, .national),
            h(10, 28, "Cumhuriyet Bayramı Arifesi", .halfDay, .national),
            h(10, 29, "Cumhuriyet Bayramı", .fullDay, .national),
            h(3, 8, "Dünya Kadınlar Günü", .observance, .special),
            h(3, 18, "Çanakkale Zaferi ve Şehitleri Anma Günü", .observance, .special),
            h(11, 10, "Atatürk'ü Anma Günü", .observance, .special),
            h(11, 24, "Öğretmenler Günü", .observance, .special),
        ]
        if y >= 2017 {
            list.append(h(7, 15, "Demokrasi ve Millî Birlik Günü", .fullDay, .national))
        }
        if let d = nthWeekday(.sunday, n: 2, month: 5, year: y) {
            list.append(Holiday(date: d, name: "Anneler Günü", kind: .observance, category: .special))
        }
        if let d = nthWeekday(.sunday, n: 3, month: 6, year: y) {
            list.append(Holiday(date: d, name: "Babalar Günü", kind: .observance, category: .special))
        }
        return list
    }

    static func nthWeekday(_ wd: Weekday, n: Int, month: Int, year: Int) -> CivilDate? {
        let first = CivilDate(year, month, 1)
        let offset = (wd.rawValue - first.weekday.rawValue + 7) % 7
        let d = first.adding(days: offset + 7 * (n - 1))
        return d.month == month ? d : nil
    }

    // MARK: Tahmin (veri dosyası olmayan yıllar)

    /// Ramazan Bayramı = 1 Şevval, Kurban Bayramı = 10 Zilhicce.
    /// Umm al-Qura takvimi Diyanet'ten bir gün sapabilir; bu yüzden `isEstimated`.
    static func estimatedReligiousHolidays(year: Int) -> [Holiday] {
        var hijri = Calendar(identifier: .islamicUmmAlQura)
        hijri.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        var result: [Holiday] = []
        let jan1 = CivilDate(year, 1, 1).date
        let hYear = hijri.component(.year, from: jan1)
        for hy in (hYear - 1)...(hYear + 1) {
            for (month, day, name, count) in [(10, 1, "Ramazan Bayramı", 3), (12, 10, "Kurban Bayramı", 4)] {
                guard let start = hijri.date(from: DateComponents(year: hy, month: month, day: day)) else { continue }
                let first = CivilDate(date: start, timeZone: hijri.timeZone)
                result.append(Holiday(date: first.adding(days: -1), name: "\(name) Arifesi",
                                      kind: .halfDay, category: .religiousHoliday, isEstimated: true))
                for i in 0..<count {
                    result.append(Holiday(date: first.adding(days: i), name: "\(name) \(i + 1). Gün",
                                          kind: .fullDay, category: .religiousHoliday, isEstimated: true))
                }
            }
        }
        return result.filter { $0.date.year == year }
    }
}
