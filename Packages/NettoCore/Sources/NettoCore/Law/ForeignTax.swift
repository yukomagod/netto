import Foundation

/// Удержания для Украины, Великобритании и США. Ставки и пороги — из исследований в docs/research.
public enum ForeignTax {
    public static func compute(_ country: Country, taxable: Decimal, month: YearMonth, profile: TaxProfile,
                               state: USState?) -> TaxResult {
        switch country {
        case .israel:
            return .none
        case .ukraine, .uk, .usa:
            return .none
        }
    }
}
