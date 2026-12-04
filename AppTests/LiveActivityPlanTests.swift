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

    /// «Закончить» на плашке — как в приложении: первое нажатие спрашивает «Точно закончить?», второе в течение
    /// 8 секунд заканчивает; позже — спрашивает снова. Любое обновление плашки вопрос снимает.
    func testEndOnTheLockScreenAsksFirst() {
        let now = c.date(2026, 12, 4, 17, 0)
        XCTAssertFalse(LiveActivityPlan.endConfirmed(armedAt: nil, now: now), "первое нажатие")
        XCTAssertTrue(LiveActivityPlan.endConfirmed(armedAt: now.addingTimeInterval(-3), now: now), "второе — через 3 с")
        XCTAssertTrue(LiveActivityPlan.endConfirmed(armedAt: now.addingTimeInterval(-25), now: now),
                      "плашка обновляется не сразу — 25 с ещё второе нажатие")
        XCTAssertFalse(LiveActivityPlan.endConfirmed(armedAt: now.addingTimeInterval(-31), now: now), "через 31 с — заново")
        let shift = Shift(start: c.date(2026, 12, 4, 8, 0), end: nil, source: .timer)
        XCTAssertNil(LiveActivityPlan.contentState(for: shift, among: [shift], rules: JobRules(hourlyRate: 45), now: now)
            .endArmedAt)
    }

    func testStaleDate() {
        XCTAssertEqual(LiveActivityPlan.staleDate(activityStartedAt: c.date(2026, 11, 12, 8, 0)),
                       c.date(2026, 11, 12, 15, 30))
    }

    func testRefreshReminderScheduled() {
        XCTAssertEqual(LiveActivityPlan.refreshReminderDate(activityStartedAt: c.date(2026, 11, 12, 8, 0)),
                       c.date(2026, 11, 12, 15, 45))
    }

    /// Во время смены сменили язык, валюту, страну или название работы — плашка нужна новая: эти данные
    /// в ней не обновляются, только создаются.
    func testActivityIsRecreatedWhenItsTextsChange() {
        let zone = TimeZone(identifier: "Asia/Jerusalem")!
        var data = AppData(job: JobRules(hourlyRate: 45))
        let before = LiveActivityPlan.attributes(for: data, timeZone: zone)
        XCTAssertEqual(before, LiveActivityPlan.attributes(for: data, timeZone: zone))
        data.settings.language = .en
        XCTAssertNotEqual(before, LiveActivityPlan.attributes(for: data, timeZone: zone))
        XCTAssertNotEqual(before, LiveActivityPlan.attributes(for: AppData(job: JobRules(hourlyRate: 45)),
                                                              timeZone: TimeZone(identifier: "Europe/Kyiv")!))
    }

    /// Идущая смена, а на вечер уже записана другая: «Сегодня» и плашка говорят, что с 18:00 она не считается.
    @MainActor
    func testStoppedRunningShiftSaysSo() {
        let running = Shift(start: c.date(2026, 12, 6, 8, 0), end: nil, source: .timer)
        let evening = Shift.manual(start: c.date(2026, 12, 6, 18, 0), end: c.date(2026, 12, 6, 22, 0), breakMinutes: 0)
        let now = c.date(2026, 12, 6, 20, 0)
        let state = LiveActivityPlan.contentState(for: running, among: [running, evening], rules: JobRules(hourlyRate: 45),
                                                  now: now)
        XCTAssertTrue(state.rateLabel.contains("18:00"), state.rateLabel)
        XCTAssertNil(state.nextRateText)
        let today = TodayStatus(shift: running, among: [running, evening], rules: JobRules(hourlyRate: 45), now: now)
        XCTAssertEqual(today.elapsedSeconds, 10 * 3600)
        XCTAssertTrue(today.nextEvent.contains("18:00"), today.nextEvent)
    }
}
