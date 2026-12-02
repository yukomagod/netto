import Foundation

/// Окно шабата: с пятницы `fridayFromMinute` (минута суток) до субботы `saturdayToMinute`.
public enum RestWindowRule: Codable, Equatable, Sendable {
    case fixed(fridayFromMinute: Int, saturdayToMinute: Int)
}

public enum TravelRule: Codable, Equatable, Sendable {
    case none
    case perWorkDay(Decimal)
    case perMonth(Decimal)
}

/// Цель на день: оплачиваемые минуты или сумма в валюте.
public enum DailyGoal: Codable, Equatable, Sendable {
    case hours(minutes: Int)
    case money(Decimal)
}

/// Уровень переработки: после скольких оплаченных минут смены и сколько процентов.
public struct OvertimeTier: Codable, Equatable, Sendable {
    public var afterMinutes: Int
    public var percent: Decimal

    public init(afterMinutes: Int, percent: Decimal) {
        self.afterMinutes = afterMinutes
        self.percent = percent
    }

    /// По закону: после 8:36 — 125 %, ещё через 2 ч — 150 %.
    public static let law: [OvertimeTier] = [
        OvertimeTier(afterMinutes: 516, percent: 125),
        OvertimeTier(afterMinutes: 636, percent: 150)
    ]
}

/// Проценты для обычных часов и для шабата/праздника (и переработки в шабат).
public struct OvertimePercents: Codable, Equatable, Sendable {
    public var base: Decimal
    public var rest: Decimal
    public var restOt1: Decimal
    public var restOt2: Decimal

    public init(base: Decimal = 100, rest: Decimal = 150, restOt1: Decimal = 175, restOt2: Decimal = 200) {
        self.base = base
        self.rest = rest
        self.restOt1 = restOt1
        self.restOt2 = restOt2
    }

    public static let standard = OvertimePercents()
}

/// Правила работы. Значения по умолчанию — по закону Израиля 2026.
public struct JobRules: Codable, Equatable, Sendable {
    public var name: String
    public var hourlyRate: Decimal
    public var restWindow: RestWindowRule
    public var holidaysAsRest: Bool
    public var nightRule: Bool
    public var weeklyOvertime: Bool
    public var hashlamaMinMinutes: Int
    public var travel: TravelRule
    public var overtimeTiers: [OvertimeTier]
    public var percents: OvertimePercents
    public var employmentStart: Date?
    public var hadPensionFundBefore: Bool
    public var dailyGoal: DailyGoal
    /// Должность (תפקיד), как в тлуше или договоре. Необязательная — старые файлы читаются без неё.
    public var position: String?

    public init(name: String = "Работа",
                hourlyRate: Decimal,
                restWindow: RestWindowRule = .fixed(fridayFromMinute: 960, saturdayToMinute: 1140),
                holidaysAsRest: Bool = true,
                nightRule: Bool = true,
                weeklyOvertime: Bool = true,
                hashlamaMinMinutes: Int = 0,
                travel: TravelRule = .perWorkDay(Decimal(string: "22.60")!),
                overtimeTiers: [OvertimeTier] = OvertimeTier.law,
                percents: OvertimePercents = .standard,
                employmentStart: Date? = nil,
                hadPensionFundBefore: Bool = false,
                dailyGoal: DailyGoal = .hours(minutes: 516)) {
        self.name = name
        self.hourlyRate = hourlyRate
        self.restWindow = restWindow
        self.holidaysAsRest = holidaysAsRest
        self.nightRule = nightRule
        self.weeklyOvertime = weeklyOvertime
        self.hashlamaMinMinutes = hashlamaMinMinutes
        self.travel = travel
        self.overtimeTiers = overtimeTiers
        self.percents = percents
        self.employmentStart = employmentStart
        self.hadPensionFundBefore = hadPensionFundBefore
        self.dailyGoal = dailyGoal
    }

    /// «Как по закону»: правила расчёта — по закону Израиля 2026, а личное (название, должность, ставка,
    /// дата начала, пенсионный фонд, цель дня) остаётся как было.
    public func resettingRulesToLaw() -> JobRules {
        let law = JobRules(hourlyRate: hourlyRate)
        var result = self
        result.restWindow = law.restWindow
        result.holidaysAsRest = law.holidaysAsRest
        result.nightRule = law.nightRule
        result.weeklyOvertime = law.weeklyOvertime
        result.hashlamaMinMinutes = law.hashlamaMinMinutes
        result.travel = law.travel
        result.overtimeTiers = law.overtimeTiers
        result.percents = law.percents
        return result
    }
}
