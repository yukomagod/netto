import XCTest
@testable import NettoCore

/// Правка смены из листа, старт таймером рядом с записанными сменами и смены месяца для отчёта.
final class ShiftEditTests: XCTestCase {
    private let c = IsraelCalendar.shared

    /// Смена по таймеру 1 декабря 8:00–17:00 с настоящим перерывом 12:00–12:30.
    private func timerShift() -> Shift {
        Shift(start: c.date(2026, 12, 1, 8, 0), end: c.date(2026, 12, 1, 17, 0),
              breaks: [BreakPeriod(start: c.date(2026, 12, 1, 12, 0), end: c.date(2026, 12, 1, 12, 30))],
              source: .timer)
    }

    private func paid(_ shift: Shift) -> Int {
        PaidMinutes.minuteStarts(of: shift, now: shift.end ?? shift.start).count
    }

    /// Перенесли смену на другой день — перерыв переезжает с ней и по-прежнему не оплачивается.
    func testMovingTimerShiftMovesItsBreak() {
        let original = timerShift()
        let moved = original.edited(from: original, start: c.date(2026, 11, 30, 8, 0), end: c.date(2026, 11, 30, 17, 0),
                                    breakMinutes: 30, note: "", rebuildBreaks: false)
        XCTAssertEqual(moved.breaks, [BreakPeriod(start: c.date(2026, 11, 30, 12, 0), end: c.date(2026, 11, 30, 12, 30))])
        XCTAssertEqual(paid(moved), 510)
    }

    /// Начало сдвинули за перерыв — перерыв той же длины ставится заново внутри смены.
    func testLaterStartRebuildsBreakInside() throws {
        let original = timerShift()
        let edited = original.edited(from: original, start: c.date(2026, 12, 1, 12, 15), end: original.end,
                                     breakMinutes: 30, note: "", rebuildBreaks: false)
        let end = try XCTUnwrap(edited.end)
        XCTAssertEqual(edited.closedBreakMinutes, 30)
        XCTAssertTrue(edited.breaks.allSatisfy { $0.start >= edited.start && ($0.end ?? $0.start) <= end })
        XCTAssertEqual(paid(edited), 255)
    }

    /// Начало раньше — настоящий перерыв остаётся, где был.
    func testEarlierStartKeepsRealBreak() {
        let original = timerShift()
        let edited = original.edited(from: original, start: c.date(2026, 12, 1, 7, 0), end: original.end,
                                     breakMinutes: 30, note: "", rebuildBreaks: false)
        XCTAssertEqual(edited.breaks, original.breaks)
        XCTAssertEqual(paid(edited), 570)
    }

    /// Пока лист идущей смены был открыт, её закончили с экрана блокировки (с перерывом): «Готово» с новой
    /// заметкой не открывает смену снова и не теряет перерыв.
    func testStaleSheetKeepsEndFromLockScreen() {
        let opened = Shift(start: c.date(2026, 12, 3, 8, 0), end: nil, source: .timer)
        var latest = opened
        latest.breaks = [BreakPeriod(start: c.date(2026, 12, 3, 12, 0), end: c.date(2026, 12, 3, 12, 20))]
        latest.end = c.date(2026, 12, 3, 16, 0)
        let saved = latest.edited(from: opened, start: opened.start, end: nil, breakMinutes: 0, note: "склад",
                                  rebuildBreaks: false)
        XCTAssertEqual(saved.end, c.date(2026, 12, 3, 16, 0))
        XCTAssertEqual(saved.breaks, latest.breaks)
        XCTAssertEqual(saved.note, "склад")
    }

    /// Начать таймером нельзя, если позже сегодня уже записана смена: идущая залезла бы на неё.
    func testStartBlockedByShiftRecordedLaterToday() {
        let recorded = Shift.manual(start: c.date(2026, 12, 3, 8, 0), end: c.date(2026, 12, 3, 17, 0), breakMinutes: 0)
        XCTAssertEqual(StartConflict.find(at: c.date(2026, 12, 3, 7, 55), among: [recorded], calendar: c),
                       .laterToday(recorded))
        XCTAssertEqual(StartConflict.find(at: c.date(2026, 12, 3, 9, 0), among: [recorded], calendar: c),
                       .inside(recorded))
    }

    /// Смена раньше сегодня или завтра — не мешает.
    func testStartAllowedAroundOtherDays() {
        let morning = Shift.manual(start: c.date(2026, 12, 3, 6, 0), end: c.date(2026, 12, 3, 7, 0), breakMinutes: 0)
        let tomorrow = Shift.manual(start: c.date(2026, 12, 4, 8, 0), end: c.date(2026, 12, 4, 17, 0), breakMinutes: 0)
        XCTAssertNil(StartConflict.find(at: c.date(2026, 12, 3, 7, 55), among: [morning, tomorrow], calendar: c))
    }

    /// В отчёт идут все смены месяца, и идущая тоже: строки складываются в часы месяца.
    func testMonthShiftsIncludeRunningOne() {
        var data = AppData(job: JobRules(hourlyRate: 50))
        data.shifts = [
            Shift.manual(start: c.date(2026, 12, 1, 8, 0), end: c.date(2026, 12, 1, 17, 0), breakMinutes: 0),
            Shift(start: c.date(2026, 12, 3, 8, 0), end: nil, source: .timer)
        ]
        let now = c.date(2026, 12, 3, 13, 13)
        let month = YearMonth(year: 2026, month: 12)
        let listed = MonthCalculator.shifts(in: month, data: data, calendar: c)
        XCTAssertEqual(listed.count, 2)
        let minutes = listed.reduce(0) { $0 + PaidMinutes.minuteStarts(of: $1, now: now).count }
        XCTAssertEqual(minutes, MonthCalculator.calculate(month: month, data: data, now: now, calendar: c).paidMinutes)
    }
}
