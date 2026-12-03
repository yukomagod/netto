import Foundation
import NettoCore

/// Тексты из ядра (NettoCore) написаны по-русски. Здесь они переводятся при показе:
/// заголовки и правила — через таблицы, строки с числами — через шаблоны с %@.
enum CoreText {
    /// Шаблон строки ядра: регулярное выражение с группами и ключ перевода с теми же местами под %@.
    private struct Pattern {
        let regex: NSRegularExpression
        let key: String
    }

    private static func pattern(_ regex: String, _ key: String) -> Pattern {
        Pattern(regex: try! NSRegularExpression(pattern: "^" + regex + "$"), key: key)
    }

    private static let patterns: [Pattern] = [
        pattern(#"шкала − (.+) נקודות זיכוי − кредит за пенсию (.+) ₪"#, "шкала − %@ נקודות זיכוי − кредит за пенсию %@ ₪"),
        pattern(#"от базы (.+) ₪"#, "от базы %@ ₪"),
        pattern(#"код (.+), Шотландия"#, "код %@, Шотландия"),
        pattern(#"код (.+)"#, "код %@"),
        pattern(#"с учётом льготы (.+) ₴"#, "с учётом льготы %@ ₴"),
        pattern(#"таблицы IRS 2026, W-4: (.+)"#, "таблицы IRS 2026, W-4: %@"),
        pattern(#"Пенсия (.+)%"#, "Пенсия %@%")
    ]

    /// Перевод строки ядра: точное совпадение в таблице, иначе шаблон с числами (числа — с разрядами, как суммы
    /// в приложении), иначе как есть.
    static func text(_ source: String) -> String {
        if let found = L10n.translation(source) { return found }
        let range = NSRange(source.startIndex..., in: source)
        for item in patterns {
            guard let match = item.regex.firstMatch(in: source, range: range) else { continue }
            var captured: [String] = []
            for index in 1..<match.numberOfRanges {
                guard let part = Range(match.range(at: index), in: source) else { continue }
                captured.append(grouped(String(source[part])))
            }
            return L10n.format(L10n.text(item.key), captured)
        }
        return source
    }

    /// Число ядра («1008,75») — с разрядами и разделителем языка: «1 008,75», «1,008.75»; дробь — сколько было цифр.
    /// Не число — как есть (запятая → точка в английском и в иврите).
    static func grouped(_ text: String) -> String {
        guard text.range(of: #"^\d+(,\d+)?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: text.replacingOccurrences(of: ",", with: "."),
                                  locale: Locale(identifier: "en_US_POSIX")) else { return number(text) }
        let fraction = text.split(separator: ",").dropFirst().first?.count ?? 0
        return value.formatted(.number.precision(.fractionLength(fraction)).locale(Fmt.locale))
    }

    /// Десятичная запятая ядра → точка в английском и в иврите.
    static func number(_ value: String) -> String {
        guard L10n.language == .en || L10n.language == .he else { return value }
        return value.replacingOccurrences(of: #"(\d),(\d{1,2})(?!\d)"#, with: "$1.$2", options: .regularExpression)
    }

    /// Название начисления: из категории и процента, чтобы не переводить готовую строку.
    /// `weekend` — выходные суббота и воскресенье (Украина), а не шабат и праздники.
    static func payTitle(_ category: PayCategory, percent: Decimal, weekend: Bool = false) -> String {
        let p = Fmt.number(percent)
        switch category {
        case .base: return L("Обычные часы")
        case .ot125, .ot150: return L("Переработка %@%", p)
        case .rest150: return weekend ? L("Выходной день %@%", p) : L("Шабат и праздники %@%", p)
        case .rest175, .rest200: return weekend ? L("Переработка в выходной %@%", p) : L("Переработка в шабат %@%", p)
        case .nightBonus: return L("Ночная надбавка %@%", p)
        case .hashlama: return L("Доплата до минимума (השלמה)")
        case .vacation: return L("Отпуск")
        case .sick: return L("Больничный")
        case .holidayPay: return L("Праздничные")
        case .travel: return L("Проезд")
        case .extra: return L("Доплата")
        }
    }
}

extension String {
    /// В иврите — кусок, который читается слева направо (формула из чисел): U+2066…U+2069 не дают
    /// соседнему тексту переставить его части. В остальных языках — как есть.
    var leftToRightIsolated: String {
        L10n.isRightToLeft ? "\u{2066}\(self)\u{2069}" : self
    }
}

extension JobRules {
    /// Название работы для экрана: название по умолчанию («Работа») — на языке приложения.
    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "Работа" ? L("Работа") : name
    }
}

extension PayLine {
    /// Доплата называется так, как её ввёл пользователь; без названия — по виду, на языке приложения.
    var localizedTitle: String {
        if id == "trips" { return L("Поездки") }
        if category == .extra {
            return ExtraKind.allCases.first { $0.defaultTitle == title }?.title ?? title
        }
        return CoreText.payTitle(category, percent: percent ?? 0, weekend: restIsWeekend)
    }

    /// В формуле цифры не меняются, переводятся только единицы.
    var localizedFormula: String {
        if L10n.language == .ru { return formula }
        var text = formula
        text = text.replacingOccurrences(of: " ч × ", with: " " + L("ч") + " × ")
        text = text.replacingOccurrences(of: " дн. × ", with: " " + L("дн.") + " × ")
        // «2,3 из 5 дн.» — отпуск сверх остатка оплачен не весь.
        text = text.replacingOccurrences(of: " из ", with: " " + L("из") + " ")
        text = text.replacingOccurrences(of: "поездок: ", with: L("поездок: "))
        // В английском и в иврите — точка в дробях: «13.82 h × 45», а не «13,82».
        return CoreText.number(CoreText.text(text))
    }
}

extension DeductionLine {
    var localizedTitle: String { CoreText.text(title) }
    var localizedNote: String? { note.map { CoreText.text($0) } }
}

extension LegalFact {
    var localizedTitle: String { CoreText.text(title) }
    var localizedValue: String { CoreText.text(value) }
    var localizedEffective: String { CoreText.text(effective) }
}

extension SourceRef {
    var localizedTitle: String { CoreText.text(title) }
}
