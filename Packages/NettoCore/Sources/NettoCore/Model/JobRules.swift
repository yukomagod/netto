import Foundation

public enum WeekType: String, Codable, Sendable {
    case fiveDay
    case sixDay
}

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

/// Проценты оплаты по категориям часов.
public struct OvertimePercents: Codable, Equatable, Sendable {
    public var base: Decimal
    public var ot1: Decimal
    public var ot2: Decimal
    public var rest: Decimal
    public var restOt1: Decimal
    public var restOt2: Decimal

    public init(base: Decimal = 100, ot1: Decimal = 125, ot2: Decimal = 150,
                rest: Decimal = 150, restOt1: Decimal = 175, restOt2: Decimal = 200) {
        self.base = base
        self.ot1 = ot1
        self.ot2 = ot2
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
    public var weekType: WeekType
    public var restWindow: RestWindowRule
    public var holidaysAsRest: Bool
    public var nightRule: Bool
    public var weeklyOvertime: Bool
    public var hashlamaMinMinutes: Int
    public var travel: TravelRule
    public var otTier1Minutes: Int
    public var percents: OvertimePercents
    public var employmentStart: Date?
    public var hadPensionFundBefore: Bool
    public var dailyGoal: DailyGoal

    public init(name: String = "Работа",
                hourlyRate: Decimal,
                weekType: WeekType = .fiveDay,
                restWindow: RestWindowRule = .fixed(fridayFromMinute: 960, saturdayToMinute: 1140),
                holidaysAsRest: Bool = true,
                nightRule: Bool = true,
                weeklyOvertime: Bool = true,
                hashlamaMinMinutes: Int = 0,
                travel: TravelRule = .perWorkDay(Decimal(string: "22.60")!),
                otTier1Minutes: Int = 120,
                percents: OvertimePercents = .standard,
                employmentStart: Date? = nil,
                hadPensionFundBefore: Bool = false,
                dailyGoal: DailyGoal = .hours(minutes: 516)) {
        self.name = name
        self.hourlyRate = hourlyRate
        self.weekType = weekType
        self.restWindow = restWindow
        self.holidaysAsRest = holidaysAsRest
        self.nightRule = nightRule
        self.weeklyOvertime = weeklyOvertime
        self.hashlamaMinMinutes = hashlamaMinMinutes
        self.travel = travel
        self.otTier1Minutes = otTier1Minutes
        self.percents = percents
        self.employmentStart = employmentStart
        self.hadPensionFundBefore = hadPensionFundBefore
        self.dailyGoal = dailyGoal
    }
}
