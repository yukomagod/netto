import XCTest
@testable import NettoCore

final class ShiftAverageTests: XCTestCase {
    let c = IsraelCalendar.shared

    /// Время без перерывов; идущая смена и другой месяц не считаются.
    func testAverageShiftOfAMonth() {
        let shifts = [
            Shift.manual(start: c.date(2026, 3, 2, 8, 0), end: c.date(2026, 3, 2, 16, 0), breakMinutes: 0),
            Shift.manual(start: c.date(2026, 3, 3, 8, 0), end: c.date(2026, 3, 3, 12, 0), breakMinutes: 30),
            Shift(start: c.date(2026, 3, 4, 8, 0), end: nil),
            Shift.manual(start: c.date(2026, 4, 4, 8, 0), end: c.date(2026, 4, 4, 9, 0), breakMinutes: 0)
        ]
        let march = ShiftAverage.of(shifts, in: YearMonth(year: 2026, month: 3), calendar: c)
        XCTAssertEqual(march.count, 2)
        XCTAssertEqual(march.averageSeconds, 345 * 60, "(480 + 210) / 2 минут")
        XCTAssertNil(ShiftAverage.of(shifts, in: YearMonth(year: 2026, month: 5), calendar: c).averageSeconds)
        // Год 2026: те же две смены марта и одна апрельская на час: (480 + 210 + 60) / 3 = 250 минут.
        XCTAssertEqual(ShiftAverage.of(shifts, inYear: 2026, calendar: c).averageSeconds, 250 * 60)
        XCTAssertNil(ShiftAverage.of(shifts, inYear: 2025, calendar: c).averageSeconds)
    }
}
