import XCTest
@testable import NettoCore

/// Прочитанное из документа: разбор ответа и перенос только выбранного. Данные вымышленные.
final class DocumentSuggestionTests: XCTestCase {
    let c = IsraelCalendar.shared

    private let sample = """
    {
      "document_kind": "contract",
      "period": null,
      "employer": "Пример Лтд",
      "position_original": "מחסנאי",
      "position_ru": "Кладовщик",
      "hourly_rate": 48.5,
      "credit_points": null,
      "pension_employee_percent": 6,
      "keren_employee_percent": 2.5,
      "employment_start": "2025-03-15",
      "travel_per_day": 18.5,
      "travel_per_month": null,
      "overtime_tiers": [{"after_hours": 10, "percent": 150}, {"after_hours": 8, "percent": 125}],
      "rest_percent": 150,
      "daily_hours": 8,
      "notes": ["Испытательный срок 3 месяца"]
    }
    """

    private func decoded() throws -> DocumentSuggestion {
        try JSONDecoder().decode(DocumentSuggestion.self, from: Data(sample.utf8))
    }

    func testDecodesAnswer() throws {
        let s = try decoded()
        XCTAssertEqual(s.position, "Кладовщик")
        XCTAssertEqual(s.hourlyRate, Decimal(string: "48.5"))
        XCTAssertEqual(s.tiers, [OvertimeTier(afterMinutes: 480, percent: 125), OvertimeTier(afterMinutes: 600, percent: 150)])
        XCTAssertEqual(s.travelRule, .perWorkDay(Decimal(string: "18.5")!))
        XCTAssertEqual(s.goal, .hours(minutes: 480))
        XCTAssertEqual(s.startDate(calendar: c), c.date(2025, 3, 15))
    }

    func testOnlyDifferentValuesAreOffered() throws {
        let s = try decoded()
        var job = JobRules(hourlyRate: Decimal(string: "48.5")!)
        job.percents.rest = 150
        let fields = s.fields(job: job, tax: TaxProfile(), calendar: c)
        XCTAssertFalse(fields.contains(.hourlyRate))
        XCTAssertFalse(fields.contains(.restPercent))
        XCTAssertFalse(fields.contains(.pension))
        XCTAssertFalse(fields.contains(.creditPoints))
        XCTAssertTrue(fields.contains(.keren))
        XCTAssertTrue(fields.contains(.overtimeTiers))
        XCTAssertTrue(fields.contains(.position))
    }

    func testAppliesOnlySelected() throws {
        let s = try decoded()
        var job = JobRules(hourlyRate: 40)
        var tax = TaxProfile()
        s.apply([.position, .keren, .overtimeTiers], job: &job, tax: &tax, calendar: c)
        XCTAssertEqual(job.position, "Кладовщик")
        XCTAssertEqual(tax.kerenEmployeePercent, Decimal(string: "2.5"))
        XCTAssertEqual(job.overtimeTiers.first, OvertimeTier(afterMinutes: 480, percent: 125))
        XCTAssertEqual(job.hourlyRate, 40)
        XCTAssertEqual(job.name, "Работа")
        XCTAssertEqual(job.travel, .perWorkDay(Decimal(string: "22.60")!))
    }

    /// Тлуш с проездом за день не отменяет поездки: поле проезда не предлагается.
    func testPayslipTravelDoesNotUndoTrips() {
        let suggestion = DocumentSuggestion(travelPerDay: Decimal(string: "22.6"))
        var job = JobRules(hourlyRate: 40)
        job.travel = .trips
        XCTAssertFalse(suggestion.fields(job: job, tax: TaxProfile(), calendar: c).contains(.travel))
        job.travel = .perWorkDay(10)
        XCTAssertTrue(suggestion.fields(job: job, tax: TaxProfile(), calendar: c).contains(.travel))
    }
}
