import SwiftUI
import NettoCore

/// Постоянные цвета категорий часов (одинаковые во всём приложении).
enum Palette {
    static let base = Color(hex: 0x3B82F6)
    static let ot1 = Color(hex: 0xF59E0B)
    static let ot2 = Color(hex: 0xEA580C)
    static let rest = Color(hex: 0xA855F7)
    static let night = Color(hex: 0x6366F1)
    static let travel = Color(hex: 0x14B8A6)
    static let extra = Color(hex: 0x64748B)
    static let positive = Color(hex: 0x16A34A)

    /// Цвет строки удержаний: налоги — красные, взносы — янтарные, пенсия и накопления — синие.
    static func deduction(_ id: String) -> Color {
        switch id {
        case "income_tax", "federal_tax", "pdfo": return Color(hex: 0xE11D48)
        case "state_tax", "local_tax", "military_levy": return Color(hex: 0xBE185D)
        case "pension", "keren", "student_loan", "retirement": return base
        default: return ot1
        }
    }

    static func color(_ category: PayCategory) -> Color {
        switch category {
        case .base: return base
        case .ot125: return ot1
        case .ot150: return ot2
        case .rest150, .rest175, .rest200: return rest
        case .nightBonus: return night
        case .hashlama: return base.opacity(0.55)
        case .travel: return travel
        case .extra: return extra
        }
    }
}

extension AccentChoice {
    var hex: UInt32 {
        switch self {
        case .blue: return 0x3B82F6
        case .green: return 0x16A34A
        case .purple: return 0x8B5CF6
        case .orange: return 0xF97316
        case .pink: return 0xEC4899
        case .teal: return 0x14B8A6
        case .red: return 0xEF4444
        case .graphite: return 0x64748B
        }
    }

    var color: Color { Color(hex: hex) }

    var title: String {
        switch self {
        case .blue: return "Синий"
        case .green: return "Зелёный"
        case .purple: return "Фиолетовый"
        case .orange: return "Оранжевый"
        case .pink: return "Розовый"
        case .teal: return "Бирюзовый"
        case .red: return "Красный"
        case .graphite: return "Графит"
        }
    }

    /// Значок на экране «Домой» в цвет акцента. Синий — основной значок.
    var iconName: String? {
        self == .blue ? nil : "AppIcon-" + rawValue.prefix(1).uppercased() + rawValue.dropFirst()
    }
}

extension Appearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var title: String {
        switch self {
        case .system: return "Как в iPhone"
        case .light: return "Светлая"
        case .dark: return "Тёмная"
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Форматирование по-русски: «1 234,56 ₪», «8:36», «вторник, 24 ноября».
enum Fmt {
    static let ru = Locale(identifier: "ru_RU")
    static var currencyCode = "ILS"

    static func money(_ value: Decimal) -> String {
        value.formatted(.currency(code: currencyCode).locale(ru))
    }

    static func number(_ value: Decimal, fraction: Int = 2) -> String {
        value.formatted(.number.precision(.fractionLength(0...fraction)).locale(ru))
    }

    static func hours(_ minutes: Int) -> String {
        number(Decimal(minutes) / 60, fraction: 2) + " ч"
    }

    /// Ставка: целая — без копеек («45 ₪»), иначе всегда две цифры («35,40 ₪», «56,25 ₪»).
    static func rate(_ value: Decimal) -> String {
        var input = value
        var whole = Decimal()
        NSDecimalRound(&whole, &input, 0, .plain)
        let digits = whole == value ? 0 : 2
        return value.formatted(.currency(code: currencyCode).precision(.fractionLength(digits)).locale(ru))
    }

    static func hm(seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 3600):" + String(format: "%02d", (s / 60) % 60)
    }

    static func hms(seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 3600):" + String(format: "%02d:%02d", (s / 60) % 60, s % 60)
    }

    static func hm(minutes: Int) -> String {
        hm(seconds: minutes * 60)
    }

    private static func formatter(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = ru
        // Время Израиля везде: и в расчёте, и на экране, и в пикерах (см. RootView).
        f.timeZone = IsraelCalendar.shared.calendar.timeZone
        f.dateFormat = pattern
        return f
    }

    /// Часовой пояс страны из настроек — после смены страны.
    static func refreshTimeZone() {
        for f in [timeF, dayF, shortDayF, fullDayF, monthF, weekdayF] {
            f.timeZone = IsraelCalendar.shared.calendar.timeZone
        }
    }

    private static let timeF = formatter("HH:mm")
    private static let dayF = formatter("EEEE, d MMMM")
    private static let shortDayF = formatter("d MMMM")
    private static let fullDayF = formatter("d MMMM yyyy")
    private static let monthF = formatter("LLLL yyyy")
    private static let weekdayF = formatter("EE")

    static func time(_ date: Date) -> String { timeF.string(from: date) }
    static func day(_ date: Date) -> String { dayF.string(from: date).capitalizedFirst }
    static func shortDay(_ date: Date) -> String { shortDayF.string(from: date) }
    static func fullDay(_ date: Date) -> String { fullDayF.string(from: date) }
    static func weekday(_ date: Date) -> String { weekdayF.string(from: date).uppercased() }
    static func dayNumber(_ date: Date) -> String {
        String(IsraelCalendar.shared.calendar.component(.day, from: date))
    }

    static func month(_ month: YearMonth) -> String {
        monthF.string(from: IsraelCalendar.shared.date(month.year, month.month, 1)).capitalizedFirst
    }
}

extension String {
    var capitalizedFirst: String {
        prefix(1).uppercased() + dropFirst()
    }

    var lowercasedFirst: String {
        prefix(1).lowercased() + dropFirst()
    }
}

/// Крупная кнопка-«таблетка».
struct FilledButtonStyle: ButtonStyle {
    var background: Color
    var foreground: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(foreground)
            .background(background.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 14))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

/// Карточка на сгруппированном фоне.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }
}
