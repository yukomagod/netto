import XCTest
import PDFKit
import NettoCore
@testable import Netto

final class ReportTests: XCTestCase {
    private let c = IsraelCalendar.shared

    /// Заголовки CSV сверяются по-русски, независимо от языка телефона на симуляторе.
    override func setUp() {
        super.setUp()
        L10n.language = .ru
        Fmt.apply(language: .ru)
        Fmt.currencyCode = "ILS"
    }

    func testPageCount() {
        XCTAssertEqual(MonthReportPDF.pageCount(shiftCount: 0), 1)
        XCTAssertEqual(MonthReportPDF.pageCount(shiftCount: 14), 1)
        XCTAssertEqual(MonthReportPDF.pageCount(shiftCount: 15), 2)
        XCTAssertEqual(MonthReportPDF.pageCount(shiftCount: 44), 2)
        XCTAssertEqual(MonthReportPDF.pageCount(shiftCount: 45), 3)
    }

    @MainActor
    func testMonthReportPDFHasAllPages() throws {
        var data = AppData(job: JobRules(name: "Склад", hourlyRate: 45))
        data.shifts = (1...20).map { day in
            Shift.manual(start: c.date(2026, 11, day, 8, 0), end: c.date(2026, 11, day, 17, 0), breakMinutes: 30)
        }
        let month = YearMonth(year: 2026, month: 11)
        let result = MonthCalculator.calculate(month: month, data: data, now: c.date(2026, 12, 1), calendar: c)
        let url = try MonthReportPDF.make(month: month, data: data, result: result)
        let document = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(document.pageCount, 2)
    }

    func testCSVFile() throws {
        var data = AppData(job: JobRules(hourlyRate: 45))
        data.shifts = [Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 17, 0), breakMinutes: 30)]
        let month = YearMonth(year: 2026, month: 11)
        let result = MonthCalculator.calculate(month: month, data: data, now: c.date(2026, 12, 1), calendar: c)
        let text = MonthReportCSV.text(result: result)
        XCTAssertTrue(text.hasPrefix("Строка;Часы;Ставка;Процент;Сумма"))
        XCTAssertTrue(text.contains("На руки;"))
    }
}
