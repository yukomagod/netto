import XCTest
import NettoCore
@testable import Netto

final class AppSmokeTests: XCTestCase {
    func testAppLaunchesModel() {
        XCTAssertFalse(NettoCore.version.isEmpty)
    }
}

final class LaunchOptionsTests: XCTestCase {
    func testDemoLanguageCountryAndState() {
        let options = LaunchOptions(arguments: ["-demoLanguage", "ruIsrael", "-demoCountry", "usa", "-demoState", "CA"])
        XCTAssertEqual(options.demoLanguage, .ruIsrael)
        XCTAssertEqual(options.demoCountry, .usa)
        XCTAssertEqual(options.demoState, .california)
    }

    func testUnknownValuesAreIgnored() {
        let options = LaunchOptions(arguments: ["-demoLanguage", "xx", "-demoCountry"])
        XCTAssertNil(options.demoLanguage)
        XCTAssertNil(options.demoCountry)
        XCTAssertNil(options.demoState)
    }

    func testCustomizedDemoData() {
        let base = DemoData.make(.idle, now: Date())
        let data = DemoData.customized(base, language: .uk, country: .ukraine, state: nil)
        XCTAssertEqual(data.settings.language, .uk)
        XCTAssertEqual(data.settings.currencyCode, "UAH")
        XCTAssertEqual(data.job.jurisdiction, .ukraine)
        XCTAssertEqual(data.job.hourlyRate, 120)
        let untouched = DemoData.customized(base, language: nil, country: nil, state: nil)
        XCTAssertEqual(untouched.job.jurisdiction, .israel)
    }
}
