import XCTest
@testable import NettoCore

final class MonthForecastTests: XCTestCase {
    let c = IsraelCalendar.shared
    let november = YearMonth(year: 2026, month: 11)

    /// Прошла ровно половина ноября (15 из 30 суток) — набранное удваивается.
    func testHalfwayDoublesTheAmount() {
        let forecast = MonthForecast.total(soFar: 1000, month: november, now: c.date(2026, 11, 16, 0, 0), calendar: c)
        XCTAssertEqual(forecast, 2000)
    }

    func testTooEarlyAndOtherMonthsAndZeroGiveNothing() {
        XCTAssertNil(MonthForecast.total(soFar: 100, month: november, now: c.date(2026, 11, 3, 12, 0), calendar: c), "ещё нет 15% месяца")
        XCTAssertNil(MonthForecast.total(soFar: 1000, month: november, now: c.date(2026, 12, 2, 12, 0), calendar: c), "месяц уже прошёл")
        XCTAssertNil(MonthForecast.total(soFar: 1000, month: YearMonth(year: 2026, month: 12), now: c.date(2026, 11, 20, 12, 0), calendar: c), "месяц ещё не начался")
        XCTAssertNil(MonthForecast.total(soFar: 0, month: november, now: c.date(2026, 11, 16, 0, 0), calendar: c))
    }
}
