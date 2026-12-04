import SwiftUI
import NettoCore

/// Постоянные цвета категорий часов (одинаковые во всём приложении и на плашке — из `PayColors`).
enum Palette {
    static let base = Color(hex: PayColors.hex(.base))
    static let ot1 = Color(hex: PayColors.hex(.ot125))
    static let ot2 = Color(hex: PayColors.hex(.ot150))
    static let rest = Color(hex: PayColors.hex(.rest150))
    static let night = Color(hex: PayColors.hex(.nightBonus))
    static let travel = Color(hex: PayColors.hex(.travel))
    static let extra = Color(hex: PayColors.hex(.extra))
    static let positive = Color(hex: 0x16A34A)
    /// Брутто на графиках года — нейтральный: синий там уже значит обычные часы.
    static let gross = Color(hex: 0x94A3B8)

    /// Цвет строки удержаний: налоги — красные, взносы — светло-серые, пенсия и накопления — тёмно-серые.
    /// Цвета начислений (синий — обычные часы, янтарный — переработка) здесь не повторяются.
    static func deduction(_ id: String) -> Color {
        switch id {
        case "income_tax", "federal_tax", "pdfo": return Color(hex: 0xE11D48)
        case "state_tax", "local_tax", "military_levy": return Color(hex: 0xBE185D)
        case "pension", "keren", "student_loan", "retirement": return Color(hex: 0x57534E)
        default: return Color(hex: 0xA8A29E)
        }
    }

    static func color(_ category: PayCategory) -> Color {
        category == .hashlama ? base.opacity(0.55) : Color(hex: PayColors.hex(category))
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
        case .blue: return L("Синий")
        case .green: return L("Зелёный")
        case .purple: return L("Фиолетовый")
        case .orange: return L("Оранжевый")
        case .pink: return L("Розовый")
        case .teal: return L("Бирюзовый")
        case .red: return L("Красный")
        case .graphite: return L("Графит")
        }
    }

    /// Значок на экране «Домой»: цвет акцента и валюта страны — AppIcon[-Цвет][-UAH|-GBP|-USD]
    /// (рисует tools/ci/make_icon.swift). Синий с ₪ — основной значок, nil.
    func iconName(for country: Country) -> String? {
        let color = self == .blue ? "" : "-" + rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        let currency = country == .israel ? "" : "-" + country.currencyCode
        let name = "AppIcon" + color + currency
        return name == "AppIcon" ? nil : name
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
        case .system: return L("Как в iPhone")
        case .light: return L("Светлая")
        case .dark: return L("Тёмная")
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
    /// Локаль форматов следует языку приложения: ru и ruIsrael — ru_RU, en — en_US, uk — uk_UA, he — he_IL.
    static var locale = Locale(identifier: "ru_RU")
    static var currencyCode = "ILS"

    /// Язык приложения → локаль чисел, дат и названий месяцев. Вызывается при запуске и при смене языка.
    static func apply(language: AppLanguage) {
        switch language {
        case .ru, .ruIsrael: locale = Locale(identifier: "ru_RU")
        case .en: locale = Locale(identifier: "en_US")
        case .uk: locale = Locale(identifier: "uk_UA")
        case .he: locale = Locale(identifier: "he_IL")
        }
        for f in [timeF, dayF, shortDayF, fullDayF, monthF, weekdayF] {
            f.locale = locale
        }
        // В иврите перед месяцем стоит предлог: «24 בנובמבר», а день недели короче всего одной буквой: «ג׳».
        let hebrew = language == .he
        dayF.dateFormat = hebrew ? "EEEE, d בMMMM" : "EEEE, d MMMM"
        shortDayF.dateFormat = hebrew ? "d בMMMM" : "d MMMM"
        fullDayF.dateFormat = hebrew ? "d בMMMM yyyy" : "d MMMM yyyy"
        weekdayF.dateFormat = hebrew ? "EEEEE" : "EE"
    }

    /// Сумма в валюте страны. Знак валюты узкий (₪ ₴ £ $), а не код (ILS, UAH) — в любом языке.
    /// `currency` — другая валюта (например, страна, выбранная на приветственном экране).
    static func money(_ value: Decimal, currency: String? = nil) -> String {
        value.formatted(.currency(code: currency ?? currencyCode).presentation(.narrow).locale(locale))
    }

    static func number(_ value: Decimal, fraction: Int = 2) -> String {
        value.formatted(.number.precision(.fractionLength(0...fraction)).locale(locale))
    }

    /// Число для таблицы (CSV): без пробелов между разрядами — Excel и Numbers читают его как число, а не как текст.
    static func plainNumber(_ value: Decimal, fraction: Int = 2) -> String {
        value.formatted(.number.precision(.fractionLength(0...fraction)).grouping(.never).locale(locale))
    }

    static func hours(_ minutes: Int) -> String {
        number(Decimal(minutes) / 60, fraction: 2) + L(" ч")
    }

    /// Примерная сумма — целыми, без копеек: «≈ 7 522 ₪».
    static func wholeMoney(_ value: Decimal, currency: String? = nil) -> String {
        value.formatted(.currency(code: currency ?? currencyCode).presentation(.narrow)
            .precision(.fractionLength(0)).locale(locale))
    }

    /// Ставка: целая — без копеек («45 ₪»), иначе всегда две цифры («35,40 ₪», «56,25 ₪»).
    static func rate(_ value: Decimal, currency: String? = nil) -> String {
        var input = value
        var whole = Decimal()
        NSDecimalRound(&whole, &input, 0, .plain)
        let digits = whole == value ? 0 : 2
        return value.formatted(.currency(code: currency ?? currencyCode).presentation(.narrow)
            .precision(.fractionLength(digits)).locale(locale))
    }

    /// Процент ставки: «125%», с ночной надбавкой — «100% + 20%».
    static func percent(_ value: Decimal, night: Decimal? = nil) -> String {
        let text = number(value) + "%"
        guard let night, night > 0 else { return text }
        return text + " + " + number(night) + "%"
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
        f.locale = locale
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
            // «Точно закончить?» и длинные переводы — в одну строку, чуть мельче, а не в две.
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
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
