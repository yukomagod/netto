import Foundation

/// Месяц года.
public struct YearMonth: Codable, Hashable, Comparable, Sendable {
    public var year: Int
    public var month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public static func < (lhs: YearMonth, rhs: YearMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    public func adding(months: Int) -> YearMonth {
        let index = year * 12 + (month - 1) + months
        return YearMonth(year: index / 12, month: index % 12 + 1)
    }
}

/// Налоговые параметры работника.
public struct TaxProfile: Codable, Equatable, Sendable {
    public var creditPoints: Decimal
    public var pensionEmployeePercent: Decimal
    public var kerenEmployeePercent: Decimal
    public var applyIsraeliTax: Bool

    public init(creditPoints: Decimal = Decimal(string: "2.25")!, pensionEmployeePercent: Decimal = 6,
                kerenEmployeePercent: Decimal = 0, applyIsraeliTax: Bool = true) {
        self.creditPoints = creditPoints
        self.pensionEmployeePercent = pensionEmployeePercent
        self.kerenEmployeePercent = kerenEmployeePercent
        self.applyIsraeliTax = applyIsraeliTax
    }
}

/// Разовая доплата месяца (бонус, «день выборов» и т. п.).
public struct MonthExtra: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var month: YearMonth
    public var title: String
    public var amount: Decimal
    public var taxable: Bool
    public var pensionable: Bool

    public init(id: UUID = UUID(), month: YearMonth, title: String, amount: Decimal,
                taxable: Bool = true, pensionable: Bool = false) {
        self.id = id
        self.month = month
        self.title = title
        self.amount = amount
        self.taxable = taxable
        self.pensionable = pensionable
    }
}

/// Как показывать «Заработано» во время смены.
public enum EarningsDisplay: String, Codable, CaseIterable, Sendable {
    /// Каждую секунду: к полным минутам добавляется доля идущей минуты.
    case perSecond
    /// Только полные минуты — как считает зарплата.
    case perMinute
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var currencyCode: String
    public var onboardingDone: Bool
    /// Напоминание «Ты ещё на смене?» через N часов; nil — выключено.
    public var longShiftReminderHours: Int?
    /// Счётчик «Заработано» на экране «Сегодня».
    public var earningsDisplay: EarningsDisplay

    public init(currencyCode: String = "ILS", onboardingDone: Bool = false, longShiftReminderHours: Int? = nil,
                earningsDisplay: EarningsDisplay = .perSecond) {
        self.currencyCode = currencyCode
        self.onboardingDone = onboardingDone
        self.longShiftReminderHours = longShiftReminderHours
        self.earningsDisplay = earningsDisplay
    }

    private enum CodingKeys: String, CodingKey {
        case currencyCode, onboardingDone, longShiftReminderHours, earningsDisplay
    }

    /// Файлы прошлых версий без новых полей читаются со значениями по умолчанию.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currencyCode = try container.decodeIfPresent(String.self, forKey: .currencyCode) ?? "ILS"
        onboardingDone = try container.decodeIfPresent(Bool.self, forKey: .onboardingDone) ?? false
        longShiftReminderHours = try container.decodeIfPresent(Int.self, forKey: .longShiftReminderHours)
        earningsDisplay = (try? container.decodeIfPresent(EarningsDisplay.self, forKey: .earningsDisplay)) ?? .perSecond
    }
}

/// Все данные приложения: один JSON-документ.
public struct AppData: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var job: JobRules
    public var tax: TaxProfile
    public var shifts: [Shift]
    public var extras: [MonthExtra]
    public var settings: AppSettings

    public init(schemaVersion: Int = 1, job: JobRules, tax: TaxProfile = TaxProfile(), shifts: [Shift] = [],
                extras: [MonthExtra] = [], settings: AppSettings = AppSettings()) {
        self.schemaVersion = schemaVersion
        self.job = job
        self.tax = tax
        self.shifts = shifts
        self.extras = extras
        self.settings = settings
    }
}
