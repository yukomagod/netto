import XCTest
import NettoCore
@testable import Netto

final class GoalEditingTests: XCTestCase {
    func testSwitchingKindsKeepsOwnGoals() {
        var job = JobRules(hourlyRate: 50)
        var settings = AppSettings()
        GoalEditing.set(minutes: 540, job: &job, settings: &settings)
        GoalEditing.useMoney(true, job: &job, settings: &settings)
        XCTAssertEqual(job.dailyGoal, .money(400))
        GoalEditing.set(money: 600, job: &job, settings: &settings)
        GoalEditing.useMoney(false, job: &job, settings: &settings)
        XCTAssertEqual(job.dailyGoal, .hours(minutes: 540))
        GoalEditing.useMoney(true, job: &job, settings: &settings)
        XCTAssertEqual(job.dailyGoal, .money(600))
    }

    /// Вне Израиля «сумма → часы» без своей цели возвращает 8 ч, а не израильские 8:36 (I9).
    func testHoursFallbackFollowsCountry() {
        var job = Country.lawRules(.ukraine, state: nil, hourlyRate: 120)
        job.country = .ukraine
        job.dailyGoal = .money(1000)
        var settings = AppSettings()
        GoalEditing.useMoney(false, job: &job, settings: &settings)
        XCTAssertEqual(job.dailyGoal, .hours(minutes: 480))
        XCTAssertEqual(Country.usa.lawDayMinutes, 480)
        XCTAssertEqual(Country.israel.lawDayMinutes, GoalEditing.lawMinutes)
    }

    /// Значок: цвет и валюта страны; синий с ₪ — основной.
    func testAccentIconNames() {
        XCTAssertNil(AccentChoice.blue.iconName(for: .israel))
        XCTAssertEqual(AccentChoice.green.iconName(for: .israel), "AppIcon-Green")
        XCTAssertEqual(AccentChoice.blue.iconName(for: .ukraine), "AppIcon-UAH")
        XCTAssertEqual(AccentChoice.teal.iconName(for: .uk), "AppIcon-Teal-GBP")
        XCTAssertEqual(AccentChoice.graphite.iconName(for: .usa), "AppIcon-Graphite-USD")
    }

    /// Каждый значок (8 цветов × 4 валюты) собран в приложение — иначе iOS не сменит значок.
    func testEveryIconIsInTheApp() throws {
        let icons = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any]
        let alternates = try XCTUnwrap(icons?["CFBundleAlternateIcons"] as? [String: Any])
        for accent in AccentChoice.allCases {
            for country in Country.allCases {
                guard let name = accent.iconName(for: country) else { continue }
                XCTAssertNotNil(alternates[name], "нет значка \(name)")
            }
        }
    }

    func testAppearanceSchemes() {
        XCTAssertNil(Appearance.system.colorScheme)
        XCTAssertEqual(Appearance.light.colorScheme, .light)
        XCTAssertEqual(Appearance.dark.colorScheme, .dark)
    }
}
