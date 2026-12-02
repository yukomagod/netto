import XCTest
@testable import NettoCore

final class PaidMinutesTests: XCTestCase {
    let c = IsraelCalendar.shared

    func testSimpleShiftWithCentredBreak() {
        let shift = Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 19, 30), breakMinutes: 30)
        let minutes = PaidMinutes.minuteStarts(of: shift, now: c.date(2026, 11, 13))
        XCTAssertEqual(minutes.count, 660)
        XCTAssertFalse(minutes.contains(c.date(2026, 11, 12, 13, 30)))
        XCTAssertTrue(minutes.contains(c.date(2026, 11, 12, 13, 29)))
    }

    func testSpringForwardNight() {
        let shift = Shift.manual(start: c.date(2026, 3, 26, 22, 0), end: c.date(2026, 3, 27, 6, 0), breakMinutes: 0)
        XCTAssertEqual(PaidMinutes.minuteStarts(of: shift, now: c.date(2026, 3, 28)).count, 420)
    }

    func testFallBackNight() {
        let shift = Shift.manual(start: c.date(2026, 10, 24, 22, 0), end: c.date(2026, 10, 25, 6, 0), breakMinutes: 0)
        XCTAssertEqual(PaidMinutes.minuteStarts(of: shift, now: c.date(2026, 10, 26)).count, 540)
    }

    func testActiveShiftCountsToNow() {
        var shift = Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 9, 0), breakMinutes: 0)
        shift.end = nil
        XCTAssertEqual(PaidMinutes.minuteStarts(of: shift, now: c.date(2026, 11, 12, 10, 15)).count, 135)
    }

    func testWorkDayOfMidnightCrossing() {
        XCTAssertEqual(c.workDay(of: c.date(2026, 11, 10, 23, 0)), c.date(2026, 11, 10))
        XCTAssertEqual(c.weekday(c.date(2026, 11, 14)), 7)
    }
}
