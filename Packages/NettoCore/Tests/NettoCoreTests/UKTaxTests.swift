import XCTest
@testable import NettoCore

/// Великобритания: пример из исследования — £14/ч, 160 ч + 12 ч ×1,5 = £2 492 за месяц, код 1257L, Англия.
final class UKTaxTests: XCTestCase {
    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    func testFreePayFor1257L() {
        XCTAssertEqual(UK2026.freePay(1257), d("1048.26"))
    }

    func testWorkedExample() {
        let taxes = UK2026.taxes(gross: d("2492"), profile: TaxProfile())
        XCTAssertEqual(taxes.lines.map(\.amount), [d("288.6"), d("115.52"), d("78.88")])
        XCTAssertEqual(d("2492") - taxes.total, d("2009"))
        XCTAssertEqual(taxes.employer.map(\.amount), [d("311.25"), d("59.16")])
    }

    func testHigherRateAndScotland() {
        XCTAssertEqual(UK2026.incomeTax(pay: d("6048.66"), code: "1257L", scotland: false), d("1371.66"))
        XCTAssertEqual(UK2026.incomeTax(pay: d("2492"), code: "1257L", scotland: true), d("285.59"))
        XCTAssertEqual(UK2026.incomeTax(pay: d("2492"), code: "BR", scotland: false), d("498.4"))
        XCTAssertEqual(UK2026.incomeTax(pay: d("2492"), code: "NT", scotland: false), 0)
    }

    func testStudentLoanRoundsDownToPounds() {
        var profile = TaxProfile()
        profile.ukStudentLoan = .plan2
        let taxes = UK2026.taxes(gross: d("2492"), profile: profile)
        XCTAssertEqual(taxes.lines.last?.amount, 3) // (2492 − 2448,75) × 9% = 3,89 → £3
    }

    func testNIRoundingLooksAtThirdDecimal() {
        XCTAssertEqual(UK2026.niRound(d("67.5558")), d("67.55"))
        XCTAssertEqual(UK2026.niRound(d("67.5568")), d("67.56"))
    }
}
