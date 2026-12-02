import XCTest
@testable import NettoCore

final class RestWindowTests: XCTestCase {
    let c = IsraelCalendar.shared

    private func windows(holidays: Bool = true) -> RestWindows {
        RestWindows(rule: .fixed(fridayFromMinute: 960, saturdayToMinute: 1140), holidaysAsRest: holidays, calendar: c)
    }

    func testShabbatBoundaries() {
        let w = windows()
        XCTAssertFalse(w.isRest(c.date(2026, 11, 20, 15, 59)))
        XCTAssertTrue(w.isRest(c.date(2026, 11, 20, 16, 0)))
        XCTAssertTrue(w.isRest(c.date(2026, 11, 21, 18, 59)))
        XCTAssertFalse(w.isRest(c.date(2026, 11, 21, 19, 0)))
    }

    func testYomKippurWindow() {
        let w = windows()
        XCTAssertFalse(w.isRest(c.date(2026, 9, 20, 15, 59)))
        XCTAssertTrue(w.isRest(c.date(2026, 9, 20, 16, 0)))
        XCTAssertTrue(w.isRest(c.date(2026, 9, 21, 18, 59)))
        XCTAssertFalse(w.isRest(c.date(2026, 9, 21, 19, 0)))
    }

    func testRoshHashanaJoinsShabbat() {
        let w = windows()
        XCTAssertTrue(w.isRest(c.date(2026, 9, 13, 12, 0)))
        XCTAssertFalse(w.isRest(c.date(2026, 9, 13, 19, 30)))
    }

    func testHolidaysOff() {
        XCTAssertFalse(windows(holidays: false).isRest(c.date(2026, 9, 21, 10, 0)))
    }

    func testNightNeedsTwoHours() {
        func paid(_ h1: Int, _ m1: Int, _ h2: Int, _ m2: Int, endNextDay: Bool = false) -> [Date] {
            let shift = Shift.manual(start: c.date(2026, 11, 10, h1, m1),
                                     end: c.date(2026, 11, endNextDay ? 11 : 10, h2, m2),
                                     breakMinutes: 0)
            return PaidMinutes.minuteStarts(of: shift, now: c.date(2026, 11, 12))
        }
        XCTAssertFalse(NightRule.isNightShift(paid(20, 30, 22, 59), calendar: c))
        XCTAssertFalse(NightRule.isNightShift(paid(21, 0, 23, 59), calendar: c))
        XCTAssertTrue(NightRule.isNightShift(paid(21, 0, 0, 0, endNextDay: true), calendar: c))
    }
}
