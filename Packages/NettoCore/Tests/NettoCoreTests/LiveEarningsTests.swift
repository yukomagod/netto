import XCTest
@testable import NettoCore

/// Счётчик «Заработано»: каждую секунду или по полным минутам.
final class LiveEarningsTests: XCTestCase {
    let c = IsraelCalendar.shared
    let job = JobRules(hourlyRate: 45) // 0,75 ₪ в минуту

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    private func running(from start: Date, breaks: [BreakPeriod] = []) -> Shift {
        Shift(start: start, end: nil, breaks: breaks, source: .timer, updatedAt: start)
    }

    private func live(_ shift: Shift, _ now: Date, _ display: EarningsDisplay) -> Decimal {
        ShiftProjection.earnedLive(shift, rules: job, now: now, calendar: c, display: display)
    }

    func testPerSecondAddsTheRunningMinute() {
        let shift = running(from: c.date(2026, 11, 12, 8, 0))
        let now = c.date(2026, 11, 12, 8, 10).addingTimeInterval(30)
        XCTAssertEqual(live(shift, now, .perMinute), d("7.5"))
        XCTAssertEqual(live(shift, now, .perSecond), d("7.88"))
    }

    func testPerSecondMatchesPayOnMinuteBoundary() {
        let shift = running(from: c.date(2026, 11, 12, 8, 0))
        let now = c.date(2026, 11, 12, 8, 10)
        XCTAssertEqual(live(shift, now, .perSecond), d("7.5"))
        XCTAssertEqual(live(shift, now, .perSecond), ShiftProjection.earned(shift, rules: job, now: now, calendar: c))
    }

    func testPerSecondStandsStillOnBreak() {
        let shift = running(from: c.date(2026, 11, 12, 8, 0), breaks: [BreakPeriod(start: c.date(2026, 11, 12, 8, 5))])
        let now = c.date(2026, 11, 12, 8, 10).addingTimeInterval(30)
        XCTAssertEqual(live(shift, now, .perSecond), d("3.75"))
    }

    func testPerSecondUsesOvertimeRate() {
        // 06:00–14:40:30: 516 мин по 100% + 4 мин по 125%, идёт пятая минута переработки.
        let shift = running(from: c.date(2026, 11, 12, 6, 0))
        let now = c.date(2026, 11, 12, 14, 40).addingTimeInterval(30)
        XCTAssertEqual(live(shift, now, .perMinute), d("390.75"))
        XCTAssertEqual(live(shift, now, .perSecond), d("391.22"))
    }

    func testClosedShiftIsExact() {
        let start = c.date(2026, 11, 12, 8, 0)
        let shift = Shift(start: start, end: c.date(2026, 11, 12, 8, 10), source: .timer, updatedAt: start)
        XCTAssertEqual(live(shift, c.date(2026, 11, 12, 9, 0).addingTimeInterval(30), .perSecond), d("7.5"))
    }

    func testOldSettingsFileDefaultsToPerSecond() throws {
        let json = #"{"currencyCode":"ILS","onboardingDone":true}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.earningsDisplay, .perSecond)
        XCTAssertTrue(settings.onboardingDone)
        var changed = settings
        changed.earningsDisplay = .perMinute
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(changed))
        XCTAssertEqual(again, changed)
    }
}
