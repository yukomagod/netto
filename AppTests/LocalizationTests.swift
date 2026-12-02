import XCTest
import NettoCore
@testable import Netto

final class LocalizationTests: XCTestCase {
    override func tearDown() {
        L10n.language = .ru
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
        for (name, table) in [("en", L10n.en), ("uk", L10n.uk), ("ruIsrael", L10n.ruIsrael)] {
            for (key, value) in table {
                XCTAssertFalse(value.trimmingCharacters(in: .whitespaces).isEmpty, "\(name): empty value for \(key)")
            }
        }
    }

    func testPlaceholdersMatchTheKey() {
        for (name, table) in [("en", L10n.en), ("uk", L10n.uk), ("ruIsrael", L10n.ruIsrael)] {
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

    func testLanguageCodeApplies() {
        L10n.apply(code: "uk")
        XCTAssertEqual(L10n.language, .uk)
        L10n.apply(code: nil)
        XCTAssertEqual(L10n.language, .ru)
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
