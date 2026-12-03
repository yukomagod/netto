import Foundation

/// Подоходный налог за год: сколько удержали по месяцам и сколько положено, если считать месяцы вместе.
/// Работодатель обычно считает каждый месяц отдельно: в месяцы с большими часами удерживает больше, а налоговые
/// пункты месяцев с маленькой зарплатой пропадают. Переплату по итогам года возвращают по заявлению (форма 135).
/// Считаются только месяцы с доходом в Netto (пустой месяц могли просто не записать) — это нижняя оценка.
public struct TaxYearCheck: Equatable, Sendable {
    /// Месяц для сверки — как Netto его посчитал: налоговая база, подоходный и кредит за пенсию.
    public struct Month: Equatable, Sendable {
        public var taxable: Decimal
        public var incomeTax: Decimal
        public var pensionCredit: Decimal

        public init(taxable: Decimal, incomeTax: Decimal, pensionCredit: Decimal) {
            self.taxable = taxable
            self.incomeTax = incomeTax
            self.pensionCredit = pensionCredit
        }
    }

    public var year: Int
    /// Сколько месяцев года с доходом сравнивается.
    public var months: Int
    /// Подоходный по месяцам — так удерживает работодатель.
    public var withheld: Decimal
    /// Подоходный за те же месяцы, посчитанный вместе: шкала и налоговые пункты на все месяцы сразу.
    public var due: Decimal
    /// По ставкам какого года посчитано: ставок прошлых лет в Netto нет — тогда это прикидка.
    public var paramsYear: Int
    /// Переплата: её возвращают после конца года по заявлению, если работодатель не пересчитал сам.
    /// Меньше шекеля — это округления по месяцам, а не переплата.
    public var overpaid: Decimal {
        let difference = withheld - due
        return difference >= 1 ? difference : 0
    }

    public init(year: Int, months: Int, withheld: Decimal, due: Decimal, paramsYear: Int? = nil) {
        self.year = year
        self.months = months
        self.withheld = withheld
        self.due = due
        self.paramsYear = paramsYear ?? year
    }

    /// nil — израильский налог не считается или в году нет месяцев с доходом.
    public static func check(year: Int, months: [Month], profile: TaxProfile, params: YearParams) -> TaxYearCheck? {
        guard profile.applyIsraeliTax else { return nil }
        let earning = months.filter { $0.taxable > 0 }
        guard !earning.isEmpty else { return nil }
        let count = earning.count
        let taxable = earning.reduce(Decimal(0)) { $0 + $1.taxable }
        let withheld = earning.reduce(Decimal(0)) { $0 + $1.incomeTax }
        let pensionCredit = earning.reduce(Decimal(0)) { $0 + $1.pensionCredit }
        let points = profile.creditPoints * params.creditPointValue * Decimal(count)
        let scaleTax = TaxCalculator.bracketTax(taxable, params: params, months: count)
        let due = max(0, Money.round2(scaleTax - points - pensionCredit))
        return TaxYearCheck(year: year, months: count, withheld: Money.round2(withheld), due: due, paramsYear: params.year)
    }
}
