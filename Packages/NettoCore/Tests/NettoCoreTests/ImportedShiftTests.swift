import XCTest
@testable import NettoCore

/// Смены из чужих файлов: таблица без ИИ и перевод в смены Netto. Данные вымышленные.
final class ImportedShiftTests: XCTestCase {
    let c = IsraelCalendar.shared

    func testTableFromAnotherApp() {
        let csv = """
        Дата;Начало;Конец;Перерыв
        12.11.2026;08:00;17:30;0:30
        2026-11-13,22:00,06:00
        мусор без даты 10:00 11:00
        14/11/26 9:15 13:45
        """
        let rows = ShiftTableParser.parse(csv)
        XCTAssertEqual(rows, [
            ImportedShift(date: "2026-11-12", start: "08:00", end: "17:30", breakMinutes: 30),
            ImportedShift(date: "2026-11-13", start: "22:00", end: "06:00"),
            ImportedShift(date: "2026-11-14", start: "9:15", end: "13:45")
        ])
    }

    func testNightShiftEndsNextDay() throws {
        let shift = try XCTUnwrap(ImportedShift(date: "2026-11-13", start: "22:00", end: "06:00").shift(calendar: c))
        XCTAssertEqual(shift.start, c.date(2026, 11, 13, 22, 0))
        XCTAssertEqual(shift.end, c.date(2026, 11, 14, 6, 0))
    }

    func testBreakIsKeptInsideShift() throws {
        let shift = try XCTUnwrap(ImportedShift(date: "2026-11-12", start: "08:00", end: "17:30", breakMinutes: 30).shift(calendar: c))
        XCTAssertEqual(shift.closedBreakMinutes, 30)
        XCTAssertNil(ImportedShift(date: "2026-13-40", start: "08:00", end: "09:00").shift(calendar: c))
        XCTAssertNil(ImportedShift(date: "2026-11-12", start: "8", end: "09:00").shift(calendar: c))
    }

    func testDecodesClaudeAnswer() throws {
        let json = #"{"shifts":[{"date":"2026-11-12","start":"08:00","end":"16:36","break_minutes":null,"note":null}],"notes":["Нечитаемая строка 15.11"]}"#
        let decoded = try JSONDecoder().decode(ImportedShifts.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.shifts.first?.end, "16:36")
        XCTAssertEqual(decoded.notes.count, 1)
    }
}
