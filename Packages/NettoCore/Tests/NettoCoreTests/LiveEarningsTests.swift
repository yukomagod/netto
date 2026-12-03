import XCTest
@testable import NettoCore

/// Счётчик «Заработано»: каждую секунду или по полным минутам.
final class LiveEarningsTests: XCTestCase {
    let c = IsraelCalendar.shared
    let job = JobRules(hourlyRate: 45) // 0,75 ₪ в минуту

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    private func running(from start: Date, breaks: [BreakPeriod] = []) -> Shift {
        Shift(start: start, end: nil, breaks: breaks, source: .timer, updatedAt: start)
    }

    private func live(_ shift: Shift, _ now: Date, _ display: EarningsDisplay) -> Decimal {
        ShiftProjection.earnedLive(shift, rules: job, now: now, calendar: c, display: display)
    }

    func testPerSecondAddsTheRunningMinute() {
        let shift = running(from: c.date(2026, 11, 12, 8, 0))
        let now = c.date(2026, 11, 12, 8, 10).addingTimeInterval(30)
        XCTAssertEqual(live(shift, now, .perMinute), d("7.5"))
        XCTAssertEqual(live(shift, now, .perSecond), d("7.88"))
    }

    func testPerSecondMatchesPayOnMinuteBoundary() {
        let shift = running(from: c.date(2026, 11, 12, 8, 0))
        let now = c.date(2026, 11, 12, 8, 10)
        XCTAssertEqual(live(shift, now, .perSecond), d("7.5"))
        XCTAssertEqual(live(shift, now, .perSecond), ShiftProjection.earned(shift, rules: job, now: now, calendar: c))
    }

    func testPerSecondStandsStillOnBreak() {
        let shift = running(from: c.date(2026, 11, 12, 8, 0), breaks: [BreakPeriod(start: c.date(2026, 11, 12, 8, 5))])
        let now = c.date(2026, 11, 12, 8, 10).addingTimeInterval(30)
        XCTAssertEqual(live(shift, now, .perSecond), d("3.75"))
    }

    func testPerSecondUsesOvertimeRate() {
        // 06:00–14:40:30: 516 мин по 100% + 4 мин по 125%, идёт пятая минута переработки.
        let shift = running(from: c.date(2026, 11, 12, 6, 0))
        let now = c.date(2026, 11, 12, 14, 40).addingTimeInterval(30)
        XCTAssertEqual(live(shift, now, .perMinute), d("390.75"))
        XCTAssertEqual(live(shift, now, .perSecond), d("391.22"))
    }

    func testClosedShiftIsExact() {
        let start = c.date(2026, 11, 12, 8, 0)
        let shift = Shift(start: start, end: c.date(2026, 11, 12, 8, 10), source: .timer, updatedAt: start)
        XCTAssertEqual(live(shift, c.date(2026, 11, 12, 9, 0).addingTimeInterval(30), .perSecond), d("7.5"))
    }

    func testOldSettingsFileDefaultsToPerSecond() throws {
        let json = #"{"currencyCode":"ILS","onboardingDone":true}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.earningsDisplay, .perSecond)
        XCTAssertTrue(settings.onboardingDone)
        var changed = settings
        changed.earningsDisplay = .perMinute
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(changed))
        XCTAssertEqual(again, changed)
    }

    /// Карточка месяца во время смены тикает вместе с «Заработано»: часы и брутто — с долей идущей минуты,
    /// на руки растёт меньше брутто (налоги); на границе минуты — ровно расчёт месяца.
    func testMonthTicksWithTheRunningMinute() {
        let rules = JobRules(hourlyRate: 60) // 1 ₪ в минуту
        let shift = running(from: c.date(2026, 11, 12, 8, 0))
        let data = AppData(job: rules, shifts: [shift])
        let month = YearMonth(year: 2026, month: 11)
        let now = c.date(2026, 11, 12, 10, 0).addingTimeInterval(30)
        let result = MonthCalculator.calculate(month: month, data: data, now: now, calendar: c)
        let status = ShiftProjection.status(shift, among: [shift], rules: rules, now: now, calendar: c, display: .perSecond)
        let live = result.live(minuteMoney: status.live - status.earned, minuteShare: d("0.5"))
        XCTAssertEqual(live.minutes, Decimal(result.paidMinutes) + d("0.5"))
        XCTAssertEqual(live.gross, result.gross + d("0.5"))
        XCTAssertGreaterThan(live.net, result.net)
        XCTAssertLessThan(live.net, result.net + d("0.5"), "на руки растёт меньше брутто: налоги")
        let next = MonthCalculator.calculate(month: month, data: data, now: c.date(2026, 11, 12, 10, 1), calendar: c)
        XCTAssertEqual(next.gross, result.gross + 1, "на границе минуты — ровно расчёт месяца")
    }

    /// Экран «Зарплата» во время смены: деньги идущей минуты — в строку её ставки и в брутто, на руки растёт
    /// в доле месяца; строки по-прежнему складываются в брутто; на перерыве — месяц как есть.
    func testLivingMonthAddsTheRunningMinuteToItsLine() {
        let rules = JobRules(hourlyRate: 60)
        let shift = running(from: c.date(2026, 11, 12, 8, 0))
        let data = AppData(job: rules, shifts: [shift])
        let month = YearMonth(year: 2026, month: 11)
        let now = c.date(2026, 11, 12, 10, 0).addingTimeInterval(30)
        let result = MonthCalculator.calculate(month: month, data: data, now: now, calendar: c)
        let status = ShiftProjection.status(shift, among: [shift], rules: rules, now: now, calendar: c, display: .perSecond)
        let living = result.living(minuteMoney: status.live - status.earned, category: status.current, rules: rules)
        XCTAssertEqual(living.gross, result.gross + d("0.5"))
        XCTAssertEqual(living.lines.reduce(Decimal(0)) { $0 + $1.amount }, living.gross, "строки складываются в брутто")
        XCTAssertGreaterThan(living.net, result.net)
        XCTAssertLessThan(living.net, result.net + d("0.5"))
        XCTAssertEqual(result.living(minuteMoney: d("0.5"), category: nil, rules: rules), result, "перерыв — месяц как есть")
    }

    /// Первая минута смены в месяце: строки её ставки ещё нет — деньги всё равно идут в брутто и «на руки»,
    /// строка появляется с нулём минут, строки складываются в брутто.
    func testLivingMonthAddsALineForTheFirstMinute() {
        let rules = JobRules(hourlyRate: 60)
        let shift = running(from: c.date(2026, 11, 12, 8, 0))
        var data = AppData(job: rules, shifts: [shift])
        let month = YearMonth(year: 2026, month: 11)
        data.extras = [MonthExtra(month: month, title: "", amount: 100, kind: .bonus)]
        let result = MonthCalculator.calculate(month: month, data: data, now: c.date(2026, 11, 12, 8, 0), calendar: c)
        XCTAssertFalse(result.lines.contains { $0.category == .base }, "полных минут ещё нет")
        let living = result.living(minuteMoney: d("0.5"), category: .base, rules: rules)
        XCTAssertEqual(living.gross, result.gross + d("0.5"))
        XCTAssertGreaterThan(living.net, result.net)
        XCTAssertEqual(living.lines.reduce(Decimal(0)) { $0 + $1.amount }, living.gross, "строки складываются в брутто")
        XCTAssertEqual(living.lines.first?.category, .base, "строка ставки — перед доплатами")
        XCTAssertEqual(living.lines.first?.minutes, 0)
        XCTAssertEqual(living.lines.first?.amount, d("0.5"))
        XCTAssertEqual(living.lines.first?.percent, 100)
        XCTAssertEqual(result.living(minuteMoney: d("0.5"), category: .travel, rules: rules), result,
                       "ставки без процента нет — месяц как есть")
    }
}
