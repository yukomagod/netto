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

    /// Пара минут разницы в совпадающие дни — не «нет в отчёте»: в сумму идут только дни с расхождением.
    func testSmallDifferencesOnMatchingDaysAreNotMissing() {
        let report = [1, 2].map { ImportedShift(date: "2026-12-0\($0)", start: "08:00", end: "16:00") }
        let shifts = [1, 2].map {
            Shift.manual(start: c.date(2026, 12, $0, 8, 0), end: c.date(2026, 12, $0, 16, 3), breakMinutes: 0)
        }
        let result = AttendanceCheck.compare(report: report, shifts: shifts, now: c.date(2026, 12, 10), calendar: c)
        XCTAssertEqual(result.days.map(\.status), [.same, .same])
        XCTAssertEqual(result.missingFromReport, 0)
        XCTAssertEqual(result.problems, 0)
    }

    /// Идущая смена — минуты до сейчас, а не «нет в Netto»; смена без оплаченных минут — не работа.
    func testRunningShiftCountsSoFarAndEmptyShiftIsNotWork() {
        let report = [1, 2].map { ImportedShift(date: "2026-12-0\($0)", start: "08:00", end: "16:00") }
        let empty = Shift.manual(start: c.date(2026, 12, 1, 8, 0), end: c.date(2026, 12, 1, 8, 0), breakMinutes: 0)
        let running = Shift(start: c.date(2026, 12, 2, 8, 0), end: nil, source: .timer)
        let result = AttendanceCheck.compare(report: report, shifts: [empty, running], now: c.date(2026, 12, 2, 12, 0),
                                             calendar: c)
        XCTAssertEqual(result.days.map(\.status), [.onlyInReport, .different])
        XCTAssertEqual(result.days[1].nettoMinutes, 240)
    }

    /// Таблица на иврите в тексте PDF — задом наперёд: «всего, выход, вход, дата». Строка переворачивается,
    /// и «всего» не принимается за смену.
    func testRightToLeftLinesFromText() {
        let text = ["8:30 16:30 08:00 01/11/2026", "9:00 17:00 08:00 02/11/2026"].joined(separator: "\n")
        let rows = AttendanceCheck.rows(fromText: text, monthFirst: false)
        XCTAssertEqual(rows.map { "\($0.date) \($0.start)-\($0.end)" }, ["2026-11-01 08:00-16:30", "2026-11-02 08:00-17:00"])
    }

    /// «Выход» раньше «входа» во всём отчёте — переставить, и для смены 07:00–18:00; ночные смены остаются как есть.
    func testWholeReportOrientation() {
        let reversed = [ImportedShift(date: "2026-12-01", start: "18:00", end: "07:00"),
                        ImportedShift(date: "2026-12-02", start: "16:30", end: "08:00")]
        XCTAssertEqual(reversed.likelyOrdered().map { "\($0.start)-\($0.end)" }, ["07:00-18:00", "08:00-16:30"])
        let nights = [ImportedShift(date: "2026-12-01", start: "22:00", end: "06:00"),
                      ImportedShift(date: "2026-12-02", start: "22:00", end: "07:00")]
        XCTAssertEqual(nights.likelyOrdered(), nights)
    }
}
