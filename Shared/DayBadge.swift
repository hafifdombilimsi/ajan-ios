import SwiftUI
import AjandaCore

/// Gün tipi rozeti: hafta sonu, resmi tatil, arife... Uygulama ve widget ortak kullanır.
struct DayBadge: View {
    let type: DayType

    var body: some View {
        if let text {
            Text(text)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(color.opacity(0.18), in: Capsule())
                .foregroundStyle(color)
        }
    }

    private var text: String? {
        switch type {
        case .workday: nil
        case .weekend: "Hafta sonu"
        case .workedWeekend: "Çalışılan hafta sonu"
        case .holiday(let h): h.name
        case .halfDayHoliday(let h): "\(h.name) · yarım gün"
        }
    }

    private var color: Color {
        switch type {
        case .workday: .secondary
        case .weekend: .teal
        case .workedWeekend: .orange
        case .holiday: .red
        case .halfDayHoliday: .pink
        }
    }
}

extension CivilDate {
    /// "8 Aralık 2026, Salı"
    var longTurkish: String {
        let months = ["Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran",
                      "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık"]
        return "\(day) \(months[month - 1]) \(year), \(weekday.turkishName)"
    }
}
