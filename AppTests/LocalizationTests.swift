import XCTest
import SwiftUI
import NettoCore
@testable import Netto

final class LocalizationTests: XCTestCase {
    override func tearDown() {
        L10n.language = .ru
        Fmt.apply(language: .ru)
        super.tearDown()
    }

    func testRussianReturnsTheKey() {
        L10n.language = .ru
        XCTAssertEqual(L("Подоходный налог"), "Подоходный налог")
        XCTAssertEqual(L("Смен: %@", 3), "Смен: 3")
    }

    func testEnglishTranslates() {
        L10n.language = .en
        XCTAssertEqual(L("Сегодня"), "Today")
        XCTAssertEqual(L("Подоходный налог"), "Income tax")
        XCTAssertEqual(L("Законы и ставки"), "Laws and rates")
    }

    func testUkrainianTranslates() {
        L10n.language = .uk
        XCTAssertEqual(L("Сегодня"), "Сьогодні")
        XCTAssertEqual(L("Подоходный налог"), "Податок на доходи")
        XCTAssertEqual(L("Настройки"), "Налаштування")
    }

    /// Израильский русский: израильское слово и обычное в скобках; чего нет в таблице — по-русски.
    func testIsraeliRussianOverridesAndFallsBack() {
        L10n.language = .ruIsrael
        XCTAssertEqual(L("Подоходный налог"), "Мас ахнаса (подоходный налог)")
        XCTAssertEqual(L("Отпуск"), "Хуфша (отпуск)")
        XCTAssertEqual(L("Сегодня"), "Сегодня")
    }

    func testUnknownKeyFallsBackToRussian() {
        L10n.language = .en
        XCTAssertEqual(L("Такой фразы нет в таблице"), "Такой фразы нет в таблице")
    }

    func testFormatFillsPlaceholders() {
        L10n.language = .en
        XCTAssertEqual(L("Смен: %@", 3), "Shifts: 3")
        XCTAssertEqual(L("В %@ ставка станет %@%", "16:36", "125"), "At 16:36 the rate becomes 125%")
        L10n.language = .uk
        XCTAssertEqual(L("Смен: %@", "2"), "Змін: 2")
    }

    func testFormatSupportsNumberedPlaceholders() {
        XCTAssertEqual(L10n.format("%2$@ and %1$@", ["a", "b"]), "b and a")
        XCTAssertEqual(L10n.format("100%", []), "100%")
    }

    func testNoTableValueIsEmpty() {
        for (name, table) in [("en", L10n.en), ("uk", L10n.uk), ("he", L10n.he), ("ruIsrael", L10n.ruIsrael)] {
            for (key, value) in table {
                XCTAssertFalse(value.trimmingCharacters(in: .whitespaces).isEmpty, "\(name): empty value for \(key)")
            }
        }
    }

    func testPlaceholdersMatchTheKey() {
        for (name, table) in [("en", L10n.en), ("uk", L10n.uk), ("he", L10n.he), ("ruIsrael", L10n.ruIsrael)] {
            for (key, value) in table {
                XCTAssertEqual(key.components(separatedBy: "%@").count, value.components(separatedBy: "%@").count,
                               "\(name): placeholders differ for \(key)")
            }
        }
    }

    func testCoreTextTranslatesTitlesAndNotes() {
        L10n.language = .en
        XCTAssertEqual(CoreText.payTitle(.base, percent: 100), "Regular hours")
        XCTAssertEqual(CoreText.payTitle(.ot125, percent: 125), "Overtime 125%")
        XCTAssertEqual(CoreText.text("Налог на здоровье"), "Health tax")
        XCTAssertEqual(CoreText.text("код 1257L, Шотландия"), "code 1257L, Scotland")
        XCTAssertEqual(CoreText.text("single"), "single")
    }

    func testIsraeliRussianPayTitle() {
        L10n.language = .ruIsrael
        XCTAssertEqual(CoreText.payTitle(.ot125, percent: 125), "Шаот носафот (переработка) 125%")
    }

    /// Украина: выходные — «выходной», а не «шабат» (I11).
    func testWeekendTitlesAreNotShabbat() {
        L10n.language = .ru
        XCTAssertEqual(CoreText.payTitle(.rest150, percent: 200, weekend: true), "Выходной день 200%")
        XCTAssertEqual(CoreText.payTitle(.rest200, percent: 200, weekend: true), "Переработка в выходной 200%")
        XCTAssertEqual(CoreText.payTitle(.rest150, percent: 150), "Шабат и праздники 150%")
        L10n.language = .en
        XCTAssertEqual(CoreText.payTitle(.rest150, percent: 200, weekend: true), "Day off 200%")
    }

    /// Название работы по умолчанию — на языке приложения, своё — как есть (I9).
    func testDefaultJobNameIsTranslated() {
        L10n.language = .en
        XCTAssertEqual(JobRules(hourlyRate: 45).displayName, "Job")
        XCTAssertEqual(JobRules(name: "Склад", hourlyRate: 45).displayName, "Склад")
        L10n.language = .uk
        XCTAssertEqual(JobRules(hourlyRate: 45).displayName, "Робота")
    }

    // MARK: - Иврит

    private let cyrillic = CharacterSet(charactersIn: "\u{0400}"..."\u{052F}")

    func testHebrewTranslates() {
        L10n.language = .he
        XCTAssertEqual(L("Сегодня"), "היום")
        XCTAssertEqual(L("Зарплата"), "שכר")
        XCTAssertEqual(L("Подоходный налог"), "מס הכנסה")
        XCTAssertEqual(L("Битуах Леуми"), "ביטוח לאומי")
        XCTAssertEqual(L("Налог на здоровье"), "מס בריאות")
        XCTAssertEqual(L("Смен: %@", 3), "משמרות: 3")
        XCTAssertEqual(AppLanguage.he.nativeName, "עברית")
        XCTAssertEqual(L10n.locale.identifier, "he_IL")
    }

    /// Иврит переводит всё, что переведено на английский: ни одной русской строки в интерфейсе.
    func testHebrewCoversEveryEnglishKey() {
        let missing = L10n.en.keys.filter { L10n.he[$0] == nil }.sorted()
        XCTAssertEqual(missing, [], "нет перевода на иврит")
    }

    func testHebrewTableHasNoCyrillic() {
        for (key, value) in L10n.he {
            XCTAssertNil(value.rangeOfCharacter(from: cyrillic), "he: кириллица в переводе «\(key)»: \(value)")
        }
    }

    /// Справа налево — только иврит; стрелка «дальше» смотрит по ходу чтения.
    func testOnlyHebrewIsRightToLeft() {
        for language in AppLanguage.allCases {
            L10n.language = language
            XCTAssertEqual(L10n.isRightToLeft, language == .he, language.rawValue)
            XCTAssertEqual(L10n.layoutDirection, language == .he ? LayoutDirection.rightToLeft : .leftToRight)
        }
        L10n.language = .he
        XCTAssertTrue(L10n.arrow.contains("←"))
        XCTAssertTrue(L("Правило →").contains("←"))
        XCTAssertFalse(L("Правило →").contains("→"))
        XCTAssertEqual("5 × 2".leftToRightIsolated, "\u{2066}5 × 2\u{2069}")
        L10n.language = .en
        XCTAssertEqual(L10n.arrow, "→")
        XCTAssertEqual("5 × 2".leftToRightIsolated, "5 × 2")
    }

    func testHebrewCoreText() {
        L10n.language = .he
        Fmt.apply(language: .he)
        XCTAssertEqual(CoreText.payTitle(.base, percent: 100), "שעות רגילות")
        XCTAssertEqual(CoreText.payTitle(.ot125, percent: 125), "שעות נוספות 125%")
        XCTAssertEqual(CoreText.payTitle(.ot150, percent: 150), "שעות נוספות 150%")
        XCTAssertEqual(CoreText.payTitle(.travel, percent: 0), "דמי נסיעות")
        XCTAssertEqual(CoreText.text("Выходное пособие (פיצויים)"), "פיצויים")
        XCTAssertEqual(CoreText.text("Керен иштальмут"), "קרן השתלמות")
        XCTAssertEqual(CoreText.text("шкала − 2,25 נקודות זיכוי − кредит за пенсию 30 ₪"),
                       "מדרגות המס − 2.25 נקודות זיכוי − זיכוי בגין פנסיה 30 ₪")
        XCTAssertEqual(CoreText.text("от базы 6443,85 ₪"), "מבסיס של 6,443.85 ₪", "с разрядами, как суммы в приложении")
        XCTAssertEqual(CoreText.number("13,82 ч × 45"), "13.82 ч × 45")
        XCTAssertEqual(JobRules(hourlyRate: 45).displayName, "עבודה")
    }

    /// Иврит: всё, что ядро отдаёт по-русски, — законы, источники, начисления, удержания — показывается без кириллицы.
    func testHebrewCoreTextsHaveNoCyrillic() {
        L10n.language = .he
        Fmt.apply(language: .he)
        let c = IsraelCalendar.shared
        var texts: [String] = []
        let facts = LawParams.params(for: 2026).params.facts + Ukraine2026.facts + UK2026.facts + US2026.facts
        for fact in facts {
            texts += [fact.localizedTitle, fact.localizedValue, fact.localizedEffective]
            texts += fact.sources.map { $0.localizedTitle }
        }
        let month = YearMonth(year: 2026, month: 11)
        for country in Country.allCases {
            var data = AppData(job: JobRules(hourlyRate: 60).adopting(country, state: country == .usa ? .california : nil))
            // Длинные вечерние смены и суббота: переработки, ночные и выходные попадают в строки.
            data.shifts = (1...28).map { day in
                Shift.manual(start: c.date(2026, 11, day, 13, 0), end: c.date(2026, 11, day, 23, 59), breakMinutes: 30)
            }
            data.extras = ExtraKind.allCases.map { MonthExtra(month: month, title: "", amount: 100, kind: $0) }
            let result = MonthCalculator.calculate(month: month, data: data, now: c.date(2026, 12, 1), calendar: c)
            XCTAssertFalse(result.lines.isEmpty, country.rawValue)
            for line in result.lines {
                texts += [line.localizedTitle, line.localizedFormula]
            }
            for line in result.taxLines {
                texts += [line.localizedTitle, line.localizedNote ?? ""]
            }
            texts += [country.title, country.minorUnit]
        }
        XCTAssertGreaterThan(texts.count, 100)
        for text in texts {
            XCTAssertNil(text.rangeOfCharacter(from: cyrillic), "he: кириллица в тексте ядра: \(text)")
        }
    }

    func testLanguageCodeApplies() {
        L10n.apply(code: "he")
        XCTAssertEqual(L10n.language, .he)
        L10n.apply(code: "uk")
        XCTAssertEqual(L10n.language, .uk)
        L10n.apply(code: nil)
        XCTAssertEqual(L10n.language, .ru)
    }

    /// Числа в строках ядра на русском — с разрядами, как суммы в приложении: «от базы 1 008,75 ₪».
    func testCoreNumbersAreGroupedInRussian() {
        defer {
            L10n.language = .ru
            Fmt.apply(language: .ru)
        }
        L10n.language = .ru
        Fmt.apply(language: .ru)
        XCTAssertEqual(CoreText.text("от базы 1008,75 ₪"), "от базы " + Fmt.number(Decimal(string: "1008.75")!) + " ₪")
        let seventy = Decimal(string: "1008.70")!.formatted(.number.precision(.fractionLength(2)).locale(Fmt.locale))
        XCTAssertEqual(CoreText.text("от базы 1008,70 ₪"), "от базы " + seventy + " ₪", "агоры — обе цифры")
        XCTAssertEqual(CoreText.text("код 1257L"), "код 1257L", "не число — как есть")
    }

    /// На обычном русском — «оздоровительные», израильское «хавраа» — только в израильском русском.
    func testPlainRussianSaysRecoveryPay() {
        defer { L10n.language = .ru }
        L10n.language = .ru
        XCTAssertEqual(L("Отпуск, больничные, хавраа"), "Отпуск, больничные, оздоровительные")
        XCTAssertEqual(L("Хавраа (оздоровительные)"), "Оздоровительные")
        L10n.language = .ruIsrael
        XCTAssertEqual(L("Отпуск, больничные, хавраа"), "Отпуск, больничные, хавраа")
    }

    /// «Тлуш» — только в израильском русском; на обычном русском — «расчётный лист».
    func testPlainRussianSaysPayslipIsraeliSaysTlush() {
        defer { L10n.language = .ru }
        L10n.language = .ru
        XCTAssertEqual(L("Заполнить из тлуша"), "Заполнить из расчётного листа")
        XCTAssertEqual(L("Проверка тлуша"), "Проверка расчётного листа")
        XCTAssertEqual(L("Сегодня"), "Сегодня", "остальное — как в коде")
        L10n.language = .ruIsrael
        XCTAssertTrue(L("Заполнить из тлуша").contains("тлуш"))
        for (key, value) in L10n.ruPlain {
            XCTAssertFalse(value.lowercased().contains("тлуш"), key)
            XCTAssertEqual(key.components(separatedBy: "%@").count, value.components(separatedBy: "%@").count, key)
        }
    }

    /// Обычный русский — без иврита и израильских слов, израильский — с ними и с пояснением, английский — без иврита.
    func testPlainRussianCoreTextHasNoHebrew() {
        defer { L10n.language = .ru }
        L10n.language = .ru
        XCTAssertEqual(CoreText.text("Битуах Леуми"), "Национальное страхование")
        XCTAssertEqual(CoreText.text("шкала − 2,25 נקודות זיכוי − кредит за пенсию 30 ₪"),
                       "шкала − налоговые пункты (2,25) − кредит за пенсию 30 ₪")
        XCTAssertEqual(CoreText.payTitle(.hashlama, percent: 0), "Доплата до минимума")
        XCTAssertEqual(CoreText.text("Подоходный налог"), "Подоходный налог")
        L10n.language = .ruIsrael
        XCTAssertEqual(CoreText.payTitle(.hashlama, percent: 0), "Ашлама (доплата до минимума)")
        XCTAssertEqual(L("Проезд"), "Несиот (проезд)")
        L10n.language = .en
        XCTAssertEqual(CoreText.text("Выходное пособие (פיצויים)"), "Severance pay")
        XCTAssertEqual("4 660 ₴".keepingNumbersTogether, "4\u{00A0}660\u{00A0}₴")
    }
}
