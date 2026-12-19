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

    /// Работает только по воскресеньям: к 16 ноября три смены, впереди ещё два воскресенья — всего пять, а не шесть по темпу.
    func testScheduleBasedForecastCountsOnlyWorkdaysAhead() {
        var shifts: [Shift] = []
        for (m, d) in [(10, 4), (10, 11), (10, 18), (10, 25), (11, 1), (11, 8), (11, 15)] {
            shifts.append(.manual(start: c.date(2026, m, d, 8, 0), end: c.date(2026, m, d, 16, 0), breakMinutes: 0))
        }
        let now = c.date(2026, 11, 16, 0, 0)
        XCTAssertEqual(MonthForecast.total(soFar: 3000, month: november, now: now, shifts: shifts, calendar: c), 5000)
        XCTAssertEqual(MonthForecast.total(soFar: 3000, month: november, now: now, calendar: c), 6000, "по одному темпу вышло бы больше")
    }

    func testShortHistoryFallsBackToPace() {
        let shifts = [Shift.manual(start: c.date(2026, 11, 8, 8, 0), end: c.date(2026, 11, 8, 16, 0), breakMinutes: 0)]
        let now = c.date(2026, 11, 16, 0, 0)
        XCTAssertEqual(MonthForecast.total(soFar: 1000, month: november, now: now, shifts: shifts, calendar: c), 2000)
    }

    /// Те же воскресенья, но 22-е — выходной: впереди остаётся одно воскресенье, итого четыре смены.
    func testPlannedDayOffIsNotExpected() {
        var shifts: [Shift] = []
        for (m, d) in [(10, 4), (10, 11), (10, 18), (10, 25), (11, 1), (11, 8), (11, 15)] {
            shifts.append(.manual(start: c.date(2026, m, d, 8, 0), end: c.date(2026, m, d, 16, 0), breakMinutes: 0))
        }
        let now = c.date(2026, 11, 16, 0, 0)
        let forecast = MonthForecast.total(soFar: 3000, month: november, now: now, shifts: shifts,
                                           daysOff: [c.date(2026, 11, 22)], calendar: c)
        XCTAssertEqual(forecast, 4000)
    }
}
