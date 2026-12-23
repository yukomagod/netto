import XCTest
@testable import NettoCore

final class TaxTests: XCTestCase {
    let c = IsraelCalendar.shared

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    func testRound2HalfUp() {
        XCTAssertEqual(Money.round2(d("64.965")), d("64.97"))
        XCTAssertEqual(Money.amount(minutes: 450, rate: 45, percent: 150), d("506.25"))
    }

    func testTaxExample() {
        let p = LawParams.params(for: 2026).params
        let (ded, emp) = TaxCalculator.compute(taxable: d("10393.75"), pensionBase: 7560,
                                               pensionActive: true, profile: TaxProfile(), params: p)
        XCTAssertEqual(ded.incomeTax, d("491.49"))
        XCTAssertEqual(ded.bituachLeumi, d("268.46"))
        XCTAssertEqual(ded.health, d("387.92"))
        XCTAssertEqual(ded.pensionEmployee, d("453.60"))
        XCTAssertEqual(ded.pensionCredit, d("158.76"))
        XCTAssertEqual(emp.pension, d("491.40"))
        XCTAssertEqual(emp.severance, d("453.60"))
        XCTAssertEqual(emp.bituachLeumi, d("551.90"))
    }

    func testLowIncomeNoTax() {
        let p = LawParams.params(for: 2026).params
        let (ded, emp) = TaxCalculator.compute(taxable: 5000, pensionBase: 4500,
                                               pensionActive: false, profile: TaxProfile(), params: p)
        XCTAssertEqual(ded.incomeTax, 0)
        XCTAssertEqual(ded.bituachLeumi, d("52.00"))
        XCTAssertEqual(ded.health, d("161.50"))
        XCTAssertEqual(ded.pensionEmployee, 0)
        XCTAssertEqual(emp.bituachLeumi, d("225.50"))
    }

    func testPensionEligibility() {
        XCTAssertEqual(PensionEligibility.firstPensionMonth(employmentStart: c.date(2026, 5, 1), hadFundBefore: false, calendar: c),
                       YearMonth(year: 2026, month: 11))
        XCTAssertEqual(PensionEligibility.firstPensionMonth(employmentStart: c.date(2026, 5, 15), hadFundBefore: false, calendar: c),
                       YearMonth(year: 2026, month: 11))
        XCTAssertEqual(PensionEligibility.firstPensionMonth(employmentStart: c.date(2026, 5, 1), hadFundBefore: true, calendar: c),
                       YearMonth(year: 2026, month: 5))
    }

    /// Пенсия в месяце — один ответ для расчёта месяца и порога «без налога»: без даты начала — да,
    /// с датой — с первого пенсионного месяца, не в Израиле — нет.
    func testPensionIsActiveMatchesTheMonthCalculation() {
        var job = JobRules(hourlyRate: 45)
        let october = YearMonth(year: 2026, month: 10)
        let november = YearMonth(year: 2026, month: 11)
        XCTAssertTrue(PensionEligibility.isActive(in: october, rules: job, calendar: c))
        job.employmentStart = c.date(2026, 5, 15)
        XCTAssertFalse(PensionEligibility.isActive(in: october, rules: job, calendar: c))
        XCTAssertTrue(PensionEligibility.isActive(in: november, rules: job, calendar: c))
        for month in [october, november] {
            let result = MonthCalculator.calculate(month: month, data: AppData(job: job), now: c.date(2026, 12, 1), calendar: c)
            XCTAssertEqual(result.pensionActive, PensionEligibility.isActive(in: month, rules: job, calendar: c))
        }
        job.hadPensionFundBefore = true
        XCTAssertTrue(PensionEligibility.isActive(in: october, rules: job, calendar: c))
        XCTAssertFalse(PensionEligibility.isActive(in: november, rules: job.adopting(.uk), calendar: c))
    }

    func testFallback() {
        XCTAssertTrue(LawParams.params(for: 2027).isFallback)
        XCTAssertFalse(LawParams.params(for: 2026).isFallback)
        let p = LawParams.params(for: 2026).params
        XCTAssertEqual(p.minimumHourly(for: YearMonth(year: 2026, month: 3)), d("34.32"))
        XCTAssertEqual(p.minimumHourly(for: YearMonth(year: 2026, month: 4)), d("35.40"))
    }

    func testEveryFactHasHttpsSource() {
        let facts = LawParams.params(for: 2026).params.facts
        for fact in facts {
            XCTAssertFalse(fact.sources.isEmpty, fact.id)
            for source in fact.sources {
                XCTAssertEqual(source.url.scheme, "https", fact.id)
            }
        }
        for topic in LegalTopic.allCases {
            XCTAssertTrue(facts.contains { $0.topic == topic }, topic.rawValue)
        }
        let ids = Set(facts.map(\.id))
        for id in ["tax_brackets", "credit_point", "bl_health", "pension", "pension_credit", "minimum_wage",
                   "travel", "hours_overtime", "night", "rest_days", "holidays", "havraa", "sick", "vacation"] {
            XCTAssertTrue(ids.contains(id), id)
        }
    }

    /// Порог без подоходного налога 2026: 2,25 пункта × 242 ₪ = 544,50 ₪ гасят 10% до 5 445 ₪; с пенсией 6%
    /// (кредит 35% от взноса) — до 6 892 ₪; 2,75 пункта с пенсией — до 7 948 ₪. Чуть выше порога налог уже есть.
    func testTaxFreeGross() throws {
        let params = LawParams.params(for: 2026).params
        let men = TaxProfile()
        XCTAssertEqual(TaxCalculator.taxFreeGross(pensionActive: false, profile: men, params: params), 5445)
        let withPension = try XCTUnwrap(TaxCalculator.taxFreeGross(pensionActive: true, profile: men, params: params))
        XCTAssertEqual(withPension, 6892)
        let above = TaxCalculator.compute(taxable: withPension + 2, pensionBase: withPension + 2, pensionActive: true,
                                          profile: men, params: params).0.incomeTax
        XCTAssertGreaterThan(above, 0)
        let women = TaxProfile(creditPoints: Decimal(string: "2.75")!)
        XCTAssertEqual(TaxCalculator.taxFreeGross(pensionActive: true, profile: women, params: params), 7948)
        XCTAssertNil(TaxCalculator.taxFreeGross(pensionActive: true, profile: TaxProfile(applyIsraeliTax: false),
                                                params: params))
    }

    /// Налогооблагаемая база ниже нуля (отрицательная доплата) — Битуах Леуми и здоровье ноль, а не минус.
    func testNegativeTaxableHasNoNegativeContributions() {
        let (ded, _) = TaxCalculator.compute(taxable: -1000, pensionBase: 0, pensionActive: false, profile: TaxProfile(),
                                             params: LawParams.params(for: 2026).params)
        XCTAssertEqual(ded.bituachLeumi, 0)
        XCTAssertEqual(ded.health, 0)
    }

    /// Возраст: мужчинам пенсия с 21 года, женщинам с 20 — с месяца дня рождения, и не раньше, чем по стажу.
    func testPensionStartsAtTheAgeForTheSex() {
        var job = JobRules(hourlyRate: 45)
        var profile = TaxProfile()
        profile.birthDate = c.date(2006, 3, 15)
        profile.sex = .male
        let february = YearMonth(year: 2027, month: 2)
        let march = YearMonth(year: 2027, month: 3)
        XCTAssertFalse(PensionEligibility.isActive(in: february, rules: job, profile: profile, calendar: c))
        XCTAssertTrue(PensionEligibility.isActive(in: march, rules: job, profile: profile, calendar: c))
        profile.sex = .female
        XCTAssertTrue(PensionEligibility.isActive(in: march.adding(months: -12), rules: job, profile: profile, calendar: c))
        XCTAssertFalse(PensionEligibility.isActive(in: march.adding(months: -13), rules: job, profile: profile, calendar: c))
        job.employmentStart = c.date(2027, 1, 10)
        XCTAssertEqual(PensionEligibility.firstMonth(rules: job, profile: profile, calendar: c),
                       YearMonth(year: 2027, month: 7))
    }
}
