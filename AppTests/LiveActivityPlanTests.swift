import XCTest
import NettoCore
@testable import Netto

final class LiveActivityPlanTests: XCTestCase {
    private let c = IsraelCalendar.shared

    func testContentState() {
        let shift = Shift(start: c.date(2026, 11, 12, 8, 0), end: nil,
                          breaks: [BreakPeriod(start: c.date(2026, 11, 12, 12, 0), end: c.date(2026, 11, 12, 12, 30))],
                          source: .timer)
        let state = LiveActivityPlan.contentState(for: shift, among: [shift], rules: JobRules(hourlyRate: 45),
                                                  now: c.date(2026, 11, 12, 13, 0))
        XCTAssertEqual(state.displayStart, c.date(2026, 11, 12, 8, 30))
        XCTAssertEqual(state.goalAt, c.date(2026, 11, 12, 17, 6))
        XCTAssertEqual(state.goalEarned, Decimal(387))
        XCTAssertEqual(state.nextRateText, "125% с 17:06")
        XCTAssertEqual(state.rateLabel.replacingOccurrences(of: "\u{00A0}", with: " "), "100% · 45 ₪/ч")
        XCTAssertNil(state.pausedAt)
    }

    func testStaleDate() {
        XCTAssertEqual(LiveActivityPlan.staleDate(activityStartedAt: c.date(2026, 11, 12, 8, 0)),
                       c.date(2026, 11, 12, 15, 30))
    }

    func testRefreshReminderScheduled() {
        XCTAssertEqual(LiveActivityPlan.refreshReminderDate(activityStartedAt: c.date(2026, 11, 12, 8, 0)),
                       c.date(2026, 11, 12, 15, 45))
    }
}
