import Foundation

/// Удержания для Украины, Великобритании и США. Ставки и пороги — из исследований в docs/research.
public enum ForeignTax {
    public static func compute(_ country: Country, taxable: Decimal, month: YearMonth, profile: TaxProfile,
                               state: USState?) -> TaxResult {
        switch country {
        case .israel:
            return .none
        case .ukraine:
            return Ukraine2026.taxes(gross: taxable, profile: profile)
        case .uk:
            return UK2026.taxes(gross: taxable, profile: profile)
        case .usa:
            return US2026.taxes(gross: taxable, profile: profile, state: state)
        }
    }
}
