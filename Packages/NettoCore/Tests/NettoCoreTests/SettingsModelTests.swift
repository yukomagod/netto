import XCTest
@testable import NettoCore

/// Свои настройки не подгоняются под закон сами; «Как по закону» меняет только правила расчёта.
final class SettingsModelTests: XCTestCase {
    func testResetToLawKeepsPersonalValues() {
        var job = JobRules(name: "Склад", hourlyRate: 50, employmentStart: Date(timeIntervalSince1970: 0),
                           hadPensionFundBefore: true, dailyGoal: .hours(minutes: 540))
        job.position = "Кладовщик"
        job.overtimeTiers = [OvertimeTier(afterMinutes: 480, percent: 150)]
        job.weeklyOvertime = false
        job.travel = .none
        job.restWindow = .fixed(fridayFromMinute: 900, saturdayToMinute: 1200)

        let law = job.resettingRulesToLaw()

        XCTAssertEqual(law.overtimeTiers, OvertimeTier.law)
        XCTAssertTrue(law.weeklyOvertime)
        XCTAssertEqual(law.travel, .perWorkDay(Decimal(string: "22.60")!))
        XCTAssertEqual(law.restWindow, .fixed(fridayFromMinute: 960, saturdayToMinute: 1140))
        XCTAssertEqual(law.name, "Склад")
        XCTAssertEqual(law.position, "Кладовщик")
        XCTAssertEqual(law.hourlyRate, 50)
        XCTAssertEqual(law.dailyGoal, .hours(minutes: 540))
        XCTAssertTrue(law.hadPensionFundBefore)
        XCTAssertEqual(law.employmentStart, Date(timeIntervalSince1970: 0))
    }

    func testNewSettingsDefaultForOldFiles() throws {
        let json = #"{"currencyCode":"ILS","onboardingDone":true}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.appearance, .system)
        XCTAssertEqual(settings.accent, .blue)
        XCTAssertNil(settings.lastGoalMinutes)
        XCTAssertEqual(settings.language, .ru)
        var changed = settings
        changed.language = .ruIsrael
        changed.appearance = .dark
        changed.accent = .teal
        changed.lastGoalMinutes = 540
        changed.lastGoalMoney = 600
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(changed)), changed)
    }

    /// Первый запуск — на языке телефона, если он есть в Netto; иначе русский.
    func testFirstLanguageFollowsThePhone() {
        XCTAssertEqual(AppLanguage.preferred(["en-US", "ru-RU"]), .en)
        XCTAssertEqual(AppLanguage.preferred(["uk-UA"]), .uk)
        XCTAssertEqual(AppLanguage.preferred(["he-IL", "ru-IL"]), .he)
        XCTAssertEqual(AppLanguage.preferred(["iw_IL"]), .he)
        XCTAssertEqual(AppLanguage.preferred(["ar-IL", "ru-IL"]), .ru)
        XCTAssertEqual(AppLanguage.preferred(["fr-FR", "en_GB"]), .en)
        XCTAssertEqual(AppLanguage.preferred(["fr-FR"]), .ru)
        XCTAssertEqual(AppLanguage.preferred([]), .ru)
    }

    func testPositionIsOptionalInOldFiles() throws {
        let data = try JSONEncoder().encode(JobRules(hourlyRate: 45))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "position")
        let decoded = try JSONDecoder().decode(JobRules.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decoded.position)
    }

    /// Старые файлы без входа по Face ID читаются с выключенным входом; новые поля сохраняются.
    func testAppLockIsOffInOldFiles() throws {
        let old = #"{"currencyCode":"ILS","onboardingDone":true}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(old.utf8))
        XCTAssertFalse(settings.appLock)
        XCTAssertEqual(settings.appLockDelaySeconds, 0)
        var locked = settings
        locked.appLock = true
        locked.appLockDelaySeconds = 300
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(locked))
        XCTAssertEqual(back, locked)
    }
}
