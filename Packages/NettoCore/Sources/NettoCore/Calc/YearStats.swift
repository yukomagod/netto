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
    /// Отпускные, больничные, праздничные.
    public var leave: Decimal
    /// Минуты в дороге (поездки вне смен).
    public var tripMinutes: Int

    public var id: Int { month.month }

    public init(_ result: MonthResult) {
        month = result.month
        paidMinutes = result.paidMinutes
        tripMinutes = result.tripMinutes
        gross = result.gross
        net = result.net
        var regular = 0
        var overtime = 0
        var rest = 0
        var overtimeMoney: Decimal = 0
        var travelMoney: Decimal = 0
        var extraMoney: Decimal = 0
        var leaveMoney: Decimal = 0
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
            case .vacation, .sick, .holidayPay:
                leaveMoney += line.amount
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
        leave = leaveMoney
    }
}

/// Год по месяцам: для графиков и итогов.
public struct YearStats: Equatable, Sendable {
    public var year: Int
    /// Двенадцать месяцев по порядку.
    public var months: [MonthStat]
    /// Подоходный за год: удержано по месяцам и положено, если считать месяцы вместе. nil — не Израиль,
    /// налог выключен или дохода нет.
    public var taxCheck: TaxYearCheck?

    public init(year: Int, months: [MonthStat], taxCheck: TaxYearCheck? = nil) {
        self.year = year
        self.months = months
        self.taxCheck = taxCheck
    }

    public var tripMinutes: Int { months.reduce(0) { $0 + $1.tripMinutes } }

    /// В среднем на руки за час — работы и дороги на поездках, без доли отпускных, больничных и праздничных;
    /// nil — меньше часа (см. `MonthResult.perHourAfterMinutes`).
    public var netPerHour: Decimal? {
        let minutes = paidMinutes + tripMinutes
        guard minutes >= MonthResult.perHourAfterMinutes else { return nil }
        return Money.perHour(MonthResult.workNet(net: net, gross: gross, leave: leave), minutes: minutes)
    }

    public var paidMinutes: Int { months.reduce(0) { $0 + $1.paidMinutes } }
    public var overtimeMinutes: Int { months.reduce(0) { $0 + $1.overtimeMinutes } }
    public var gross: Decimal { months.reduce(Decimal(0)) { $0 + $1.gross } }
    public var net: Decimal { months.reduce(Decimal(0)) { $0 + $1.net } }
    public var overtimePay: Decimal { months.reduce(Decimal(0)) { $0 + $1.overtimePay } }
    public var travel: Decimal { months.reduce(Decimal(0)) { $0 + $1.travel } }
    public var extras: Decimal { months.reduce(Decimal(0)) { $0 + $1.extras } }
    public var leave: Decimal { months.reduce(Decimal(0)) { $0 + $1.leave } }

    /// В году нет ни часов, ни денег.
    public var isEmpty: Bool { paidMinutes == 0 && gross == 0 }
}

public enum YearCalculator {
    /// Каждый месяц года считается так же, как на экране «Зарплата»; из тех же месяцев — проверка подоходного.
    public static func calculate(year: Int, data: AppData, now: Date,
                                 calendar: IsraelCalendar = .shared) -> YearStats {
        let results = (1...12).map { number in
            MonthCalculator.calculate(month: YearMonth(year: year, month: number), data: data,
                                      now: now, calendar: calendar)
        }
        // Только закончившиеся месяцы: у идущего пункты ещё не «пропали» — переплата показалась бы зря.
        let current = calendar.yearMonth(now)
        let taxMonths = results.filter { $0.country == .israel && $0.month < current }.map {
            TaxYearCheck.Month(taxable: $0.taxable, incomeTax: $0.deductions.incomeTax,
                               pensionCredit: $0.deductions.pensionCredit)
        }
        let check = TaxYearCheck.check(year: year, months: taxMonths, profile: data.tax,
                                       params: LawParams.params(for: year).params)
        return YearStats(year: year, months: results.map(MonthStat.init), taxCheck: check)
    }
}

extension MonthResult {
    /// «За час» — не раньше первого часа работы: в первые минуты месяца поездка или проезд за день дали бы
    /// огромную сумму за час.
    public static let perHourAfterMinutes = 60

    /// В среднем на руки за час — работы и дороги на поездках (деньги за поездки уже в «на руки»); без доли
    /// отпускных, больничных и праздничных — за эти дни не работал. nil — меньше часа.
    public var netPerHour: Decimal? {
        let minutes = paidMinutes + tripMinutes
        guard minutes >= Self.perHourAfterMinutes else { return nil }
        let leave = lines.filter { [.vacation, .sick, .holidayPay].contains($0.category) }
            .reduce(Decimal(0)) { $0 + $1.amount }
        return Money.perHour(Self.workNet(net: net, gross: gross, leave: leave), minutes: minutes)
    }

    /// «На руки» без доли отпускных, больничных и праздничных: на руки × (брутто − они) ÷ брутто.
    static func workNet(net: Decimal, gross: Decimal, leave: Decimal) -> Decimal {
        guard leave > 0, gross > 0 else { return net }
        return net * (gross - leave) / gross
    }
}
