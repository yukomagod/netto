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
        XCTAssertEqual(MonthReportPDF.pageCount(shiftCount: 13), 1)
        XCTAssertEqual(MonthReportPDF.pageCount(shiftCount: 14), 2)
        XCTAssertEqual(MonthReportPDF.pageCount(shiftCount: 43), 2)
        XCTAssertEqual(MonthReportPDF.pageCount(shiftCount: 44), 3)
    }

    @MainActor
    func testMonthReportPDFHasAllPages() throws {
        var data = AppData(job: JobRules(name: "Склад", hourlyRate: 45))
        data.shifts = (1...20).map { day in
            Shift.manual(start: c.date(2026, 11, day, 8, 0), end: c.date(2026, 11, day, 17, 0), breakMinutes: 30)
        }
        let month = YearMonth(year: 2026, month: 11)
        let result = MonthCalculator.calculate(month: month, data: data, now: c.date(2026, 12, 1), calendar: c)
        let url = try MonthReportPDF.make(month: month, data: data, result: result, now: c.date(2026, 12, 1))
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

    /// Средняя смена месяца — отдельной строкой: 9 часов с получасовым перерывом = 8:30.
    func testCSVHasAverageShift() {
        var data = AppData(job: JobRules(hourlyRate: 45))
        data.shifts = [Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 17, 0), breakMinutes: 30)]
        let month = YearMonth(year: 2026, month: 11)
        let result = MonthCalculator.calculate(month: month, data: data, now: c.date(2026, 12, 1), calendar: c)
        XCTAssertTrue(MonthReportCSV.text(result: result, shifts: data.shifts, calendar: c).contains("Средняя смена;8:30"))
        XCTAssertFalse(MonthReportCSV.text(result: result, calendar: c).contains("Средняя смена"))
    }

    /// В таблице CSV — строка «Поездки» и список поездок месяца с местом, км и формулой.
    func testCSVListsTrips() {
        let c = IsraelCalendar.shared
        let dimona = TripPlace(name: "Димона", price: 200)
        var data = AppData(job: JobRules(hourlyRate: 40))
        data.job.travel = .trips
        data.tripSettings = TripSettings(places: [dimona], ratePerKm: Decimal(string: "0.34")!, thresholdKm: 75,
                                         paidLegs: .roundTrip)
        data.trips = [
            Trip(start: c.date(2026, 12, 3, 7, 0), end: c.date(2026, 12, 3, 8, 30), meters: 60_000),
            Trip(start: c.date(2026, 12, 4, 7, 0), end: c.date(2026, 12, 4, 9, 0), meters: 150_000,
                 placeID: dimona.id, placeName: "Димона"),
            Trip(start: c.date(2026, 11, 28, 7, 0), end: c.date(2026, 11, 28, 8, 0), meters: 90_000)
        ]
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 12), data: data,
                                               now: c.date(2026, 12, 20, 12, 0))
        let text = MonthReportCSV.text(result: result, trips: data.trips, settings: data.tripSettings)
        XCTAssertTrue(text.contains("Поездки;"), text)
        XCTAssertTrue(text.contains("Поездка;Место;Км;Время;Сумма;Формула"), text)
        XCTAssertTrue(text.contains("Димона"), text)
        XCTAssertTrue(text.contains("(120 − 75) × 0,34"), text)
        XCTAssertEqual(text.components(separatedBy: "\n").filter { $0.contains("цена места") || $0.contains("× 0,34") }.count, 2,
                       "ноябрьская поездка в декабрьский отчёт не попадает")
    }

    /// Проезд за день, а не поездки — таблицы поездок в CSV нет: её сумма не была бы в зарплате.
    func testCSVSkipsTripsWhenTravelIsDaily() {
        let c = IsraelCalendar.shared
        var data = AppData(job: JobRules(hourlyRate: 40))
        data.tripSettings = TripSettings(ratePerKm: Decimal(string: "0.34")!, thresholdKm: 75)
        data.trips = [Trip(start: c.date(2026, 12, 3, 7, 0), end: c.date(2026, 12, 3, 8, 30), meters: 160_000)]
        data.shifts = [Shift(start: c.date(2026, 12, 3, 9, 0), end: c.date(2026, 12, 3, 17, 0))]
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 12), data: data,
                                               now: c.date(2026, 12, 20, 12, 0))
        let text = MonthReportCSV.text(result: result, trips: data.trips, settings: data.tripSettings)
        XCTAssertFalse(text.contains("Поездка;Место"), text)
    }

    /// Просмотр CSV в приложении: «;», поля в кавычках (с «;» и двойной кавычкой внутри), BOM, пустая строка.
    func testCSVTableParsesQuotesAndBOM() {
        let text = "\u{FEFF}Строка;Сумма\nБазовая;100\n\nПоездка;Место\n2 дек.;\"Склад; ворота 3\"\n"
        XCTAssertEqual(ReportTable.rows(from: text),
                       [["Строка", "Сумма"], ["Базовая", "100"], [""], ["Поездка", "Место"], ["2 дек.", "Склад; ворота 3"]])
        XCTAssertEqual(ReportTable.rows(from: "\"a \"\"b\"\"\";c"), [["a \"b\"", "c"]])
    }

    /// Настоящая таблица месяца читается обратно: каждая строка CSV — строка просмотра.
    /// В просмотре таблицы сумма — сразу после названия: на узком экране она видна без прокрутки. Файл — как был.
    func testCSVPreviewPutsAmountSecond() {
        let rows = [["Строка", "Часы", "Ставка", "Процент", "Сумма"], ["Обычные часы", "8", "45", "100", "360"],
                    ["Брутто", "", "", "", "360"], [""],
                    ["Поездка", "Место", "Км", "Время", "Сумма", "Формула"]]
        XCTAssertEqual(CSVTable.displayRows(rows), [
            ["Строка", "Сумма", "Часы", "Ставка", "Процент"], ["Обычные часы", "360", "8", "45", "100"],
            ["Брутто", "360", "", "", ""], [""],
            ["Поездка", "Сумма", "Место", "Км", "Время", "Формула"]
        ])
    }

    func testCSVPreviewReadsMonthTable() throws {
        let c = IsraelCalendar.shared
        var data = AppData(job: JobRules(hourlyRate: 40))
        data.shifts = [Shift(start: c.date(2026, 12, 3, 9, 0), end: c.date(2026, 12, 3, 17, 0))]
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 12), data: data,
                                               now: c.date(2026, 12, 20, 12, 0))
        let url = try MonthReportCSV.write(month: YearMonth(year: 2026, month: 12), result: result)
        let rows = ReportTable.rows(fromFile: url)
        XCTAssertEqual(rows.first, ["Строка", "Часы", "Ставка", "Процент", "Сумма"])
        XCTAssertEqual(rows.count, MonthReportCSV.text(result: result).components(separatedBy: "\n").count)
    }

    /// Числа в CSV — без пробелов между разрядами: Excel и Numbers читают их как числа, а не как текст.
    func testCSVNumbersHaveNoGroupSeparators() {
        var data = AppData(job: JobRules(hourlyRate: 45))
        data.shifts = (1...20).map { day in
            Shift.manual(start: c.date(2026, 11, day, 8, 0), end: c.date(2026, 11, day, 17, 0), breakMinutes: 30)
        }
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 11), data: data,
                                               now: c.date(2026, 12, 1), calendar: c)
        XCTAssertGreaterThan(result.gross, 1000)
        let gross = MonthReportCSV.text(result: result).components(separatedBy: "\n").first { $0.hasPrefix("Брутто;") }
        let amount = gross?.components(separatedBy: ";").last ?? ""
        XCTAssertFalse(amount.isEmpty)
        for separator in [" ", "\u{00A0}", "\u{202F}", "."] {
            XCTAssertFalse(amount.contains(separator), amount)
        }
    }
}
