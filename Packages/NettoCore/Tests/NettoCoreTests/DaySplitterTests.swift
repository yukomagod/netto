import XCTest
@testable import NettoCore

final class DaySplitterTests: XCTestCase {
    let c = IsraelCalendar.shared

    private func rules(hashlama: Int = 0) -> JobRules {
        var r = JobRules(hourlyRate: 45)
        r.hashlamaMinMinutes = hashlama
        return r
    }

    private func daily(_ shifts: [Shift], _ r: JobRules) -> [DaySplit] {
        DaySplitter.split(shifts, rules: r, now: c.date(2026, 12, 31), calendar: c)
    }

    private func shift(_ y: Int, _ m: Int, _ d: Int, _ h1: Int, _ m1: Int,
                       to d2: Int, _ h2: Int, _ m2: Int, breakMinutes: Int = 0) -> Shift {
        Shift.manual(start: c.date(y, m, d, h1, m1), end: c.date(y, m, d2, h2, m2), breakMinutes: breakMinutes)
    }

    func testLongWeekday() {
        let days = daily([shift(2026, 11, 12, 8, 0, to: 12, 19, 30, breakMinutes: 30)], rules())
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days[0].minutes, [.base: 516, .ot125: 120, .ot150: 24])
    }

    func testShabbatOvertime() {
        let days = daily([shift(2026, 11, 14, 6, 0, to: 14, 18, 0)], rules())
        XCTAssertEqual(days[0].minutes, [.rest150: 516, .rest175: 120, .rest200: 84])
    }

    func testNightShiftNorm() {
        let days = daily([shift(2026, 11, 10, 22, 0, to: 11, 6, 0, breakMinutes: 30)], rules())
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days[0].minutes, [.base: 420, .ot125: 30])
        XCTAssertTrue(days[0].isNight)
        XCTAssertEqual(days[0].day, c.date(2026, 11, 10))
    }

    func testTwoShiftsSameDayCombine() {
        let days = daily([shift(2026, 11, 9, 6, 0, to: 9, 12, 0),
                          shift(2026, 11, 9, 14, 0, to: 9, 18, 0)], rules())
        XCTAssertEqual(days.count, 1)
        XCTAssertEqual(days[0].minutes, [.base: 516, .ot125: 84])
    }

    func testWeeklyOvertime() {
        let r = rules()
        let shifts = (15...19).map { shift(2026, 11, $0, 8, 0, to: $0, 16, 36) }
        let days = WeeklyOvertime.apply(daily(shifts, r), rules: r, calendar: c)
        XCTAssertEqual(days.count, 5)
        for day in days.prefix(4) {
            XCTAssertEqual(day.minutes, [.base: 516])
        }
        XCTAssertEqual(days[4].day, c.date(2026, 11, 19))
        XCTAssertEqual(days[4].minutes, [.base: 456, .ot125: 60])
    }

    func testCustomOvertimeThreshold() {
        var r = rules()
        r.overtimeTiers = [OvertimeTier(afterMinutes: 420, percent: 125), OvertimeTier(afterMinutes: 540, percent: 150)]
        let days = daily([shift(2026, 11, 13, 8, 0, to: 13, 16, 0)], r)
        XCTAssertEqual(days[0].minutes, [.base: 420, .ot125: 60])
    }

    func testDefaultTiersFollowTheLaw() {
        let r = JobRules(hourlyRate: 45)
        XCTAssertEqual(r.overtimeTiers, [OvertimeTier(afterMinutes: 516, percent: 125), OvertimeTier(afterMinutes: 636, percent: 150)])
    }

    func testHashlama() {
        let days = daily([shift(2026, 11, 16, 8, 0, to: 16, 10, 30)], rules(hashlama: 240))
        XCTAssertEqual(days[0].minutes, [.base: 150, .hashlama: 90])
    }

    /// «Начал и сразу закончил» (0 оплачиваемых минут) — минимальная оплата смены не положена: работы не было.
    func testZeroLengthShiftGetsNoMinimum() {
        let start = c.date(2026, 11, 16, 8, 0)
        let days = DaySplitter.split([Shift(start: start, end: start, source: .timer)], rules: rules(hashlama: 240),
                                     now: start, calendar: c)
        XCTAssertEqual(days.first?.minutes[.hashlama] ?? 0, 0)
    }

    /// Идущая смена, дошедшая до начала записанной вечерней, не считается поверх неё: 08:00–18:00 и 18:00–22:00 — 840 мин.
    func testRunningShiftStopsAtTheNextRecordedShift() {
        let running = Shift(start: c.date(2026, 12, 6, 8, 0), end: nil, source: .timer)
        let evening = Shift.manual(start: c.date(2026, 12, 6, 18, 0), end: c.date(2026, 12, 6, 22, 0), breakMinutes: 0)
        let days = DaySplitter.split([running, evening], rules: JobRules(hourlyRate: 45), now: c.date(2026, 12, 6, 20, 0),
                                     calendar: c)
        XCTAssertEqual(days.first?.minutes.values.reduce(0, +), 840)
    }
}
