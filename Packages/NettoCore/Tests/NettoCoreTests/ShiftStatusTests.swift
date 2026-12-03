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

    /// Вечерняя смена с 15:00: в 00:00 набираются 2 ч ночи — день становится ночной сменой (норма 7 ч), и с этой минуты
    /// ставка 150%. Подсказка «Ставка станет…» должна это знать, а не ждать 01:36 по дневной норме.
    func testNightFlipPredictsTheRateAfterMidnight() {
        var rules = job
        rules.nightRule = true
        let shift = running(from: c.date(2026, 11, 12, 15, 0))
        let now = c.date(2026, 11, 12, 23, 40).addingTimeInterval(30)
        let status = ShiftProjection.status(shift, among: [shift], rules: rules, now: now, calendar: c)
        XCTAssertEqual(status.current, .ot125)
        XCTAssertEqual(status.nextChange, RateChange(at: c.date(2026, 11, 13, 0, 0), category: .ot150))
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

    /// Украина ночью: ставка идущей минуты — обычная, надбавка +20% отдельно («100% + 20%»), а не «20%».
    func testUkrainianNightRateIsBasePlusPremium() {
        let rules = Country.lawRules(.ukraine, state: nil, hourlyRate: 100)
        let shift = running(from: c.date(2026, 11, 12, 21, 0))
        let now = c.date(2026, 11, 12, 22, 30).addingTimeInterval(30)
        for _ in 0..<5 { // ничья «обычные ↔ надбавка» раньше решалась порядком словаря — проверяем несколько раз
            let status = ShiftProjection.status(shift, among: [shift], rules: rules, now: now, calendar: c)
            XCTAssertEqual(status.current, .base)
            XCTAssertEqual(status.nightPremium, 20)
        }
        let day = ShiftProjection.status(shift, among: [shift], rules: rules, now: c.date(2026, 11, 12, 21, 30), calendar: c)
        XCTAssertNil(day.nightPremium)
    }

    /// Начало ночных часов при ночной надбавке — тоже смена ставки.
    func testNightStartIsARateChange() {
        let rules = Country.lawRules(.ukraine, state: nil, hourlyRate: 100)
        let shift = running(from: c.date(2026, 11, 12, 16, 0))
        let now = c.date(2026, 11, 12, 17, 0).addingTimeInterval(30)
        let status = ShiftProjection.status(shift, among: [shift], rules: rules, now: now, calendar: c)
        XCTAssertEqual(status.current, .base)
        XCTAssertNil(status.nightPremium)
        XCTAssertEqual(status.nextChange, RateChange(at: c.date(2026, 11, 12, 22, 0), category: .base, nightPremium: true))
    }

    /// Цель в деньгах учитывает ночную надбавку.
    func testMoneyGoalCountsNightPremium() {
        var rules = Country.lawRules(.ukraine, state: nil, hourlyRate: 60) // 1 ₴ в минуту, ночью ещё 0,2 ₴
        rules.dailyGoal = .money(240)
        let shift = running(from: c.date(2026, 11, 12, 20, 0))
        // 20:00–22:00 — 120 ₴, дальше по 1,2 ₴ в минуту: ещё 120 ₴ за 100 минут.
        XCTAssertEqual(ShiftProjection.goalReachedAt(shift, rules: rules, now: c.date(2026, 11, 12, 20, 0), calendar: c),
                       c.date(2026, 11, 12, 23, 40))
    }

    func testBreakHasNoCurrentRate() {
        var shift = running(from: c.date(2026, 11, 12, 8, 0))
        shift.breaks = [BreakPeriod(start: c.date(2026, 11, 12, 9, 0))]
        let status = ShiftProjection.status(shift, among: [shift], rules: job, now: c.date(2026, 11, 12, 9, 10), calendar: c)
        XCTAssertNil(status.current)
        XCTAssertEqual(status.earned, d("45"))
    }
}
