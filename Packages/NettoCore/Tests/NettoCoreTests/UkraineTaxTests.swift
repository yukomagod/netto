import XCTest
@testable import NettoCore

/// Украина: пример из исследования — 120 ₴/ч, 176 обычных и 10 сверхурочных часов.
final class UkraineTaxTests: XCTestCase {
    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    func testWorkedExample() {
        let taxes = Ukraine2026.taxes(gross: d("23520"), profile: TaxProfile())
        XCTAssertEqual(taxes.lines.map(\.amount), [d("4233.6"), d("1176")])
        XCTAssertEqual(taxes.employer.first?.amount, d("5174.4"))
        XCTAssertEqual(d("23520") - taxes.total, d("18110.4"))
    }

    func testSocialBenefitOnlyWhenAskedAndSmall() {
        var profile = TaxProfile()
        profile.uaTaxBenefit = true
        let small = Ukraine2026.taxes(gross: 4000, profile: profile)
        XCTAssertEqual(small.lines.first?.amount, d("420.48")) // (4000 − 1664) × 18%
        XCTAssertEqual(small.lines.last?.amount, d("200"))     // военный сбор с полной суммы
        let large = Ukraine2026.taxes(gross: 8647, profile: profile)
        XCTAssertEqual(large.lines.first?.amount, d("1556.46")) // льгота не положена
    }

    func testMonthUsesUkrainianTaxes() {
        let c = IsraelCalendar.shared
        var data = AppData(job: Country.lawRules(.ukraine, state: nil, hourlyRate: 100))
        data.job.country = .ukraine
        data.shifts = [Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 16, 0), breakMinutes: 0)]
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 11), data: data, now: c.date(2026, 12, 1), calendar: c)
        XCTAssertEqual(result.country, .ukraine)
        XCTAssertEqual(result.gross, 800)
        XCTAssertEqual(result.net, d("616")) // 800 − 144 − 40
        XCTAssertEqual(result.employerLines.first?.amount, 176)
    }
}
