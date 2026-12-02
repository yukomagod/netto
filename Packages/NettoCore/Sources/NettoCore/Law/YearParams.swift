import Foundation

public struct TaxBracket: Sendable {
    /// Верхняя граница месячного дохода; nil — без границы.
    public let upTo: Decimal?
    public let rate: Decimal

    public init(upTo: Decimal?, rate: Decimal) {
        self.upTo = upTo
        self.rate = rate
    }
}

/// Ставка до порога и выше порога.
public struct RatePair: Sendable {
    public let reduced: Decimal
    public let full: Decimal

    public init(reduced: Decimal, full: Decimal) {
        self.reduced = reduced
        self.full = full
    }
}

/// Законы и ставки одного года.
public struct YearParams: Sendable {
    public let year: Int
    public let incomeTaxBrackets: [TaxBracket]
    public let surtaxThreshold: Decimal
    public let surtaxRate: Decimal
    public let creditPointValue: Decimal
    public let blReducedThreshold: Decimal
    public let blMaxIncome: Decimal
    public let blEmployee: RatePair
    public let health: RatePair
    public let blEmployer: RatePair
    public let pensionEmployee: Decimal
    public let pensionEmployer: Decimal
    public let severance: Decimal
    public let pensionBaseCap: Decimal
    public let pensionCreditRate: Decimal
    public let pensionCreditMaxShare: Decimal
    public let pensionCreditSalaryCap: Decimal
    public let minimumWageSteps: [(from: YearMonth, hourly: Decimal, monthly: Decimal)]
    public let travelDailyMax: Decimal
    public let havraaDaily: Decimal
    public let facts: [LegalFact]

    /// Минимальная ставка в час для месяца.
    public func minimumHourly(for month: YearMonth) -> Decimal {
        minimumWageSteps.last { $0.from <= month }?.hourly ?? minimumWageSteps[0].hourly
    }

    public func minimumMonthly(for month: YearMonth) -> Decimal {
        minimumWageSteps.last { $0.from <= month }?.monthly ?? minimumWageSteps[0].monthly
    }

    public func fact(_ id: String) -> LegalFact? {
        facts.first { $0.id == id }
    }
}

public enum LawParams {
    /// Параметры года. Для лет без опубликованных значений — 2026 с пометкой `isFallback`.
    public static func params(for year: Int) -> (params: YearParams, isFallback: Bool) {
        (YearParams.israel2026, year != 2026)
    }
}
