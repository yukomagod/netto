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
}
