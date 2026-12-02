import XCTest
@testable import NettoCore

final class ProvisioningTests: XCTestCase {
    func testExpiration() {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>ExpirationDate</key><date>2026-12-09T10:00:00Z</date><key>Name</key><string>Netto</string></dict></plist>
        """
        var data = Data([0x30, 0x82, 0x01, 0xFF, 0x00, 0x13])
        data.append(plist.data(using: .utf8)!)
        data.append(Data([0x00, 0xA0, 0x82]))
        let expected = ISO8601DateFormatter().date(from: "2026-12-09T10:00:00Z")
        XCTAssertEqual(ProvisioningProfile.expirationDate(fromMobileProvision: data), expected)
        XCTAssertNil(ProvisioningProfile.expirationDate(fromMobileProvision: Data([0x01, 0x02, 0x03])))
    }
}
