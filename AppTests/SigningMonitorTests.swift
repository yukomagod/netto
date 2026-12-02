import XCTest
@testable import Netto

final class SigningMonitorTests: XCTestCase {
    private func iso(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    private func profile(expiring date: String) -> Data {
        var data = Data([0x30, 0x82, 0x01])
        data.append(Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>ExpirationDate</key><date>\(date)</date></dict></plist>
        """.utf8))
        data.append(Data([0x00]))
        return data
    }

    @MainActor
    func testBanner() {
        let monitor = SigningMonitor(profileData: profile(expiring: "2026-12-09T10:00:00Z"),
                                     clock: FixedClock(iso("2026-12-07T10:00:00Z")))
        XCTAssertEqual(monitor.expiresAt, iso("2026-12-09T10:00:00Z"))
        XCTAssertEqual(monitor.daysLeft, 2)
        XCTAssertTrue(monitor.showBanner)
    }

    @MainActor
    func testNoProfile() {
        let monitor = SigningMonitor(profileData: nil, clock: FixedClock(iso("2026-12-07T10:00:00Z")))
        XCTAssertNil(monitor.expiresAt)
        XCTAssertNil(monitor.daysLeft)
        XCTAssertFalse(monitor.showBanner)
    }
}
