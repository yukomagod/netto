import XCTest
import NettoCore
@testable import Netto

final class FormattingTests: XCTestCase {
    /// Новая установка открывается на языке телефона (на симуляторе CI — английский): тесты форматов — по-русски, в шекелях.
    override func setUp() {
        super.setUp()
        L10n.language = .ru
        Fmt.apply(language: .ru)
        Fmt.currencyCode = "ILS"
    }

    override func tearDown() {
        L10n.language = .ru
        Fmt.apply(language: .ru)
        Fmt.currencyCode = "ILS"
        super.tearDown()
    }

    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// Знак валюты, а не код (ILS, UAH, USD), в любом языке (I12).
    func testMoneyShowsSymbolsNotCodes() {
        Fmt.apply(language: .en)
        Fmt.currencyCode = "UAH"
        XCTAssertTrue(Fmt.money(100).contains("₴"), Fmt.money(100))
        XCTAssertFalse(Fmt.money(100).contains("UAH"), Fmt.money(100))
        Fmt.apply(language: .uk)
        Fmt.currencyCode = "USD"
        XCTAssertTrue(Fmt.rate(25).contains("$"), Fmt.rate(25))
        XCTAssertFalse(Fmt.rate(25).contains("USD"), Fmt.rate(25))
        Fmt.currencyCode = "GBP"
        XCTAssertTrue(Fmt.money(100).contains("£"), Fmt.money(100))
        XCTAssertTrue(Fmt.rate(12, currency: "ILS").contains("₪"), Fmt.rate(12, currency: "ILS"))
    }

    /// Ставка с ночной надбавкой — «100% + 20%» (I3).
    func testPercentWithNightPremium() {
        XCTAssertEqual(Fmt.percent(125), "125%")
        XCTAssertEqual(Fmt.percent(100, night: 20), "100% + 20%")
        XCTAssertEqual(Fmt.percent(100, night: 0), "100%")
    }

    func testRateDropsZeroFraction() {
        XCTAssertEqual(plain(Fmt.rate(45)), "45 ₪")
        XCTAssertEqual(plain(Fmt.rate(Decimal(string: "56.25")!)), "56,25 ₪")
    }

    func testRateKeepsAgorot() {
        XCTAssertEqual(plain(Fmt.rate(Decimal(string: "35.40")!)), "35,40 ₪")
    }

    func testHoursShowTwoDecimals() {
        XCTAssertEqual(Fmt.hours(39), "0,65 ч")
        XCTAssertEqual(Fmt.hours(516), "8,6 ч")
    }

    /// Иврит: локаль he_IL — точка в дробях, запятая в тысячах, ₪ после числа, месяцы и дни недели на иврите.
    func testHebrewFormats() {
        L10n.language = .he
        Fmt.apply(language: .he)
        /// Без знаков направления письма, которые локаль ставит вокруг суммы.
        func bare(_ text: String) -> String {
            plain(text).replacingOccurrences(of: "\u{200F}", with: "").replacingOccurrences(of: "\u{200E}", with: "")
        }
        let money = bare(Fmt.money(Decimal(string: "1234.56")!))
        XCTAssertTrue(money.contains("1,234.56"), money)
        XCTAssertTrue(money.hasSuffix("₪"), money)
        XCTAssertEqual(Fmt.number(Decimal(string: "8.6")!), "8.6")
        XCTAssertEqual(Fmt.hours(516), "8.6 ש׳")
        XCTAssertEqual(Fmt.percent(100, night: 20), "100% + 20%")
        let c = IsraelCalendar.shared
        XCTAssertEqual(Fmt.month(YearMonth(year: 2026, month: 12)), "דצמבר 2026")
        XCTAssertEqual(Fmt.time(c.date(2026, 12, 2, 8, 30)), "08:30")
        XCTAssertEqual(Fmt.day(c.date(2026, 12, 2, 0, 30)), "יום רביעי, 2 בדצמבר")
        XCTAssertEqual(Fmt.shortDay(c.date(2026, 12, 2, 0, 30)), "2 בדצמבר")
        XCTAssertEqual(Fmt.fullDay(c.date(2026, 12, 2, 0, 30)), "2 בדצמבר 2026")
        XCTAssertTrue(Fmt.weekday(c.date(2026, 12, 2, 0, 30)).hasPrefix("ד"), Fmt.weekday(c.date(2026, 12, 2, 0, 30)))
        // Обратно на русский — прежние шаблоны дат.
        Fmt.apply(language: .ru)
        XCTAssertEqual(Fmt.day(c.date(2026, 12, 2, 0, 30)), "Среда, 2 декабря")
        XCTAssertEqual(Fmt.weekday(c.date(2026, 12, 2, 0, 30)), "СР")
    }

    /// Симулятор CI живёт по UTC: даты всё равно показываются по времени Израиля, как и считаются.
    func testDatesUseIsraelTime() {
        let c = IsraelCalendar.shared
        XCTAssertEqual(Fmt.month(YearMonth(year: 2026, month: 12)), "Декабрь 2026")
        XCTAssertEqual(Fmt.time(c.date(2026, 12, 2, 8, 30)), "08:30")
        XCTAssertEqual(Fmt.day(c.date(2026, 12, 2, 0, 30)), "Среда, 2 декабря")
        XCTAssertEqual(Fmt.weekday(c.date(2026, 12, 2, 0, 30)), "СР")
    }
}
