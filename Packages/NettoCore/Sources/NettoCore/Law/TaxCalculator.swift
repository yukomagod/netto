import Foundation

public struct Deductions: Equatable, Sendable {
    public var incomeTax: Decimal
    public var bituachLeumi: Decimal
    public var health: Decimal
    public var pensionEmployee: Decimal
    public var keren: Decimal
    public var pensionCredit: Decimal
    public var creditPointsValue: Decimal

    public static let zero = Deductions(incomeTax: 0, bituachLeumi: 0, health: 0, pensionEmployee: 0,
                                        keren: 0, pensionCredit: 0, creditPointsValue: 0)

    public var total: Decimal { incomeTax + bituachLeumi + health + pensionEmployee + keren }
}

public struct EmployerContributions: Equatable, Sendable {
    public var pension: Decimal
    public var severance: Decimal
    public var bituachLeumi: Decimal

    public static let zero = EmployerContributions(pension: 0, severance: 0, bituachLeumi: 0)
}

public enum TaxCalculator {
    /// Удержания и отчисления работодателя за месяц.
    public static func compute(taxable: Decimal, pensionBase: Decimal, pensionActive: Bool,
                               profile: TaxProfile, params: YearParams) -> (Deductions, EmployerContributions) {
        guard profile.applyIsraeliTax else { return (.zero, .zero) }

        let base = min(pensionBase, params.pensionBaseCap)
        let pensionEmployee = pensionActive ? Money.round2(base * profile.pensionEmployeePercent / 100) : 0
        let keren = Money.round2(base * profile.kerenEmployeePercent / 100)

        var bracketTax: Decimal = 0
        var lower: Decimal = 0
        for bracket in params.incomeTaxBrackets {
            let upper = bracket.upTo ?? max(taxable, lower)
            if taxable > lower {
                bracketTax += (min(taxable, upper) - lower) * bracket.rate
            }
            guard let next = bracket.upTo else { break }
            lower = next
        }
        if taxable > params.surtaxThreshold {
            bracketTax += (taxable - params.surtaxThreshold) * params.surtaxRate
        }

        let creditPointsValue = profile.creditPoints * params.creditPointValue
        let creditCeiling = min(base, params.pensionCreditSalaryCap) * params.pensionCreditMaxShare
        let pensionCredit = Money.round2(min(pensionEmployee, creditCeiling) * params.pensionCreditRate)
        let incomeTax = max(0, Money.round2(bracketTax - creditPointsValue - pensionCredit))

        let blBase = min(taxable, params.blMaxIncome)
        let reduced = min(blBase, params.blReducedThreshold)
        let full = max(0, blBase - params.blReducedThreshold)
        let bituachLeumi = Money.round2(reduced * params.blEmployee.reduced + full * params.blEmployee.full)
        let health = Money.round2(reduced * params.health.reduced + full * params.health.full)
        let employerBL = Money.round2(reduced * params.blEmployer.reduced + full * params.blEmployer.full)

        let deductions = Deductions(incomeTax: incomeTax, bituachLeumi: bituachLeumi, health: health,
                                    pensionEmployee: pensionEmployee, keren: keren,
                                    pensionCredit: pensionCredit, creditPointsValue: creditPointsValue)
        let employer = EmployerContributions(
            pension: pensionActive ? Money.round2(base * params.pensionEmployer) : 0,
            severance: pensionActive ? Money.round2(base * params.severance) : 0,
            bituachLeumi: employerBL)
        return (deductions, employer)
    }
}
