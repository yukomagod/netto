import XCTest
@testable import NettoCore

/// США: пример из исследования — $25/ч, 80 + 6 сверхурочных ч за две недели, брутто $2 225 (26 периодов в году).
final class USTaxTests: XCTestCase {
    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    private func amounts(_ state: USState?, nyc: Bool = false) -> [String: Decimal] {
        var profile = TaxProfile()
        profile.usNewYorkCity = nyc
        let taxes = US2026.taxes(gross: 2225, profile: profile, state: state, periodsPerYear: 26)
        return Dictionary(uniqueKeysWithValues: taxes.lines.map { ($0.id, $0.amount) })
    }

    func testFederalAndFICA() {
        let lines = amounts(.texas)
        XCTAssertEqual(lines["federal_tax"], d("183.15"))
        XCTAssertEqual(lines["social_security"], d("137.95"))
        XCTAssertEqual(lines["medicare"], d("32.26"))
        XCTAssertEqual(lines.count, 3) // в Техасе налога штата нет: нетто $1 871,64
    }

    func testCalifornia() {
        let lines = amounts(.california)
        XCTAssertEqual(lines["state_tax"], d("63.91")) // годовой расчёт; по таблице двух недель — $63,96
        XCTAssertEqual(lines["sdi"], d("28.93"))
    }

    func testOtherStates() {
        XCTAssertEqual(amounts(.illinois)["state_tax"], d("104.57"))
        XCTAssertEqual(amounts(.washington)["pfml"], d("17.96"))
        XCTAssertEqual(amounts(.washington)["wa_cares"], d("12.91"))
        let newYork = amounts(.newYork)
        XCTAssertEqual(newYork["state_tax"], d("96.37"))
        XCTAssertEqual(newYork["pfl"], d("9.61"))
        XCTAssertEqual(newYork["sdi"], d("1.2"))
        XCTAssertNil(newYork["local_tax"])
        XCTAssertNotNil(amounts(.newYork, nyc: true)["local_tax"])
    }

    func testRetirementLowersIncomeTaxButNotFICA() {
        var profile = TaxProfile()
        profile.usRetirementPercent = 10
        let taxes = US2026.taxes(gross: 2225, profile: profile, state: nil, periodsPerYear: 26)
        let lines = Dictionary(uniqueKeysWithValues: taxes.lines.map { ($0.id, $0.amount) })
        XCTAssertEqual(lines["retirement"], d("222.5"))
        XCTAssertEqual(lines["social_security"], d("137.95"))
        XCTAssertLessThan(lines["federal_tax"] ?? 0, d("183.15"))
    }
}
