import XCTest
@testable import Netto

final class FormattingTests: XCTestCase {
    private func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    func testRateDropsZeroFraction() {
        XCTAssertEqual(plain(Fmt.rate(45)), "45 ₪")
        XCTAssertEqual(plain(Fmt.rate(Decimal(string: "56.25")!)), "56,25 ₪")
    }

    func testHoursShowTwoDecimals() {
        XCTAssertEqual(Fmt.hours(39), "0,65 ч")
        XCTAssertEqual(Fmt.hours(516), "8,6 ч")
    }
}
