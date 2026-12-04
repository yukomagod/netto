import Foundation

/// Что Claude прочитал в тлуше или договоре. Только то, что видно в документе; nil — не нашёл.
/// Ключи — как в JSON-схеме запроса (snake_case).
public struct DocumentSuggestion: Codable, Equatable, Sendable {
    public struct Tier: Codable, Equatable, Sendable {
        public var afterHours: Decimal
        public var percent: Decimal

        public init(afterHours: Decimal, percent: Decimal) {
            self.afterHours = afterHours
            self.percent = percent
        }

        enum CodingKeys: String, CodingKey {
            case afterHours = "after_hours"
            case percent
        }
    }

    public var documentKind: String
    public var period: String?
    public var employer: String?
    public var positionOriginal: String?
    public var positionRu: String?
    public var hourlyRate: Decimal?
    public var creditPoints: Decimal?
    public var pensionEmployeePercent: Decimal?
    public var kerenEmployeePercent: Decimal?
    public var employmentStart: String?
    public var travelPerDay: Decimal?
    public var travelPerMonth: Decimal?
    public var overtimeTiers: [Tier]?
    public var restPercent: Decimal?
    public var dailyHours: Decimal?
    public var notes: [String]

    public init(documentKind: String = "payslip", period: String? = nil, employer: String? = nil,
                positionOriginal: String? = nil, positionRu: String? = nil, hourlyRate: Decimal? = nil,
                creditPoints: Decimal? = nil, pensionEmployeePercent: Decimal? = nil,
                kerenEmployeePercent: Decimal? = nil, employmentStart: String? = nil, travelPerDay: Decimal? = nil,
                travelPerMonth: Decimal? = nil, overtimeTiers: [Tier]? = nil, restPercent: Decimal? = nil,
                dailyHours: Decimal? = nil, notes: [String] = []) {
        self.documentKind = documentKind
        self.period = period
        self.employer = employer
        self.positionOriginal = positionOriginal
        self.positionRu = positionRu
        self.hourlyRate = hourlyRate
        self.creditPoints = creditPoints
        self.pensionEmployeePercent = pensionEmployeePercent
        self.kerenEmployeePercent = kerenEmployeePercent
        self.employmentStart = employmentStart
        self.travelPerDay = travelPerDay
        self.travelPerMonth = travelPerMonth
        self.overtimeTiers = overtimeTiers
        self.restPercent = restPercent
        self.dailyHours = dailyHours
        self.notes = notes
    }

    enum CodingKeys: String, CodingKey {
        case documentKind = "document_kind"
        case period, employer
        case positionOriginal = "position_original"
        case positionRu = "position_ru"
        case hourlyRate = "hourly_rate"
        case creditPoints = "credit_points"
        case pensionEmployeePercent = "pension_employee_percent"
        case kerenEmployeePercent = "keren_employee_percent"
        case employmentStart = "employment_start"
        case travelPerDay = "travel_per_day"
        case travelPerMonth = "travel_per_month"
        case overtimeTiers = "overtime_tiers"
        case restPercent = "rest_percent"
        case dailyHours = "daily_hours"
        case notes
    }
}

/// Что из прочитанного можно перенести в настройки — пользователь выбирает сам.
public enum SuggestionField: String, CaseIterable, Sendable {
    case employer
    case position
    case hourlyRate
    case creditPoints
    case pension
    case keren
    case employmentStart
    case travel
    case overtimeTiers
    case restPercent
    case dailyGoal
}

extension DocumentSuggestion {
    public var position: String? {
        let ru = positionRu?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ru, !ru.isEmpty { return ru }
        let original = positionOriginal?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (original?.isEmpty ?? true) ? nil : original
    }

    public func startDate(calendar: IsraelCalendar) -> Date? {
        guard let text = employmentStart else { return nil }
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, ImportedShift.isRealDay(parts[0], parts[1], parts[2]) else { return nil }
        return calendar.date(parts[0], parts[1], parts[2])
    }

    /// Уровни переработки для расчёта — их два: третий из документа не берётся, а один дополняется вторым,
    /// как по закону (ещё через 2 ч, не меньше 150 %), — иначе после первых двух часов шли бы те же 125 %.
    public var tiers: [OvertimeTier]? {
        guard let overtimeTiers, !overtimeTiers.isEmpty else { return nil }
        var result = Array(overtimeTiers
            .map { tier in
                var minutes = tier.afterHours * 60
                var rounded = Decimal()
                NSDecimalRound(&rounded, &minutes, 0, .plain)
                return OvertimeTier(afterMinutes: NSDecimalNumber(decimal: rounded).intValue, percent: tier.percent)
            }
            .sorted { $0.afterMinutes < $1.afterMinutes }
            .prefix(2))
        if result.count == 1 {
            result.append(OvertimeTier(afterMinutes: result[0].afterMinutes + 120, percent: max(150, result[0].percent)))
        }
        return result
    }

    public var travelRule: TravelRule? {
        if let travelPerDay { return .perWorkDay(travelPerDay) }
        if let travelPerMonth { return .perMonth(travelPerMonth) }
        return nil
    }

    public var goal: DailyGoal? {
        guard var hours = dailyHours, hours > 0 else { return nil }
        hours *= 60
        var rounded = Decimal()
        NSDecimalRound(&rounded, &hours, 0, .plain)
        return .hours(minutes: NSDecimalNumber(decimal: rounded).intValue)
    }

    /// Поля, которые есть в документе и отличаются от текущих настроек.
    public func fields(job: JobRules, tax: TaxProfile, calendar: IsraelCalendar) -> [SuggestionField] {
        SuggestionField.allCases.filter { field in
            switch field {
            case .employer: return employer.map { !$0.isEmpty && $0 != job.name } ?? false
            case .position: return position.map { $0 != job.position } ?? false
            case .hourlyRate: return hourlyRate.map { $0 > 0 && $0 != job.hourlyRate } ?? false
            case .creditPoints: return creditPoints.map { $0 != tax.creditPoints } ?? false
            case .pension: return pensionEmployeePercent.map { $0 != tax.pensionEmployeePercent } ?? false
            case .keren: return kerenEmployeePercent.map { $0 != tax.kerenEmployeePercent } ?? false
            case .employmentStart: return startDate(calendar: calendar).map { $0 != job.employmentStart } ?? false
            // Поездки платятся вместо проезда за день: проезд из тлуша их не отменяет.
            case .travel: return job.travel != .trips && (travelRule.map { $0 != job.travel } ?? false)
            case .overtimeTiers: return tiers.map { $0 != job.overtimeTiers } ?? false
            case .restPercent: return restPercent.map { $0 != job.percents.rest } ?? false
            case .dailyGoal: return goal.map { $0 != job.dailyGoal } ?? false
            }
        }
    }

    /// Перенести выбранные поля в настройки. Остальное не трогается.
    public func apply(_ selected: Set<SuggestionField>, job: inout JobRules, tax: inout TaxProfile,
                      calendar: IsraelCalendar) {
        for field in selected {
            switch field {
            case .employer: if let employer { job.name = employer }
            case .position: if let position { job.position = position }
            case .hourlyRate: if let hourlyRate { job.hourlyRate = hourlyRate }
            case .creditPoints: if let creditPoints { tax.creditPoints = creditPoints }
            case .pension: if let pensionEmployeePercent { tax.pensionEmployeePercent = pensionEmployeePercent }
            case .keren: if let kerenEmployeePercent { tax.kerenEmployeePercent = kerenEmployeePercent }
            case .employmentStart: if let date = startDate(calendar: calendar) { job.employmentStart = date }
            case .travel: if let travelRule { job.travel = travelRule }
            case .overtimeTiers: if let tiers { job.overtimeTiers = tiers }
            case .restPercent: if let restPercent { job.percents.rest = restPercent }
            case .dailyGoal: if let goal { job.dailyGoal = goal }
            }
        }
        if selected.contains(.restPercent) || selected.contains(.overtimeTiers) {
            job.percents = Self.keepingRestOvertime(job.percents, tiers: job.overtimeTiers,
                                                    israel: job.jurisdiction == .israel)
        }
    }

    /// Переработка в шабат и праздник — не дешевле самого шабата. В Израиле надбавки складываются: шабат и ещё
    /// 25 % (первая переработка), шабат и ещё 50 % (вторая) — 200 % в шабат делают переработку 225 % и 250 %.
    static func keepingRestOvertime(_ percents: OvertimePercents, tiers: [OvertimeTier], israel: Bool) -> OvertimePercents {
        var result = percents
        let first = israel ? (tiers.first?.percent ?? 125) - 100 : 0
        let second = israel ? (tiers.dropFirst().first?.percent ?? 150) - 100 : 0
        result.restOt1 = max(result.restOt1, result.rest + max(0, first))
        result.restOt2 = max(result.restOt2, result.rest + max(0, second), result.restOt1)
        return result
    }
}
