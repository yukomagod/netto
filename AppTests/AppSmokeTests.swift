import XCTest
import NettoCore
@testable import Netto

final class AppSmokeTests: XCTestCase {
    func testAppLaunchesModel() {
        XCTAssertFalse(NettoCore.version.isEmpty)
    }
}
