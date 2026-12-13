import Foundation
import NettoCore

/// Что прислать Claude: PDF как документ, фото как JPEG, таблицу или текст — как текст.
enum DocumentPayload: Equatable {
    case pdf(Data)
    case jpeg(Data)
    case text(String)

    var size: Int {
        switch self {
        case let .pdf(data), let .jpeg(data): return data.count
        case let .text(text): return text.utf8.count
        }
    }
}

enum DocumentKind: String, Identifiable {
    case payslip
    case contract

    var id: String { rawValue }
    var title: String { self == .payslip ? L("тлуш") : L("договор") }

    /// Запрос и поля (נקודות זיכוי, קרן השתלמות, נסיעות…) — для израильских тлушей и договоров.
    /// В других странах заполнение из документа не предлагается: поля там другие (tax code, W-4…).
    static func isSupported(in country: Country) -> Bool {
        country == .israel
    }
}

/// Ошибки чтения документа — каждая с понятным текстом и тем, что делать.
enum ClaudeError: Error, Equatable {
    case noKey
    case invalidKey
    case billing
    case rateLimited
    case overloaded
    case network
    case refused
    case unreadable
    case wrongDocument
    case tooLarge
    /// Файл не открыть: не PDF, не фото и не текст в известной кодировке.
    case unsupportedFile
    case server(Int)

    var message: String {
        switch self {
        case .unsupportedFile: return L("Этот файл не открыть. Пришли PDF, фото или таблицу (CSV).")
        case .noKey: return L("Нет ключа Claude. Добавь его в Настройках, раздел «Ключ Claude».")
        case .invalidKey: return L("Ключ не подошёл. Проверь его на console.anthropic.com и вставь заново.")
        case .billing: return L("На балансе Claude закончились деньги. Пополни его на console.anthropic.com.")
        case .rateLimited: return L("Слишком много запросов. Подожди минуту и попробуй снова.")
        case .overloaded: return L("Claude сейчас перегружен. Попробуй через пару минут.")
        case .network: return L("Нет связи с интернетом. Проверь сеть и попробуй снова.")
        case .refused: return L("Claude не стал читать этот документ. Попробуй другое фото или PDF.")
        case .unreadable: return L("Не получилось прочитать документ. Сфотографируй ровнее, целиком и при хорошем свете.")
        case .wrongDocument: return L("Это не похоже на нужный документ. Проверь, что выбран тлуш или договор.")
        case .tooLarge: return L("Файл слишком большой. Пришли PDF поменьше или фото.")
        case let .server(code): return L("Ошибка на стороне Claude (%@). Попробуй позже.", code)
        }
    }
}

/// Чтение тлуша и договора через Claude Messages API (REST: официального Swift SDK нет).
/// Ответ — строго по JSON-схеме; документ уходит только по нажатию пользователя и с его ключом.
enum ClaudeClient {
    static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let model = "claude-opus-5-5"
    static let apiVersion = "2026-10-21"
    static let maxBytes = 20_000_000

    /// Тлуш или договор → поля для настроек.
    static func read(_ document: DocumentPayload, kind: DocumentKind, key: String?,
                     session: URLSession = .shared) async throws -> DocumentSuggestion {
        let data = try await send(body(document, kind: kind), size: document.size, key: key, session: session)
        return try suggestion(from: data)
    }

    /// Экспорт другого приложения, отчёт часов или скриншот → смены. Claude получает сегодняшнюю дату и страну:
    /// год для дат без года и порядок дня и месяца.
    static func readShifts(_ document: DocumentPayload, key: String?, today: Date = Date(), country: Country = .israel,
                           session: URLSession = .shared) async throws -> ImportedShifts {
        let data = try await send(shiftsBody(document, today: today, country: country), size: document.size, key: key,
                                  session: session)
        return try shifts(from: data)
    }

    /// Тлуш → его строки для проверки против расчёта Netto.
    static func readPayslip(_ document: DocumentPayload, key: String?,
                            session: URLSession = .shared) async throws -> PayslipFigures {
        let data = try await send(payslipBody(document), size: document.size, key: key, session: session)
        return try payslipFigures(from: data)
    }

    private static func send(_ body: Data, size: Int, key: String?, session: URLSession) async throws -> Data {
        guard let key, !key.isEmpty else { throw ClaudeError.noKey }
        guard size <= maxBytes else { throw ClaudeError.tooLarge }
        var request = URLRequest(url: endpoint, timeoutInterval: 180)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        if let bridge = bridge(from: key) {
            // Мост на ПК (tools/claude-bridge.mjs): Claude по подписке вместо API-ключа.
            request.url = bridge.url
            request.setValue("Bearer " + bridge.token, forHTTPHeaderField: "authorization")
        } else {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        }
        request.httpBody = body
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw ClaudeError.network
        }
        if let failure = Self.error(status: (response as? HTTPURLResponse)?.statusCode ?? 0) {
            throw failure
        }
        return data
    }

    /// Вместо ключа можно вставить адрес моста с токеном: `http://100.x.y.z:8787#токен`.
    static func bridge(from key: String) -> (url: URL, token: String)? {
        guard key.hasPrefix("http://") || key.hasPrefix("https://") else { return nil }
        let parts = key.split(separator: "#", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[1].isEmpty else { return nil }
        var base = parts[0]
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/v1/messages") else { return nil }
        return (url, parts[1])
    }

    static func request(_ document: DocumentPayload, kind: DocumentKind, key: String) throws -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 180)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        request.httpBody = try body(document, kind: kind)
        return request
    }

    static func body(_ document: DocumentPayload, kind: DocumentKind) throws -> Data {
        try body(document, system: systemPrompt, instruction: instruction(kind), schema: schema)
    }

    static func shiftsBody(_ document: DocumentPayload, today: Date = Date(), country: Country = .israel,
                           calendar: IsraelCalendar = .shared) throws -> Data {
        try body(document, system: shiftsSystemPrompt,
                 instruction: shiftsInstruction(today: today, country: country, calendar: calendar), schema: shiftsSchema)
    }

    static func payslipBody(_ document: DocumentPayload) throws -> Data {
        try body(document, system: systemPrompt, instruction: payslipInstruction, schema: payslipSchema)
    }

    private static func body(_ document: DocumentPayload, system: String, instruction: String,
                             schema: [String: Any]) throws -> Data {
        let block: [String: Any]
        switch document {
        case let .pdf(data):
            block = ["type": "document",
                     "source": ["type": "base64", "media_type": "application/pdf", "data": data.base64EncodedString()]]
        case let .jpeg(data):
            block = ["type": "image",
                     "source": ["type": "base64", "media_type": "image/jpeg", "data": data.base64EncodedString()]]
        case let .text(text):
            block = ["type": "text", "text": "File contents:\n" + String(text.prefix(200_000))]
        }
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "system": system,
            "output_config": ["format": ["type": "json_schema", "schema": schema]],
            "messages": [["role": "user", "content": [block, ["type": "text", "text": instruction]]]]
        ]
        return try JSONSerialization.data(withJSONObject: body)
    }

    /// Текст ответа: блоки размышлений пропускаются, берётся первый текстовый.
    static func answerText(from data: Data) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ClaudeError.unreadable
        }
        if (json["stop_reason"] as? String) == "refusal" {
            throw ClaudeError.refused
        }
        let blocks = json["content"] as? [[String: Any]] ?? []
        guard let text = blocks.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String else {
            throw ClaudeError.unreadable
        }
        return text
    }

    static func suggestion(from data: Data) throws -> DocumentSuggestion {
        let text = try answerText(from: data)
        guard let suggestion = try? JSONDecoder().decode(DocumentSuggestion.self, from: Data(text.utf8)) else {
            throw ClaudeError.unreadable
        }
        if suggestion.documentKind == "other" {
            throw ClaudeError.wrongDocument
        }
        return suggestion
    }

    static func shifts(from data: Data) throws -> ImportedShifts {
        let text = try answerText(from: data)
        guard let found = try? JSONDecoder().decode(ImportedShifts.self, from: Data(text.utf8)) else {
            throw ClaudeError.unreadable
        }
        return found
    }

    static func payslipFigures(from data: Data) throws -> PayslipFigures {
        let text = try answerText(from: data)
        guard let figures = try? JSONDecoder().decode(PayslipFigures.self, from: Data(text.utf8)) else {
            throw ClaudeError.unreadable
        }
        if figures.documentKind == "other" {
            throw ClaudeError.wrongDocument
        }
        return figures.rounded()
    }

    static func error(status: Int) -> ClaudeError? {
        switch status {
        case 200..<300: return nil
        case 401, 403: return .invalidKey
        case 402: return .billing
        case 413: return .tooLarge
        case 429: return .rateLimited
        case 503, 529: return .overloaded
        default: return .server(status)
        }
    }

    // MARK: - Запрос

    static let systemPrompt = """
    You read Israeli payroll documents: a monthly payslip (תלוש שכר) or an employment contract \
    (חוזה עבודה / הסכם העסקה). Extract only what is printed in the document and never guess. Use null \
    when a value is absent, unclear or unreadable. Numbers are plain numbers without currency signs or \
    thousands separators. Dates are YYYY-MM-DD, a month is YYYY-MM. Never copy personal identifiers \
    (ID numbers, bank accounts, addresses, phone numbers) anywhere in the answer.
    """

    /// Язык заметок Claude — язык приложения (по-английски, так проще модели).
    static var notesLanguage: String {
        switch L10n.language {
        case .ru, .ruIsrael: return "Russian"
        case .en: return "English"
        case .uk: return "Ukrainian"
        case .he: return "Hebrew"
        }
    }

    static func instruction(_ kind: DocumentKind) -> String {
        switch kind {
        case .payslip:
            return """
            This should be a payslip. Fill:
            - period: the salary month (חודש שכר).
            - employer: the company name (חברה).
            - position_original and position_ru: the job title (תפקיד) as written and translated to \(notesLanguage) (position_ru holds the translation whatever the language); null if empty.
            - hourly_rate: the hourly rate (תעריף שעה).
            - credit_points: tax credit points (נקודות זיכוי / נק' זיכוי).
            - pension_employee_percent: the employee pension contribution percent if a pension or קופת גמל deduction is shown (deduction ÷ its base × 100, two decimals); null if there is no such deduction.
            - keren_employee_percent: the employee קרן השתלמות percent, the same way; null if none.
            - employment_start: the start of work (תחילת עבודה).
            - travel_per_day: if both the travel amount (נסיעות) and the working days (ימי עבודה) are shown, amount ÷ days, two decimals.
            - travel_per_month, overtime_tiers, rest_percent, daily_hours: null.
            - notes: up to 5 short notes in \(notesLanguage) about anything unusual or unreadable.
            document_kind: "payslip", or "other" if this is not a payslip.
            """
        case .contract:
            return """
            This should be an employment contract. Fill:
            - employer, position_original and position_ru (title translated to \(notesLanguage); position_ru holds the translation whatever the language), employment_start.
            - hourly_rate: the hourly wage; if only a monthly salary is given, null and say so in notes.
            - overtime_tiers: overtime rules as a list of {after_hours: hours worked in a day after which the rate applies, percent}, e.g. 125% after 8.6 h is {"after_hours": 8.6, "percent": 125}.
            - rest_percent: the pay percent for work on Shabbat and holidays if stated.
            - daily_hours: contracted daily working hours if stated.
            - travel_per_day or travel_per_month: travel reimbursement if stated.
            - pension_employee_percent, keren_employee_percent: employee contribution percents if stated.
            - period, credit_points: null.
            - notes: up to 5 short notes in \(notesLanguage) about important terms (trial period, notice, bonuses).
            document_kind: "contract", or "other" if this is not an employment contract.
            """
        }
    }

    /// Строки тлуша для проверки: только напечатанное за этот месяц, часы — десятичными часами.
    static var payslipInstruction: String {
        """
        This should be a payslip. Copy these lines as printed for the salary month; null if the line is absent:
        - month: the salary month (חודש שכר), YYYY-MM.
        - hourly_rate: the hourly rate (תעריף שעה / ערך שעה).
        - hours_100: hours paid at 100% (שעות רגילות / 100%), including any top-up to a minimum shift (השלמה).
        - hours_125 and hours_150: weekday overtime hours (שעות נוספות) at 125% and at 150%.
        - hours_rest: all hours on Shabbat and holidays together (שעות שבת / חג at 150%, 175% and 200%).
        - travel: the travel payment (נסיעות / החזר הוצאות נסיעה).
        - vacation_pay, sick_pay, holiday_pay: pay for vacation days (דמי חופשה / חופשה), sick days (דמי מחלה / מחלה) and holidays (דמי חגים / חג).
        - gross: total gross pay (סה"כ ברוטו / סה"כ תשלומים).
        - income_tax (מס הכנסה), bituach_leumi (ביטוח לאומי), health (מס בריאות / ביטוח בריאות): the employee deductions.
        - pension: the employee pension deduction (תגמולי עובד / פנסיה / קופת גמל), not the employer's part.
        - net: the net salary (שכר נטו); if only the net to pay (נטו לתשלום) is printed, use it.
        Hours are decimal hours: 8:30 is 8.5. Amounts are for this month, not year-to-date totals (מצטבר).
        - notes: up to 5 short notes in \(notesLanguage): payments and deductions this list does not cover (recovery pay הבראה, bonuses, loans) and anything unreadable.
        document_kind: "payslip", or "other" if this is not a payslip.
        """
    }

    static var payslipSchema: [String: Any] {
        let number: [String: Any] = ["anyOf": [["type": "number"], ["type": "null"]]]
        var properties: [String: Any] = [
            "document_kind": ["type": "string", "enum": ["payslip", "other"]],
            "month": ["anyOf": [["type": "string"], ["type": "null"]]],
            "notes": ["type": "array", "items": ["type": "string"]]
        ]
        for key in ["hourly_rate", "hours_100", "hours_125", "hours_150", "hours_rest", "travel", "vacation_pay",
                    "sick_pay", "holiday_pay", "gross", "income_tax", "bituach_leumi", "health", "pension", "net"] {
            properties[key] = number
        }
        return [
            "type": "object",
            "properties": properties,
            "required": properties.keys.sorted(),
            "additionalProperties": false
        ]
    }

    static let shiftsSystemPrompt = """
    You read records of worked hours: exports and screenshots from shift-tracking apps, timesheets, \
    spreadsheets and attendance reports (for example the Israeli דוח נוכחות). Extract only what is shown \
    and never guess. Never copy personal identifiers (ID numbers, bank accounts, addresses, phone numbers).
    """

    /// Страна по-английски — для запроса.
    static func countryName(_ country: Country) -> String {
        switch country {
        case .israel: return "Israel"
        case .ukraine: return "Ukraine"
        case .uk: return "the United Kingdom"
        case .usa: return "the United States"
        }
    }

    /// Запрос про смены: сегодняшняя дата (год для дат без года, проверка дальних дат) и страна (порядок дня и месяца).
    static func shiftsInstruction(today: Date, country: Country, calendar: IsraelCalendar = .shared) -> String {
        let parts = calendar.calendar.dateComponents([.year, .month, .day], from: today)
        let date = String(format: "%04d-%02d-%02d", parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
        let order = country == .usa ? "month first (MM/DD/YYYY)" : "day first (DD/MM/YYYY or DD.MM.YYYY)"
        return """
        Today is \(date). The worker is in \(countryName(country)): dates like 05/06 are \(order) \
        unless the file clearly shows otherwise (a number above 12 shows which part is the day).
        List every worked shift as {date, start, end, break_minutes, note}:
        - date: the day the shift started, YYYY-MM-DD. If the year is not shown, use the year that puts the date closest to today, not in the future.
        - start and end: local clock time HH:MM, 24-hour (convert AM/PM). If the shift ends after midnight, end is earlier than start.
        - break_minutes: the unpaid break in minutes if shown, otherwise null.
        - note: a short \(notesLanguage) note only if the row has one (sick day, vacation, holiday), otherwise null.
        Skip days without work (absences, totals, headers). Dates more than two years away from today are almost certainly misread: check them again. Put problems (unreadable rows, missing years) into notes in \(notesLanguage).
        """
    }

    static var shiftsSchema: [String: Any] {
        let shift: [String: Any] = [
            "type": "object",
            "properties": [
                "date": ["type": "string"],
                "start": ["type": "string"],
                "end": ["type": "string"],
                "break_minutes": ["anyOf": [["type": "integer"], ["type": "null"]]],
                "note": ["anyOf": [["type": "string"], ["type": "null"]]]
            ],
            "required": ["break_minutes", "date", "end", "note", "start"],
            "additionalProperties": false
        ]
        return [
            "type": "object",
            "properties": ["shifts": ["type": "array", "items": shift], "notes": ["type": "array", "items": ["type": "string"]]],
            "required": ["notes", "shifts"],
            "additionalProperties": false
        ]
    }

    static var schema: [String: Any] {
        func nullable(_ type: String) -> [String: Any] {
            ["anyOf": [["type": type], ["type": "null"]]]
        }
        let tier: [String: Any] = [
            "type": "object",
            "properties": ["after_hours": ["type": "number"], "percent": ["type": "number"]],
            "required": ["after_hours", "percent"],
            "additionalProperties": false
        ]
        let properties: [String: Any] = [
            "document_kind": ["type": "string", "enum": ["payslip", "contract", "other"]],
            "period": nullable("string"),
            "employer": nullable("string"),
            "position_original": nullable("string"),
            "position_ru": nullable("string"),
            "hourly_rate": nullable("number"),
            "credit_points": nullable("number"),
            "pension_employee_percent": nullable("number"),
            "keren_employee_percent": nullable("number"),
            "employment_start": nullable("string"),
            "travel_per_day": nullable("number"),
            "travel_per_month": nullable("number"),
            "overtime_tiers": ["anyOf": [["type": "array", "items": tier], ["type": "null"]]],
            "rest_percent": nullable("number"),
            "daily_hours": nullable("number"),
            "notes": ["type": "array", "items": ["type": "string"]]
        ]
        return [
            "type": "object",
            "properties": properties,
            "required": properties.keys.sorted(),
            "additionalProperties": false
        ]
    }
}
