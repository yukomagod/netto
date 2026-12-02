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

    func testAccentIconNames() {
        XCTAssertNil(AccentChoice.blue.iconName)
        XCTAssertEqual(AccentChoice.green.iconName, "AppIcon-Green")
        XCTAssertEqual(AccentChoice.graphite.iconName, "AppIcon-Graphite")
    }

    func testAppearanceSchemes() {
        XCTAssertNil(Appearance.system.colorScheme)
        XCTAssertEqual(Appearance.light.colorScheme, .light)
        XCTAssertEqual(Appearance.dark.colorScheme, .dark)
    }
}
