import XCTest
@testable import NettoCore

/// Проверка тлуша: цифры тлуша против расчёта Netto за тот же месяц.
final class PayslipCheckTests: XCTestCase {
    private let c = IsraelCalendar.shared
    private let november = YearMonth(year: 2026, month: 11)

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    /// Смены по 10 ч в эти дни ноября. Будни 8–10: 8:36 по 100% и 1:24 по 125% в день → 25,8 ч и 4,2 ч.
    private func month(days: [Int] = [8, 9, 10]) -> (MonthResult, JobRules) {
        var job = JobRules(hourlyRate: 50)
        job.travel = .none
        var data = AppData(job: job)
        data.shifts = days.map {
            Shift.manual(start: c.date(2026, 11, $0, 8, 0), end: c.date(2026, 11, $0, 18, 0), breakMinutes: 0)
        }
        return (MonthCalculator.calculate(month: november, data: data, now: c.date(2026, 12, 1), calendar: c), job)
    }

    /// Тлуш, где всё как у Netto, — всё совпадает; строк, которых в тлуше нет, в сверке нет.
    func testMatchingPayslip() {
        let (result, job) = month()
        let figures = PayslipFigures(month: "2026-11", hourlyRate: 50, hours100: d("25.8"), hours125: d("4.2"),
                                     gross: result.gross, incomeTax: result.deductions.incomeTax,
                                     bituachLeumi: result.deductions.bituachLeumi, health: result.deductions.health,
                                     pension: result.deductions.pensionEmployee, net: result.net)
        let check = PayslipCheck.compare(figures, with: result, rules: job)
        XCTAssertEqual(check.count, 9, "ставка, часы 100 и 125, брутто, четыре удержания и нетто")
        XCTAssertTrue(check.allSatisfy(\.matches))
        XCTAssertNil(check.first { $0.field == .travel }, "проезда в тлуше нет — не сверяется")
        XCTAssertEqual(figures.yearMonth, november)
    }

    /// Переработку недоплатили, подоходный удержали больше — против работника; пенсию больше — просто расхождение.
    func testUnderpaidOvertimeAndExtraTax() throws {
        let (result, job) = month()
        let figures = PayslipFigures(hours125: 2, incomeTax: result.deductions.incomeTax + 50,
                                     pension: result.deductions.pensionEmployee + 20)
        let check = PayslipCheck.compare(figures, with: result, rules: job)
        let overtime = try XCTUnwrap(check.first { $0.field == .hours125 })
        XCTAssertFalse(overtime.matches)
        XCTAssertTrue(overtime.againstWorker)
        XCTAssertEqual(overtime.delta, d("-2.2"))
        XCTAssertEqual(overtime.money(rules: job), d("-137.5"), "2,2 ч × 50 ₪ × 125%")
        XCTAssertTrue(try XCTUnwrap(check.first { $0.field == .incomeTax }).againstWorker)
        let pension = try XCTUnwrap(check.first { $0.field == .pension })
        XCTAssertFalse(pension.matches)
        XCTAssertFalse(pension.againstWorker)
        XCTAssertNil(pension.money(rules: job), "у денежной строки разница уже в деньгах")
    }

    /// Часы в шабат — одной строкой: 8:36 по 150% и 1:24 по 175% — это 10 ч в тлуше.
    func testShabbatHoursAreSummed() throws {
        let (result, job) = month(days: [14])
        let rest = try XCTUnwrap(PayslipCheck.compare(PayslipFigures(hoursRest: 10), with: result, rules: job).first)
        XCTAssertEqual(rest.field, .hoursRest)
        XCTAssertEqual(rest.netto, 10)
        XCTAssertTrue(rest.matches)
    }

    /// Ставку сверяют до агоры: 49,10 вместо 50 — расхождение не в пользу работника, хоть разница и меньше 1 ₪.
    func testRateIsComparedToTheAgora() throws {
        let (result, job) = month()
        let lower = try XCTUnwrap(PayslipCheck.compare(PayslipFigures(hourlyRate: d("49.10")), with: result, rules: job).first)
        XCTAssertFalse(lower.matches)
        XCTAssertTrue(lower.againstWorker)
        XCTAssertTrue(try XCTUnwrap(PayslipCheck.compare(PayslipFigures(hourlyRate: 50), with: result, rules: job).first).matches)
    }

    /// Числа из ответа — до сотых: 8,6000000000000001 — это 8,6, а 6 331,705 — 6 331,71.
    func testFiguresAreRoundedToHundredths() {
        let figures = PayslipFigures(hours100: d("8.6000000000000001"), net: d("6331.705")).rounded()
        XCTAssertEqual(figures.hours100, d("8.6"))
        XCTAssertEqual(figures.net, d("6331.71"))
        XCTAssertNil(figures.gross)
    }

    /// Ответ Claude читается: ключи как в схеме запроса, нет строки — null.
    func testDecodesClaudeAnswer() throws {
        let json = #"{"document_kind":"payslip","month":"2026-11","hourly_rate":52,"hours_100":120.5,"hours_125":10,"hours_150":null,"hours_rest":null,"travel":300.4,"vacation_pay":null,"sick_pay":null,"holiday_pay":null,"gross":7012.3,"income_tax":0,"bituach_leumi":73.1,"health":226.5,"pension":381,"net":6331.7,"notes":["премия не найдена"]}"#
        let figures = try JSONDecoder().decode(PayslipFigures.self, from: Data(json.utf8))
        XCTAssertEqual(figures.hours100, d("120.5"))
        XCTAssertNil(figures.hours150)
        XCTAssertEqual(figures.travel, d("300.4"))
        XCTAssertEqual(figures.notes, ["премия не найдена"])
    }
}
