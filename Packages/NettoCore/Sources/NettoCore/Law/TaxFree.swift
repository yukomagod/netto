import Foundation

extension TaxCalculator {
    /// Брутто в месяц (одна зарплата: и налоговая база, и база пенсии), до которого подоходный налог 0 —
    /// налог по шкале гасят налоговые пункты и кредит за пенсию. С точностью до шекеля.
    /// nil — израильский налог не считается.
    public static func taxFreeGross(pensionActive: Bool, profile: TaxProfile, params: YearParams) -> Decimal? {
        guard profile.applyIsraeliTax else { return nil }
        func taxed(_ gross: Decimal) -> Bool {
            compute(taxable: gross, pensionBase: gross, pensionActive: pensionActive,
                    profile: profile, params: params).0.incomeTax > 0
        }
        var low: Decimal = 0
        var high: Decimal = 200_000
        guard taxed(high) else { return nil }
        while high - low > 1 {
            var middle = (low + high) / 2
            var whole = Decimal()
            NSDecimalRound(&whole, &middle, 0, .down)
            if whole <= low { whole = low + 1 }
            if taxed(whole) { high = whole } else { low = whole }
        }
        return low
    }
}

/// Порог зарплаты без подоходного налога — по ставкам года и налоговым настройкам человека.
public enum TaxFree {
    public static func gross(year: Int, pensionActive: Bool, profile: TaxProfile) -> Decimal? {
        TaxCalculator.taxFreeGross(pensionActive: pensionActive, profile: profile, params: LawParams.params(for: year).params)
    }
}
