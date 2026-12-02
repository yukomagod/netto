import XCTest
@testable import NettoCore

final class MonthCalculatorTests: XCTestCase {
    let c = IsraelCalendar.shared
    let november = YearMonth(year: 2026, month: 11)

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    private func baseData() -> AppData {
        var job = JobRules(hourlyRate: 45)
        job.travel = .perWorkDay(20)
        var data = AppData(job: job)
        data.shifts = [
            Shift.manual(start: c.date(2026, 11, 8, 8, 0), end: c.date(2026, 11, 8, 17, 0), breakMinutes: 30),
            Shift.manual(start: c.date(2026, 11, 9, 8, 0), end: c.date(2026, 11, 9, 17, 30), breakMinutes: 30),
            Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 19, 30), breakMinutes: 30),
            Shift.manual(start: c.date(2026, 11, 14, 10, 0), end: c.date(2026, 11, 14, 18, 0), breakMinutes: 30)
        ]
        return data
    }

    private func amount(_ result: MonthResult, _ category: PayCategory) -> Decimal? {
        result.lines.first { $0.category == category }?.amount
    }

    func testNovemberExample() {
        let r = MonthCalculator.calculate(month: november, data: baseData(), now: c.date(2026, 12, 1), calendar: c)
        XCTAssertEqual(amount(r, .base), d("1156.50"))
        XCTAssertEqual(amount(r, .ot125), d("135.00"))
        XCTAssertEqual(amount(r, .ot150), d("27.00"))
        XCTAssertEqual(amount(r, .rest150), d("506.25"))
        XCTAssertEqual(amount(r, .travel), d("80.00"))
        XCTAssertEqual(r.gross, d("1904.75"))
        XCTAssertEqual(r.pensionBase, d("1494.00"))
        XCTAssertEqual(r.deductions.incomeTax, 0)
        XCTAssertEqual(r.deductions.bituachLeumi, d("19.81"))
        XCTAssertEqual(r.deductions.health, d("61.52"))
        XCTAssertEqual(r.deductions.pensionEmployee, d("89.64"))
        XCTAssertEqual(r.net, d("1733.78"))
        XCTAssertEqual(r.employer.pension, d("97.11"))
    }

    func testShiftCrossingMonthEndCountsInStartMonth() {
        var data = AppData(job: JobRules(hourlyRate: 45))
        data.shifts = [Shift.manual(start: c.date(2026, 11, 30, 22, 0), end: c.date(2026, 12, 1, 6, 0), breakMinutes: 0)]
        let nov = MonthCalculator.calculate(month: november, data: data, now: c.date(2026, 12, 2), calendar: c)
        let dec = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 12), data: data, now: c.date(2026, 12, 2), calendar: c)
        XCTAssertEqual(nov.lines.first { $0.category == .base }?.minutes, 420)
        XCTAssertTrue(dec.lines.isEmpty)
    }

    func testPensionWaiting() {
        var data = baseData()
        data.job.employmentStart = c.date(2026, 5, 1)
        let october = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 10), data: data, now: c.date(2026, 12, 1), calendar: c)
        let nov = MonthCalculator.calculate(month: november, data: data, now: c.date(2026, 12, 1), calendar: c)
        XCTAssertFalse(october.pensionActive)
        XCTAssertTrue(nov.pensionActive)
    }

    func testCustomOvertimePercents() {
        var data = AppData(job: JobRules(hourlyRate: 45))
        data.job.overtimeTiers = [OvertimeTier(afterMinutes: 516, percent: 140), OvertimeTier(afterMinutes: 636, percent: 175)]
        data.shifts = [Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 19, 30), breakMinutes: 30)]
        let r = MonthCalculator.calculate(month: november, data: data, now: c.date(2026, 12, 1), calendar: c)
        XCTAssertEqual(amount(r, .ot125), d("126.00"))
        XCTAssertEqual(amount(r, .ot150), d("31.50"))
        XCTAssertEqual(r.lines.first { $0.category == .ot125 }?.title, "Переработка 140%")
    }

    func testNonIsraeliTax() {
        var data = baseData()
        data.tax.applyIsraeliTax = false
        let r = MonthCalculator.calculate(month: november, data: data, now: c.date(2026, 12, 1), calendar: c)
        XCTAssertEqual(r.net, r.gross)
    }

    private func runningShift(from start: Date) -> Shift {
        Shift(start: start, end: nil, source: .timer, updatedAt: start)
    }

    func testGoalHours() {
        let job = JobRules(hourlyRate: 45)
        let shift = runningShift(from: c.date(2026, 11, 12, 8, 0))
        XCTAssertEqual(ShiftProjection.goalReachedAt(shift, rules: job, now: c.date(2026, 11, 12, 10, 0), calendar: c),
                       c.date(2026, 11, 12, 16, 36))
    }

    func testGoalMoney() {
        var job = JobRules(hourlyRate: 45)
        job.dailyGoal = .money(450)
        let shift = runningShift(from: c.date(2026, 11, 12, 8, 0))
        XCTAssertEqual(ShiftProjection.goalReachedAt(shift, rules: job, now: c.date(2026, 11, 12, 10, 0), calendar: c),
                       c.date(2026, 11, 12, 17, 44))
    }

    func testEarnedSoFar() {
        let job = JobRules(hourlyRate: 45)
        let shift = runningShift(from: c.date(2026, 11, 12, 8, 0))
        XCTAssertEqual(ShiftProjection.earned(shift, rules: job, now: c.date(2026, 11, 12, 17, 6), calendar: c), d("415.13"))
    }
}
