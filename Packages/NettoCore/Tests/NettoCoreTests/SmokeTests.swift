import XCTest
@testable import NettoCore

final class SmokeTests: XCTestCase {
    func testCoreVersion() {
        XCTAssertEqual(NettoCore.version, "0.1.0")
    }
}
