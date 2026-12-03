import XCTest
@testable import NettoCore

/// Подоходный за год: сколько удержали по месяцам и сколько положено, если считать месяцы вместе
/// (переплату возвращают по форме 135).
final class TaxYearCheckTests: XCTestCase {
    private let params = YearParams.israel2026

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    /// Месяцы так, как их считает Netto: налоговая база = база пенсии, пенсия идёт.
    private func months(_ grosses: [Decimal], profile: TaxProfile = TaxProfile()) -> [TaxYearCheck.Month] {
        grosses.map { gross in
            let deductions = TaxCalculator.compute(taxable: gross, pensionBase: gross, pensionActive: true,
                                                   profile: profile, params: params).0
            return TaxYearCheck.Month(taxable: gross, incomeTax: deductions.incomeTax,
                                      pensionCredit: deductions.pensionCredit)
        }
    }

    /// 9 000 ₪ и 5 000 ₪: за первый месяц удержали 246,10 ₪, во втором пункты пропали; вместе положено 17 ₪.
    func testRefundForUnevenMonths() throws {
        let check = try XCTUnwrap(TaxYearCheck.check(year: 2026, months: months([9000, 0, 5000]),
                                                     profile: TaxProfile(), params: params))
        XCTAssertEqual(check.year, 2026)
        XCTAssertEqual(check.months, 2, "месяц без дохода не считается")
        XCTAssertEqual(check.withheld, d("246.10"))
        XCTAssertEqual(check.due, d("17.00"))
        XCTAssertEqual(check.overpaid, d("229.10"))
    }

    /// Ровные месяцы — переплаты нет.
    func testEvenMonthsHaveNoRefund() throws {
        let check = try XCTUnwrap(TaxYearCheck.check(year: 2026, months: months([7000, 7000]),
                                                     profile: TaxProfile(), params: params))
        XCTAssertEqual(check.withheld, d("17.00"))
        XCTAssertEqual(check.due, d("17.00"))
        XCTAssertEqual(check.overpaid, 0)
    }

    /// Один месяц — это и есть помесячный расчёт, даже с надбавкой сверх 60 130 ₪.
    func testOneMonthMatchesMonthlyTax() throws {
        let check = try XCTUnwrap(TaxYearCheck.check(year: 2026, months: months([70000]),
                                                     profile: TaxProfile(), params: params))
        XCTAssertGreaterThan(check.withheld, 0)
        XCTAssertEqual(check.due, check.withheld)
        XCTAssertEqual(check.overpaid, 0)
    }

    /// Округление по месяцам — копейки, а не переплата.
    func testRoundingNoiseIsNoRefund() throws {
        let check = try XCTUnwrap(TaxYearCheck.check(year: 2026, months: months([d("7000.05"), d("7000.05"), d("7000.05")]),
                                                     profile: TaxProfile(), params: params))
        XCTAssertEqual(check.withheld - check.due, d("0.01"))
        XCTAssertEqual(check.overpaid, 0)
    }

    /// Без израильского налога или без дохода проверки нет.
    func testNoCheckWithoutIsraeliTaxOrIncome() {
        XCTAssertNil(TaxYearCheck.check(year: 2026, months: [], profile: TaxProfile(), params: params))
        XCTAssertNil(TaxYearCheck.check(year: 2026, months: months([0, 0]), profile: TaxProfile(), params: params))
        let off = TaxProfile(applyIsraeliTax: false)
        XCTAssertNil(TaxYearCheck.check(year: 2026, months: months([9000], profile: off), profile: off, params: params))
    }

    /// Правило о возврате — в «Законах и ставках», официальный источник первым.
    func testTaxRefundFactHasSources() throws {
        let fact = try XCTUnwrap(YearParams.israel2026.facts.first { $0.id == "tax_refund" })
        XCTAssertEqual(fact.topic, .incomeTax)
        XCTAssertEqual(fact.sources.count, 2)
        XCTAssertEqual(fact.sources.first?.official, true)
    }
}
