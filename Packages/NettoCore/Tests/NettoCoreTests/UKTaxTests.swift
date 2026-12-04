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

    /// Стёртый или непонятный код — расчёт как по 1257L, а не налог со всей суммы (£498,40).
    func testEmptyOrUnreadableCodeMeans1257L() {
        var profile = TaxProfile()
        for code in ["", "   ", "???", "12A", "L"] {
            profile.ukTaxCode = code
            XCTAssertEqual(UK2026.taxes(gross: d("2492"), profile: profile).lines.first?.amount, d("288.6"), "код «\(code)»")
        }
        profile.ukTaxCode = "1257l w1"
        XCTAssertEqual(UK2026.taxes(gross: d("2492"), profile: profile).lines.first?.amount, d("288.6"))
        profile.ukTaxCode = "BR"
        XCTAssertEqual(UK2026.taxes(gross: d("2492"), profile: profile).lines.first?.amount, d("498.4"))
        for valid in ["1257L", "S1257L", "C1257L", "K475", "BR", "D0", "NT", "0T", "1257L M1", "1100M"] {
            XCTAssertTrue(UK2026.isValidCode(valid), valid)
        }
        for invalid in ["", "12A", "L", "K", "S", "1257LL"] {
            XCTAssertFalse(UK2026.isValidCode(invalid), invalid)
        }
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

    /// D2 и D3 бывают только в Шотландии (SD2, SD3): без S код не годится и считается как 1257L.
    func testD2AndD3NeedTheScottishPrefix() {
        XCTAssertFalse(UK2026.isValidCode("D2"))
        XCTAssertFalse(UK2026.isValidCode("D3"))
        XCTAssertTrue(UK2026.isValidCode("SD2"))
        XCTAssertTrue(UK2026.isValidCode("D1"))
    }

    /// «Живу в Шотландии» с кодом без S: D2 — всё те же 45 %, а не «код не распознан» (1257L).
    func testD2WithTheScotlandSwitchIsStill45Percent() {
        var profile = TaxProfile()
        profile.ukTaxCode = "D2"
        profile.ukScotland = true
        let result = UK2026.taxes(gross: d("1000"), profile: profile)
        XCTAssertEqual(result.lines.first { $0.id == "income_tax" }?.amount, d("450"))
    }
}
