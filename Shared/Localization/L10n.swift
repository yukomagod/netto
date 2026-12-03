import SwiftUI
import UIKit
import NettoCore

/// Перевод интерфейса. Исходный язык — русский: ключ таблицы — это точный русский текст из кода.
/// Нет перевода — показывается русский. Таблицы: `en`, `uk`, `he` и `ruIsrael` (только замены слов).
enum L10n {
    /// Текущий язык. Меняется в `AppModel` (приложение) и по `ShiftActivityAttributes.language` (расширение плашки).
    static var language: AppLanguage = .ru

    /// Перевод ключа или nil, если для этого языка его нет. Обычный русский меняет только «тлуш» на «расчётный лист».
    static func translation(_ ru: String) -> String? {
        switch language {
        case .ru: return ruPlain[ru]
        case .ruIsrael: return ruIsrael[ru]
        case .en: return en[ru]
        case .uk: return uk[ru]
        case .he: return he[ru]
        }
    }

    static func text(_ ru: String) -> String {
        translation(ru) ?? ru
    }

    /// Язык по коду из `AppLanguage.rawValue`; нет кода — русский.
    static func apply(code: String?) {
        language = code.flatMap { AppLanguage(rawValue: $0) } ?? .ru
    }

    /// Локаль чисел и дат для текущего языка.
    static var locale: Locale {
        switch language {
        case .ru, .ruIsrael: return Locale(identifier: "ru_RU")
        case .en: return Locale(identifier: "en_US")
        case .uk: return Locale(identifier: "uk_UA")
        case .he: return Locale(identifier: "he_IL")
        }
    }

    /// Письмо справа налево: только иврит.
    static var isRightToLeft: Bool { language == .he }

    /// Стрелка «дальше» по ходу чтения: «было → стало», в иврите — «←» (со знаками направления, чтобы латиница
    /// по бокам не развернула её обратно).
    static var arrow: String { isRightToLeft ? "\u{200F}←\u{200F}" : "→" }

    /// Начало строки, собранной из дат, чисел и названий без единого слова: в иврите — знак «справа налево»,
    /// иначе такая строка встанет слева направо. Строку показывать как `Text(verbatim:)`: в `Text("\(a) · \(b)")`
    /// система изолирует каждую подстановку, и порядок частей снова становится левым.
    static var directionMark: String { isRightToLeft ? "\u{200F}" : "" }

    /// Подставляет аргументы вместо `%@` по порядку (и `%1$@`, `%2$@` — по номеру).
    /// Свой разбор вместо `String(format:)`: числа и проценты в тексте не ломают строку, а неверный тип не роняет приложение.
    static func format(_ template: String, _ args: [Any]) -> String {
        let chars = Array(template)
        var out = ""
        var next = 0
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "%", i + 1 < chars.count {
                if chars[i + 1] == "@" {
                    if next < args.count { out += describe(args[next]) }
                    next += 1
                    i += 2
                    continue
                }
                var j = i + 1
                var number = 0
                while j < chars.count, chars[j].isASCII, let digit = chars[j].wholeNumberValue {
                    number = number * 10 + digit
                    j += 1
                }
                if j > i + 1, j + 1 < chars.count, chars[j] == "$", chars[j + 1] == "@" {
                    if number >= 1, number <= args.count { out += describe(args[number - 1]) }
                    i = j + 2
                    continue
                }
            }
            out.append(c)
            i += 1
        }
        return out
    }

    private static func describe(_ value: Any) -> String {
        if let text = value as? String { return text }
        return String(describing: value)
    }
}

/// Перевести русский текст на язык приложения.
func L(_ ru: String) -> String {
    L10n.text(ru)
}

/// То же с подстановкой: `L("до цели %@", Fmt.hm(...))`. Ключ — русская фраза с `%@`.
func L(_ ru: String, _ args: Any...) -> String {
    L10n.format(L10n.text(ru), args)
}

extension AppLanguage {
    /// Название языка на нём самом: не переводится.
    var nativeName: String {
        switch self {
        case .ru: return "Русский"
        case .ruIsrael: return "Русский (израильский)"
        case .en: return "English"
        case .uk: return "Українська"
        case .he: return "עברית"
        }
    }
}

extension L10n {
    /// Направление письма языка приложения — для `.environment(\.layoutDirection, …)`.
    static var layoutDirection: LayoutDirection {
        isRightToLeft ? .rightToLeft : .leftToRight
    }

    #if !WIDGET_EXTENSION
    /// Части UIKit внутри SwiftUI — панель вкладок, заголовок навигации, жест «назад» — берут направление
    /// не из окружения SwiftUI, а отсюда. Действует на то, что создаётся после вызова: при смене языка
    /// приложение перерисовывается целиком (см. `RootView`).
    @MainActor
    static func applyDirectionToUIKit() {
        UIView.appearance().semanticContentAttribute = isRightToLeft ? .forceRightToLeft : .forceLeftToRight
    }
    #endif
}

extension View {
    /// Локаль и направление письма языка приложения — для видов, которые живут отдельно от корня приложения:
    /// окно замка, плашки экрана блокировки.
    func languageEnvironment() -> some View {
        environment(\.locale, L10n.locale)
            .environment(\.layoutDirection, L10n.layoutDirection)
    }
}
