import XCTest
import NettoCore
@testable import Netto

final class LiveActivityPlanTests: XCTestCase {
    private let c = IsraelCalendar.shared

    /// Тексты плашки сверяются по-русски и в шекелях, независимо от языка телефона на симуляторе.
    override func setUp() {
        super.setUp()
        L10n.language = .ru
        Fmt.apply(language: .ru)
        Fmt.currencyCode = "ILS"
    }

    /// Украина ночью: «100% + 20% · 144 ₴/ч», следующая смена ставки — с надбавкой (I3).
    func testUkrainianNightLabels() {
        let rules = Country.lawRules(.ukraine, state: nil, hourlyRate: 120)
        let shift = Shift(start: c.date(2026, 11, 12, 20, 0), end: nil, source: .timer)
        let night = LiveActivityPlan.contentState(for: shift, among: [shift], rules: rules,
                                                  now: c.date(2026, 11, 12, 22, 30).addingTimeInterval(30))
        XCTAssertEqual(night.rateLabel.replacingOccurrences(of: "\u{00A0}", with: " "), "100% + 20% · 144 ₪/ч")
        let evening = LiveActivityPlan.contentState(for: shift, among: [shift], rules: rules,
                                                    now: c.date(2026, 11, 12, 21, 0).addingTimeInterval(30))
        XCTAssertEqual(evening.nextRateText, "100% + 20% с 22:00")
    }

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

    /// На плашке — заработано за смену и «на руки» за месяц на момент пересчёта (iOS сама считает только время).
    func testPlateShowsMoneyAtCountTime() {
        let start = c.date(2026, 11, 12, 8, 0)
        let shift = Shift(start: start, end: nil, source: .timer, updatedAt: start)
        let now = c.date(2026, 11, 12, 10, 0)
        let state = LiveActivityPlan.contentState(for: shift, among: [shift], rules: JobRules(hourlyRate: 60), now: now,
                                                  monthNet: 1234)
        XCTAssertEqual(state.earned, 120)
        XCTAssertEqual(state.monthNet, 1234)
        XCTAssertEqual(state.countedAt, now)
    }

    /// Плашка старой версии (без денег) читается новой: деньги просто не показываются.
    func testOldPlateStateDecodes() throws {
        let old = #"{"displayStart":0,"rateLabel":"100% · 45 ₪/ч"}"#
        let state = try JSONDecoder().decode(ShiftActivityAttributes.ContentState.self, from: Data(old.utf8))
        XCTAssertNil(state.earned)
        XCTAssertNil(state.monthNet)
    }
}
