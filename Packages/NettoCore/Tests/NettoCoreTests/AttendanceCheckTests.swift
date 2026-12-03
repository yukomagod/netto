import XCTest
@testable import NettoCore

/// Сверка с отчётом часов работодателя (דוח נוכחות): по дням, что совпадает, чего нет в Netto, чего нет в отчёте.
final class AttendanceCheckTests: XCTestCase {
    private let c = IsraelCalendar.shared

    private func shift(_ day: Int, _ from: Int, _ to: Int, breakMinutes: Int = 0) -> Shift {
        Shift.manual(start: c.date(2026, 12, day, from, 0), end: c.date(2026, 12, day, to, 0), breakMinutes: breakMinutes)
    }

    /// 1-е совпадает; 2-е в Netto на 1,5 ч больше (в отчёте перерыв и уход в 16:00); 3-го нет в отчёте; 4-го нет в Netto.
    func testComparisonByDay() {
        let report = [
            ImportedShift(date: "2026-12-01", start: "08:00", end: "16:00"),
            ImportedShift(date: "2026-12-02", start: "08:00", end: "16:00", breakMinutes: 30),
            ImportedShift(date: "2026-12-04", start: "08:00", end: "12:00")
        ]
        let result = AttendanceCheck.compare(report: report, shifts: [shift(1, 8, 16), shift(2, 8, 17), shift(3, 8, 16)],
                                             now: c.date(2026, 12, 10), calendar: c)
        XCTAssertEqual(result.days.map(\.status), [.same, .different, .onlyInNetto, .onlyInReport])
        XCTAssertEqual(result.days[1].difference, 90)
        XCTAssertEqual(result.reportMinutes, 480 + 450 + 240)
        XCTAssertEqual(result.nettoMinutes, 480 + 540 + 480)
        XCTAssertEqual(result.missingFromReport, 90 + 480, "минуты, которых нет в отчёте работодателя")
    }

    /// Несколько минут разницы (отметился чуть позже) — совпадает.
    func testFewMinutesAreTheSame() {
        let result = AttendanceCheck.compare(report: [ImportedShift(date: "2026-12-01", start: "08:00", end: "16:00")],
                                             shifts: [Shift.manual(start: c.date(2026, 12, 1, 8, 3), end: c.date(2026, 12, 1, 16, 0),
                                                                   breakMinutes: 0)],
                                             now: c.date(2026, 12, 10), calendar: c)
        XCTAssertEqual(result.days.map(\.status), [.same])
    }

    /// Пустой отчёт — сравнивать нечего.
    func testEmptyReport() {
        XCTAssertTrue(AttendanceCheck.compare(report: [], shifts: [shift(1, 8, 16)], now: c.date(2026, 12, 10), calendar: c)
            .days.isEmpty)
    }

    /// Таблица на иврите, прочитанная слева направо: «16:30 08:00» — это 08:00–16:30, а не смена на 15,5 ч через полночь.
    /// Настоящая ночная смена 22:00–06:00 остаётся как есть.
    func testRightToLeftTimesAreReordered() {
        let reversed = ImportedShift(date: "2026-12-01", start: "16:30", end: "08:00").likelyOrder()
        XCTAssertEqual(reversed.start, "08:00")
        XCTAssertEqual(reversed.end, "16:30")
        let night = ImportedShift(date: "2026-12-01", start: "22:00", end: "06:00")
        XCTAssertEqual(night.likelyOrder(), night)
    }
}
