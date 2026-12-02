import XCTest
@testable import NettoCore

/// Смена в контексте дня и недели: суммы сходятся с месяцем, ставка «сейчас» и её следующая смена.
final class ShiftStatusTests: XCTestCase {
    let c = IsraelCalendar.shared
    let job = JobRules(hourlyRate: 45)

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    private func running(from start: Date) -> Shift {
        Shift(start: start, end: nil, source: .timer, updatedAt: start)
    }

    /// 08:00–17:00 без перерыва: 516 мин по 100% и 24 мин по 125%.
    private func fullDay(_ day: Int) -> Shift {
        Shift.manual(start: c.date(2026, 11, day, 8, 0), end: c.date(2026, 11, day, 17, 0), breakMinutes: 0)
    }

    func testShiftAmountsAddUpToMonthGross() {
        var data = AppData(job: job)
        data.job.travel = .none
        data.shifts = (8...12).map(fullDay) // вс–чт, 45 ч: последний час недели — переработка
        let now = c.date(2026, 12, 1)
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 11), data: data, now: now, calendar: c)
        let amounts = data.shifts.map {
            ShiftProjection.earned($0, among: data.shifts, rules: data.job, now: now, calendar: c)
        }
        XCTAssertEqual(amounts.first, d("409.5"))
        XCTAssertEqual(amounts.last, d("420.75"))
        XCTAssertEqual(amounts.reduce(Decimal(0), +), result.gross)
    }

    func testRateOnShabbatIsRestRate() {
        let shift = running(from: c.date(2026, 11, 14, 10, 0))
        let now = c.date(2026, 11, 14, 10, 30).addingTimeInterval(30)
        XCTAssertEqual(ShiftProjection.status(shift, among: [shift], rules: job, now: now, calendar: c).current, .rest150)
    }

    func testNextChangeIsDailyOvertime() {
        let shift = running(from: c.date(2026, 11, 12, 8, 0))
        let now = c.date(2026, 11, 12, 9, 0).addingTimeInterval(30)
        let status = ShiftProjection.status(shift, among: [shift], rules: job, now: now, calendar: c)
        XCTAssertEqual(status.current, .base)
        XCTAssertEqual(status.nextChange, RateChange(at: c.date(2026, 11, 12, 16, 36), category: .ot125))
    }

    func testNextChangeIsShabbatOnFriday() {
        let shift = running(from: c.date(2026, 11, 13, 8, 0))
        let now = c.date(2026, 11, 13, 9, 0).addingTimeInterval(30)
        let status = ShiftProjection.status(shift, among: [shift], rules: job, now: now, calendar: c)
        XCTAssertEqual(status.nextChange, RateChange(at: c.date(2026, 11, 13, 16, 0), category: .rest150))
    }

    func testWeeklyOvertimeShowsOnToday() {
        let shift = running(from: c.date(2026, 11, 12, 8, 0))
        let now = c.date(2026, 11, 12, 9, 0).addingTimeInterval(30)
        let status = ShiftProjection.status(shift, among: (8...11).map(fullDay) + [shift], rules: job, now: now, calendar: c)
        XCTAssertEqual(status.current, .base)
        XCTAssertEqual(status.nextChange, RateChange(at: c.date(2026, 11, 12, 15, 36), category: .ot125))
    }

    func testBreakHasNoCurrentRate() {
        var shift = running(from: c.date(2026, 11, 12, 8, 0))
        shift.breaks = [BreakPeriod(start: c.date(2026, 11, 12, 9, 0))]
        let status = ShiftProjection.status(shift, among: [shift], rules: job, now: c.date(2026, 11, 12, 9, 10), calendar: c)
        XCTAssertNil(status.current)
        XCTAssertEqual(status.earned, d("45"))
    }
}
