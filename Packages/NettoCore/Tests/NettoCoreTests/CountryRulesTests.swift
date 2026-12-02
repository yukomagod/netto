import XCTest
@testable import NettoCore

/// Правила переработок, выходных и ночных часов по странам. Неделя 8–14 ноября 2026: вс–сб.
final class CountryRulesTests: XCTestCase {
    let c = IsraelCalendar.shared

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    private func shift(_ day: Int, _ fromHour: Int, _ toHour: Int, nextDay: Bool = false) -> Shift {
        Shift.manual(start: c.date(2026, 11, day, fromHour), end: c.date(2026, 11, nextDay ? day + 1 : day, toHour), breakMinutes: 0)
    }

    private func earned(_ shift: Shift, _ rules: JobRules) -> Decimal {
        ShiftProjection.earned(shift, rules: rules, now: c.date(2026, 12, 1), calendar: c)
    }

    func testCurrencyPicksCountry() {
        XCTAssertEqual(Country.forCurrency("UAH"), .ukraine)
        XCTAssertEqual(Country.forCurrency("GBP"), .uk)
        XCTAssertEqual(Country.forCurrency("USD"), .usa)
        XCTAssertNil(Country.forCurrency("EUR"))
    }

    func testUkraineOvertimeIsDouble() {
        let rules = Country.lawRules(.ukraine, state: nil, hourlyRate: 100)
        XCTAssertEqual(earned(shift(12, 8, 18), rules), d("1200")) // 8 ч × 100 + 2 ч × 200
    }

    func testUkraineWeekendIsDouble() {
        let rules = Country.lawRules(.ukraine, state: nil, hourlyRate: 100)
        XCTAssertEqual(earned(shift(14, 10, 14), rules), d("800")) // суббота: 4 ч × 200
    }

    func testUkraineNightBonus() {
        let rules = Country.lawRules(.ukraine, state: nil, hourlyRate: 100)
        XCTAssertEqual(earned(shift(12, 20, 0, nextDay: true), rules), d("440")) // 4 ч × 100 + 2 ночных ч × 20
    }

    func testUSFederalWeeklyOvertime() {
        var data = AppData(job: Country.lawRules(.usa, state: nil, hourlyRate: 20))
        data.shifts = (9...13).map { shift($0, 8, 18) } // пн–пт по 10 ч = 50 ч
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 11), data: data,
                                               now: c.date(2026, 12, 1), calendar: c)
        XCTAssertEqual(result.gross, d("1100")) // 40 ч × 20 + 10 ч × 30
    }

    func testCaliforniaDailyOvertime() {
        let rules = Country.lawRules(.usa, state: .california, hourlyRate: 20)
        XCTAssertEqual(earned(shift(12, 7, 20), rules), d("320")) // 8 ч × 20 + 4 ч × 30 + 1 ч × 40
    }

    func testUKHasNoStatutoryPremiums() {
        let rules = Country.lawRules(.uk, state: nil, hourlyRate: 12)
        XCTAssertEqual(earned(shift(14, 8, 20), rules), d("144")) // суббота, 12 ч — всё по обычной ставке
    }

    /// Калифорния: 6 дней по 8 ч — 8 ч сверх 40 в неделю, и все по ×1,5 (недельная переработка не делится на ×1,5 и ×2).
    func testCaliforniaWeeklyOvertimeIsTimeAndHalf() {
        var data = AppData(job: Country.lawRules(.usa, state: .california, hourlyRate: 20))
        data.shifts = (9...14).map { shift($0, 8, 16) } // пн–сб по 8 ч = 48 ч
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 11), data: data,
                                               now: c.date(2026, 12, 1), calendar: c)
        XCTAssertEqual(result.gross, d("1040")) // 40 ч × 20 + 8 ч × 30
    }

    /// Украина: работа в субботу — «Выходной день», а не «Шабат и праздники».
    func testUkraineWeekendLineIsNotShabbat() {
        var data = AppData(job: Country.lawRules(.ukraine, state: nil, hourlyRate: 100))
        data.shifts = [shift(14, 10, 14)]
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 11), data: data,
                                               now: c.date(2026, 12, 1), calendar: c)
        let line = result.lines.first { $0.category == .rest150 }
        XCTAssertEqual(line?.title, "Выходной день 200%")
        XCTAssertEqual(line?.restIsWeekend, true)
        let israel = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 11),
                                               data: AppData(job: JobRules(hourlyRate: 45), shifts: [shift(14, 10, 14)]),
                                               now: c.date(2026, 12, 1), calendar: c)
        XCTAssertEqual(israel.lines.first { $0.category == .rest150 }?.restIsWeekend, false)
    }

    /// Обычный день и минимальная ставка страны — для цели, новой смены и приветственного экрана.
    func testCountryDefaults() {
        XCTAssertEqual(Country.israel.lawDayMinutes, 516)
        XCTAssertEqual(Country.ukraine.lawDayMinutes, 480)
        XCTAssertEqual(Country.uk.lawDayMinutes, 480)
        XCTAssertEqual(Country.usa.lawDayMinutes, 480)
        let december = YearMonth(year: 2026, month: 12)
        XCTAssertEqual(Country.israel.minimumHourly(state: nil, month: december), d("35.40"))
        XCTAssertEqual(Country.israel.minimumHourly(state: nil, month: YearMonth(year: 2026, month: 3)), d("34.32"))
        XCTAssertEqual(Country.ukraine.minimumHourly(state: nil, month: december), 52)
        XCTAssertEqual(Country.uk.minimumHourly(state: nil, month: december), d("12.71"))
        XCTAssertEqual(Country.usa.minimumHourly(state: nil, month: december), d("7.25"))
        XCTAssertEqual(Country.usa.minimumHourly(state: .california, month: december), d("16.90"))
        XCTAssertEqual(Country.usa.minimumHourly(state: .florida, month: YearMonth(year: 2026, month: 9)), 14)
        XCTAssertEqual(Country.usa.minimumHourly(state: .florida, month: december), 15)
    }

    func testAdoptingKeepsPersonalValues() {
        var job = JobRules(name: "Склад", hourlyRate: 50, dailyGoal: .hours(minutes: 540))
        job.position = "Кладовщик"
        let american = job.adopting(.usa, state: .california)
        XCTAssertEqual(american.jurisdiction, .usa)
        XCTAssertEqual(american.usState, .california)
        XCTAssertEqual(american.overtimeTiers.first, OvertimeTier(afterMinutes: 480, percent: 150))
        XCTAssertEqual(american.name, "Склад")
        XCTAssertEqual(american.position, "Кладовщик")
        XCTAssertEqual(american.hourlyRate, 50)
        XCTAssertEqual(american.dailyGoal, .hours(minutes: 540))
        let back = american.adopting(.israel)
        XCTAssertEqual(back.jurisdiction, .israel)
        XCTAssertNil(back.usState)
        XCTAssertEqual(back.overtimeTiers, OvertimeTier.law)
    }
}
