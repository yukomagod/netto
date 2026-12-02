import Foundation

/// Строка удержаний или отчислений работодателя — одинаково для любой страны.
public struct DeductionLine: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var amount: Decimal
    public var note: String?
    public var factID: String?

    public init(id: String, title: String, amount: Decimal, note: String? = nil, factID: String? = nil) {
        self.id = id
        self.title = title
        self.amount = amount
        self.note = note
        self.factID = factID
    }
}

/// Удержания за месяц: что снимают с работника и что работодатель платит сверху.
public struct TaxResult: Equatable, Sendable {
    public var lines: [DeductionLine]
    public var employer: [DeductionLine]

    public init(lines: [DeductionLine], employer: [DeductionLine]) {
        self.lines = lines
        self.employer = employer
    }

    public static let none = TaxResult(lines: [], employer: [])

    public var total: Decimal { lines.reduce(Decimal(0)) { $0 + $1.amount } }
}

extension TaxResult {
    /// Израиль: подоходный, Битуах Леуми, здоровье, пенсия, керен; у работодателя — пенсия и פיצויים.
    static func israel(_ deductions: Deductions, _ employer: EmployerContributions, profile: TaxProfile,
                       pensionActive: Bool, pensionBase: Decimal) -> TaxResult {
        var lines = [
            DeductionLine(id: "income_tax", title: "Подоходный налог", amount: deductions.incomeTax,
                          note: "шкала − \(Format.number(profile.creditPoints)) נקודות זיכוי − кредит за пенсию \(Format.number(deductions.pensionCredit)) ₪",
                          factID: "tax_brackets"),
            DeductionLine(id: "bl", title: "Битуах Леуми", amount: deductions.bituachLeumi,
                          note: "две ставки: до порога и выше", factID: "bl_health"),
            DeductionLine(id: "health", title: "Налог на здоровье", amount: deductions.health, factID: "bl_health")
        ]
        if pensionActive {
            lines.append(DeductionLine(id: "pension", title: "Пенсия", amount: deductions.pensionEmployee,
                                       note: "от базы \(Format.number(pensionBase)) ₪", factID: "pension"))
        }
        if deductions.keren > 0 {
            lines.append(DeductionLine(id: "keren", title: "Керен иштальмут", amount: deductions.keren))
        }
        let employerLines = [
            DeductionLine(id: "pension_employer", title: "Пенсия работодателя", amount: employer.pension, factID: "pension"),
            DeductionLine(id: "severance", title: "Выходное пособие (פיצויים)", amount: employer.severance, factID: "pension")
        ]
        return TaxResult(lines: lines, employer: employerLines)
    }
}
