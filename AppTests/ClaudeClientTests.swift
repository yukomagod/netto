import UIKit
import XCTest
import NettoCore
@testable import Netto

/// Запрос к Claude и разбор ответа — без сети и без настоящих документов.
final class ClaudeClientTests: XCTestCase {
    private func object(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func firstBlock(_ body: [String: Any]) throws -> [String: Any] {
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        let content = try XCTUnwrap(messages.first?["content"] as? [[String: Any]])
        return try XCTUnwrap(content.first)
    }

    func testPDFGoesAsDocumentWithSchema() throws {
        let body = try object(ClaudeClient.body(.pdf(Data("%PDF-1.4".utf8)), kind: .payslip))
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        let block = try firstBlock(body)
        XCTAssertEqual(block["type"] as? String, "document")
        XCTAssertEqual((block["source"] as? [String: Any])?["media_type"] as? String, "application/pdf")
        let format = try XCTUnwrap((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        XCTAssertEqual(format["type"] as? String, "json_schema")
        let schema = try XCTUnwrap(format["schema"] as? [String: Any])
        XCTAssertEqual(schema["additionalProperties"] as? Bool, false)
        XCTAssertTrue((schema["required"] as? [String] ?? []).contains("hourly_rate"))
    }

    func testPhotoGoesAsJPEGImage() throws {
        let block = try firstBlock(object(ClaudeClient.body(.jpeg(Data([0xFF, 0xD8])), kind: .contract)))
        XCTAssertEqual(block["type"] as? String, "image")
        XCTAssertEqual((block["source"] as? [String: Any])?["media_type"] as? String, "image/jpeg")
    }

    func testRequestHeaders() throws {
        let request = try ClaudeClient.request(.jpeg(Data([0xFF])), kind: .contract, key: "test-key")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "test-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
    }

    func testAnswerAfterThinkingIsParsed() throws {
        let inner = #"{"document_kind":"payslip","period":"2026-10","employer":null,"position_original":null,"position_ru":"Кладовщик","hourly_rate":48.5,"credit_points":2.25,"pension_employee_percent":null,"keren_employee_percent":null,"employment_start":null,"travel_per_day":null,"travel_per_month":null,"overtime_tiers":null,"rest_percent":null,"daily_hours":null,"notes":[]}"#
        let response: [String: Any] = [
            "stop_reason": "end_turn",
            "content": [["type": "thinking", "thinking": "…"], ["type": "text", "text": inner]]
        ]
        let found = try ClaudeClient.suggestion(from: JSONSerialization.data(withJSONObject: response))
        XCTAssertEqual(found.creditPoints, Decimal(string: "2.25"))
        XCTAssertEqual(found.position, "Кладовщик")
    }

    func testErrorsAreExplained() throws {
        let refusal = try JSONSerialization.data(withJSONObject: ["stop_reason": "refusal", "content": [] as [Any]])
        XCTAssertThrowsError(try ClaudeClient.suggestion(from: refusal)) { XCTAssertEqual($0 as? ClaudeError, .refused) }
        XCTAssertEqual(ClaudeClient.error(status: 401), .invalidKey)
        XCTAssertEqual(ClaudeClient.error(status: 429), .rateLimited)
        XCTAssertEqual(ClaudeClient.error(status: 529), .overloaded)
        XCTAssertNil(ClaudeClient.error(status: 200))
    }

    func testShiftsRequestCarriesTextFile() throws {
        let body = try object(ClaudeClient.shiftsBody(.text("12.11.2026;08:00;17:00")))
        let block = try firstBlock(body)
        XCTAssertEqual(block["type"] as? String, "text")
        XCTAssertTrue((block["text"] as? String ?? "").contains("12.11.2026"))
        let format = try XCTUnwrap((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        let schema = try XCTUnwrap(format["schema"] as? [String: Any])
        XCTAssertEqual(schema["required"] as? [String], ["notes", "shifts"])
    }

    /// Claude знает сегодняшнюю дату и страну: год для дат без года и порядок дня и месяца (I16).
    func testShiftsInstructionHasTodayAndCountry() throws {
        let c = IsraelCalendar(country: .usa, state: .newYork)
        let body = try object(ClaudeClient.shiftsBody(.text("11/12 9:00 AM 5:00 PM"), today: c.date(2026, 12, 2, 10, 0),
                                                      country: .usa, calendar: c))
        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        let content = try XCTUnwrap(messages.first?["content"] as? [[String: Any]])
        let instruction = try XCTUnwrap(content.last?["text"] as? String)
        XCTAssertTrue(instruction.contains("Today is 2026-12-02"), instruction)
        XCTAssertTrue(instruction.contains("the United States"), instruction)
        XCTAssertTrue(instruction.contains("month first"), instruction)
        let israel = ClaudeClient.shiftsInstruction(today: c.date(2026, 12, 2, 10, 0), country: .israel, calendar: c)
        XCTAssertTrue(israel.contains("day first"), israel)
    }

    /// Должность — на языке приложения; заполнение из тлуша и договора — только для Израиля (I15).
    func testDocumentReadingIsIsraeliAndSpeaksTheAppLanguage() {
        defer { L10n.language = .ru }
        L10n.language = .en
        XCTAssertTrue(ClaudeClient.instruction(.payslip).contains("translated to English"))
        XCTAssertTrue(ClaudeClient.instruction(.contract).contains("translated to English"))
        L10n.language = .uk
        XCTAssertTrue(ClaudeClient.instruction(.payslip).contains("translated to Ukrainian"))
        XCTAssertTrue(DocumentKind.isSupported(in: .israel))
        XCTAssertFalse(DocumentKind.isSupported(in: .uk))
        XCTAssertFalse(DocumentKind.isSupported(in: .usa))
        XCTAssertFalse(DocumentKind.isSupported(in: .ukraine))
    }

    func testShiftsAnswerIsParsed() throws {
        let inner = #"{"shifts":[{"date":"2026-11-12","start":"08:00","end":"17:00","break_minutes":30,"note":null}],"notes":[]}"#
        let response: [String: Any] = ["stop_reason": "end_turn", "content": [["type": "text", "text": inner]]]
        let found = try ClaudeClient.shifts(from: JSONSerialization.data(withJSONObject: response))
        XCTAssertEqual(found.shifts, [ImportedShift(date: "2026-11-12", start: "08:00", end: "17:00", breakMinutes: 30)])
    }

    /// Проверка тлуша: свой запрос со схемой строк тлуша; ответ, где всё null, читается; не тлуш — понятная ошибка.
    func testPayslipCheckRequestAndAnswer() throws {
        let body = try object(ClaudeClient.payslipBody(.pdf(Data("%PDF-1.4".utf8))))
        XCTAssertEqual(try firstBlock(body)["type"] as? String, "document")
        let format = try XCTUnwrap((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        let schema = try XCTUnwrap(format["schema"] as? [String: Any])
        XCTAssertEqual(schema["additionalProperties"] as? Bool, false)
        let required = try XCTUnwrap(schema["required"] as? [String])
        for key in ["month", "hours_125", "hours_rest", "income_tax", "pension", "net"] {
            XCTAssertTrue(required.contains(key), key)
        }
        var answer = Dictionary(uniqueKeysWithValues: required.map { ($0, NSNull() as Any) })
        answer["document_kind"] = "payslip"
        answer["notes"] = ["Есть строка הבראה"]
        answer["hours_125"] = 10
        func response(_ inner: [String: Any]) throws -> Data {
            let text = try XCTUnwrap(String(data: JSONSerialization.data(withJSONObject: inner), encoding: .utf8))
            return try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn",
                                                               "content": [["type": "text", "text": text]]])
        }
        let figures = try ClaudeClient.payslipFigures(from: response(answer))
        XCTAssertEqual(figures.hours125, 10)
        XCTAssertNil(figures.gross)
        XCTAssertEqual(figures.notes, ["Есть строка הבראה"])
        answer["document_kind"] = "other"
        XCTAssertThrowsError(try ClaudeClient.payslipFigures(from: response(answer))) {
            XCTAssertEqual($0 as? ClaudeError, .wrongDocument)
        }
    }

    func testTableFileIsReadAsText() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shifts-\(UUID().uuidString).csv")
        try "12.11.2026;08:00;17:00".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(DocumentLoader.payload(from: url), .text("12.11.2026;08:00;17:00"))
    }

    func testPhotoIsShrunk() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4000, height: 3000), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4000, height: 3000))
        }
        let shrunk = try XCTUnwrap(UIImage(data: XCTUnwrap(ImagePrep.jpeg(image))))
        XCTAssertEqual(max(shrunk.size.width * shrunk.scale, shrunk.size.height * shrunk.scale), 1600)
    }

    func testBridgeAddressInsteadOfKey() {
        let bridge = ClaudeClient.bridge(from: "http://100.64.0.5:8787/#abc123")
        XCTAssertEqual(bridge?.url.absoluteString, "http://100.64.0.5:8787/v1/messages")
        XCTAssertEqual(bridge?.token, "abc123")
        XCTAssertNil(ClaudeClient.bridge(from: "sk-ant-xyz"))
        XCTAssertNil(ClaudeClient.bridge(from: "http://100.64.0.5:8787"))
    }
}
