import Foundation

/// Итоги одного месяца для статистики года.
public struct MonthStat: Equatable, Identifiable, Sendable {
    public var month: YearMonth
    /// Оплачиваемые минуты месяца.
    public var paidMinutes: Int
    /// Минуты по обычной ставке.
    public var regularMinutes: Int
    /// Минуты переработки (в будни и в выходные).
    public var overtimeMinutes: Int
    /// Минуты в шабат, праздник или выходной без переработки.
    public var restMinutes: Int
    public var gross: Decimal
    public var net: Decimal
    /// Начислено за часы переработки.
    public var overtimePay: Decimal
    /// Проезд или поездки.
    public var travel: Decimal
    /// Бонусы, чаевые, разовые доплаты.
    public var extras: Decimal

    public var id: Int { month.month }

    public init(_ result: MonthResult) {
        month = result.month
        paidMinutes = result.paidMinutes
        gross = result.gross
        net = result.net
        var regular = 0
        var overtime = 0
        var rest = 0
        var overtimeMoney: Decimal = 0
        var travelMoney: Decimal = 0
        var extraMoney: Decimal = 0
        for line in result.lines {
            switch line.category {
            case .base:
                regular += line.minutes ?? 0
            case .ot125, .ot150, .rest175, .rest200:
                overtime += line.minutes ?? 0
                overtimeMoney += line.amount
            case .rest150:
                rest += line.minutes ?? 0
            case .travel:
                travelMoney += line.amount
            case .extra:
                extraMoney += line.amount
            case .nightBonus, .hashlama:
                break
            }
        }
        regularMinutes = regular
        overtimeMinutes = overtime
        restMinutes = rest
        overtimePay = overtimeMoney
        travel = travelMoney
        extras = extraMoney
    }
}

/// Год по месяцам: для графиков и итогов.
public struct YearStats: Equatable, Sendable {
    public var year: Int
    /// Двенадцать месяцев по порядку.
    public var months: [MonthStat]

    public init(year: Int, months: [MonthStat]) {
        self.year = year
        self.months = months
    }

    public var paidMinutes: Int { months.reduce(0) { $0 + $1.paidMinutes } }
    public var overtimeMinutes: Int { months.reduce(0) { $0 + $1.overtimeMinutes } }
    public var gross: Decimal { months.reduce(Decimal(0)) { $0 + $1.gross } }
    public var net: Decimal { months.reduce(Decimal(0)) { $0 + $1.net } }
    public var overtimePay: Decimal { months.reduce(Decimal(0)) { $0 + $1.overtimePay } }
    public var travel: Decimal { months.reduce(Decimal(0)) { $0 + $1.travel } }
    public var extras: Decimal { months.reduce(Decimal(0)) { $0 + $1.extras } }

    /// В году нет ни часов, ни денег.
    public var isEmpty: Bool { paidMinutes == 0 && gross == 0 }
}

public enum YearCalculator {
    /// Каждый месяц года считается так же, как на экране «Зарплата».
    public static func calculate(year: Int, data: AppData, now: Date,
                                 calendar: IsraelCalendar = .shared) -> YearStats {
        let months = (1...12).map { number in
            MonthStat(MonthCalculator.calculate(month: YearMonth(year: year, month: number), data: data,
                                                now: now, calendar: calendar))
        }
        return YearStats(year: year, months: months)
    }
}
