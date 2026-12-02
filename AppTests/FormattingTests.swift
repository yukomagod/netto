import XCTest
import NettoCore
@testable import Netto

final class FormattingTests: XCTestCase {
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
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

    /// Симулятор CI живёт по UTC: даты всё равно показываются по времени Израиля, как и считаются.
    func testDatesUseIsraelTime() {
        let c = IsraelCalendar.shared
        XCTAssertEqual(Fmt.month(YearMonth(year: 2026, month: 12)), "Декабрь 2026")
        XCTAssertEqual(Fmt.time(c.date(2026, 12, 2, 8, 30)), "08:30")
        XCTAssertEqual(Fmt.day(c.date(2026, 12, 2, 0, 30)), "Среда, 2 декабря")
        XCTAssertEqual(Fmt.weekday(c.date(2026, 12, 2, 0, 30)), "СР")
    }
}
