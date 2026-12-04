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

    /// США: месяц первым (11/12/2026 — 12 ноября), время с AM/PM.
    func testAmericanDatesAndAMPM() {
        let csv = """
        Date,In,Out
        11/12/2026,9:00 AM,5:30 PM
        11/13/2026,10:15 pm,6:00 a.m.
        11/14/2026,12:00 PM,12:30 AM
        """
        XCTAssertEqual(ShiftTableParser.parse(csv, monthFirst: true), [
            ImportedShift(date: "2026-11-12", start: "09:00", end: "17:30"),
            ImportedShift(date: "2026-11-13", start: "22:15", end: "06:00"),
            ImportedShift(date: "2026-11-14", start: "12:00", end: "00:30")
        ])
    }

    /// Порядок дня и месяца решается по всему файлу: число больше 12 показывает, где день.
    func testDayMonthOrderComesFromTheFile() {
        let american = "11/12/2026 08:00 16:00\n11/25/2026 08:00 16:00"
        XCTAssertEqual(ShiftTableParser.parse(american).map(\.date), ["2026-11-12", "2026-11-25"])
        let european = "11/12/2026 08:00 16:00\n25/11/2026 08:00 16:00"
        XCTAssertEqual(ShiftTableParser.parse(european, monthFirst: true).map(\.date), ["2026-12-11", "2026-11-25"])
    }

    /// Неясный файл (все числа до 12) — по стране: в США месяц первым, в остальных день.
    func testAmbiguousDatesFollowTheCountry() {
        let line = "05/06/2026 08:00 16:00"
        XCTAssertEqual(ShiftTableParser.parse(line, monthFirst: true).first?.date, "2026-05-06")
        XCTAssertEqual(ShiftTableParser.parse(line).first?.date, "2026-06-05")
    }

    /// Секунды, ISO с «T» (и поясом), 24:00 и третье время, равное длине смены, — не перерыв.
    func testSecondsIsoMidnightAndDurations() {
        let csv = """
        2026-11-12T08:00:00,2026-11-12T16:30:00
        2026-11-15T08:00:00+02:00;2026-11-15T16:00:00+02:00
        12.11.2026 16:00 24:00
        13.11.2026 22:00 01:00 3:00
        14.11.2026 08:00:00 17:00:00 0:30
        """
        XCTAssertEqual(ShiftTableParser.parse(csv), [
            ImportedShift(date: "2026-11-12", start: "08:00", end: "16:30"),
            ImportedShift(date: "2026-11-15", start: "08:00", end: "16:00"),
            ImportedShift(date: "2026-11-12", start: "16:00", end: "24:00"),
            ImportedShift(date: "2026-11-13", start: "22:00", end: "01:00"),
            ImportedShift(date: "2026-11-14", start: "08:00", end: "17:00", breakMinutes: 30)
        ])
    }

    /// 00:00–00:00 — не смена на 24 ч: строка пропускается, а такая смена от Claude не разбирается.
    func testZeroLengthRowsAreDropped() {
        XCTAssertTrue(ShiftTableParser.parse("12.11.2026 00:00 00:00").isEmpty)
        XCTAssertNil(ImportedShift(date: "2026-11-12", start: "08:00", end: "08:00").shift(calendar: c))
    }

    /// 24:00 — полночь следующего дня, а не 23:59.
    func testMidnightEndIsNextDay() throws {
        let shift = try XCTUnwrap(ImportedShift(date: "2026-11-12", start: "16:00", end: "24:00").shift(calendar: c))
        XCTAssertEqual(shift.end, c.date(2026, 11, 13, 0, 0))
        XCTAssertNil(ImportedShift(date: "2026-11-12", start: "24:00", end: "08:00").shift(calendar: c))
    }

    /// Год дальше двух лет от сегодняшнего — скорее всего, ошибка чтения: такая смена не добавляется.
    func testYearsFarFromTodayAreRejected() {
        let now = c.date(2026, 12, 2)
        XCTAssertNotNil(ImportedShift(date: "2024-11-12", start: "08:00", end: "16:00").shift(calendar: c, now: now))
        XCTAssertNotNil(ImportedShift(date: "2028-01-05", start: "08:00", end: "16:00").shift(calendar: c, now: now))
        XCTAssertNil(ImportedShift(date: "2023-11-12", start: "08:00", end: "16:00").shift(calendar: c, now: now))
        XCTAssertNil(ImportedShift(date: "2029-01-05", start: "08:00", end: "16:00").shift(calendar: c, now: now))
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

    /// Вход и выход дважды за день («08:00 12:00 12:30 17:00») — смена 08:00–17:00 с перерывом 30 мин; «всего» перед
    /// перерывом не мешает найти перерыв.
    func testInOutTwiceAndTotalBeforeBreak() {
        XCTAssertEqual(ShiftTableParser.parse("12.11.2026 08:00 12:00 12:30 17:00"),
                       [ImportedShift(date: "2026-11-12", start: "08:00", end: "17:00", breakMinutes: 30)])
        XCTAssertEqual(ShiftTableParser.parse("12.11.2026;08:00;17:30;9:30;0:30"),
                       [ImportedShift(date: "2026-11-12", start: "08:00", end: "17:30", breakMinutes: 30)])
    }

    /// Время с поясом (UTC, «Z») — по часам страны: 06:00Z в ноябре — 08:00 в Израиле.
    func testTimesWithZoneAreLocal() throws {
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Jerusalem"))
        XCTAssertEqual(ShiftTableParser.parse("2026-11-12T06:00:00Z,2026-11-12T14:00:00Z", timeZone: zone),
                       [ImportedShift(date: "2026-11-12", start: "08:00", end: "16:00")])
    }

    /// Невозможной даты нет: 31 ноября не становится 1 декабря, год 20260 — не год.
    func testImpossibleDatesAreSkipped() {
        XCTAssertEqual(ShiftTableParser.parse("31.11.2026 08:00 16:00"), [])
        XCTAssertNil(ImportedShift(date: "2026-02-30", start: "08:00", end: "16:00").shift(calendar: c))
        XCTAssertNil(ImportedShift(date: "20260-11-12", start: "08:00", end: "16:00").shift(calendar: c))
    }

    /// «Пришёл; ушёл; перерыв; всего» — не две пары «пришёл–ушёл»: перерыв и всего — длительности, а не время.
    func testBreakAndTotalColumnsAreNotInOutPairs() {
        XCTAssertEqual(ShiftTableParser.parse("12.11.2026;08:00;16:00;0:30;7:30"),
                       [ImportedShift(date: "2026-11-12", start: "08:00", end: "16:00", breakMinutes: 30)])
        XCTAssertEqual(ShiftTableParser.parse("12.11.2026 09:00 18:00 8:30 8:36"),
                       [ImportedShift(date: "2026-11-12", start: "09:00", end: "18:00", breakMinutes: nil)])
        XCTAssertEqual(ShiftTableParser.parse("12.11.2026;16:00;23:00;0:30;6:30"),
                       [ImportedShift(date: "2026-11-12", start: "16:00", end: "23:00", breakMinutes: 30)])
        // Ночная смена с перерывом после полуночи — по-прежнему пары.
        XCTAssertEqual(ShiftTableParser.parse("12.11.2026 22:00 02:00 02:30 06:00"),
                       [ImportedShift(date: "2026-11-12", start: "22:00", end: "06:00", breakMinutes: 30)])
    }
}
