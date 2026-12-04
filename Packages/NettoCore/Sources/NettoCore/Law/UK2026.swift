import Foundation

/// Великобритания, налоговый год 2026/27 (6.04.2026–5.04.2027). Значения и алгоритмы — из
/// docs/research/uk-payroll-2026.md: HMRC «Specification for PAYE Tax Table Routines» v24.0 и
/// «National Insurance contributions guidance for software developers 2026 to 2027».
/// Месяц Netto считается как один месячный период по методу Month 1 (некумулятивно).
public enum UK2026 {
    public static let livingWage = Decimal(string: "12.71")!

    private static func d(_ s: String) -> Decimal { Decimal(string: s)! }

    // Подоходный налог: годовые верхние границы полос (после личной льготы), ставки и налог за полосы.
    static let rukTops: [Decimal] = [37_700, 125_140]
    static let rukRates = ["0.20", "0.40", "0.45"].map { Decimal(string: $0)! }
    static let rukBandTax: [Decimal] = [7_540, 42_516]
    static let scotTops: [Decimal] = [3_967, 16_956, 31_092, 62_430, 125_140]
    static let scotRates = ["0.19", "0.20", "0.21", "0.42", "0.45", "0.48"].map { Decimal(string: $0)! }
    static let scotBandTax = ["753.73", "3351.53", "6320.09", "19482.05", "47701.55"].map { Decimal(string: $0)! }

    // National Insurance, категория A, месяц.
    static let niPrimary: Decimal = 1_048
    static let niUpper: Decimal = 4_189
    static let niSecondary: Decimal = 417

    // Пенсия auto-enrolment, месяц: qualifying earnings £520–£4 189, автозачисление от £833.
    static let pensionLower: Decimal = 520
    static let pensionUpper: Decimal = 4_189
    static let pensionTrigger: Decimal = 833

    static func loan(_ plan: UKStudentLoan) -> (threshold: Decimal, rate: Decimal) {
        switch plan {
        case .plan1: return (d("2241.66"), d("0.09"))
        case .plan2: return (d("2448.75"), d("0.09"))
        case .plan4: return (d("2816.25"), d("0.09"))
        case .plan5: return (d("2083.33"), d("0.09"))
        case .postgraduate: return (d("1750.00"), d("0.06"))
        }
    }

    /// Код по умолчанию 2026/27 (личная льгота £12 570).
    public static let defaultCode = "1257L"

    /// Код, который Netto умеет посчитать: число с буквой (1257L, 1100M, 0T), K-код (K475), BR, D0–D1 (в Шотландии и D2–D3), NT;
    /// с префиксом S или C и пометкой W1, M1 или X. Пробелы и регистр не важны.
    public static func isValidCode(_ raw: String, livesInScotland: Bool = false) -> Bool {
        var body = raw.uppercased().filter { !$0.isWhitespace }
        let welsh = body.hasPrefix("C")
        let scottish = body.hasPrefix("S")
        if scottish || welsh { body.removeFirst() }
        for marker in ["W1", "M1", "X"] where body.hasSuffix(marker) {
            body.removeLast(marker.count)
            break
        }
        if ["NT", "BR", "D0", "D1"].contains(body) { return true }
        // D2 и D3 — ставки 45 % и 48 % только шотландской шкалы: с S или с «Живу в Шотландии».
        if ["D2", "D3"].contains(body) { return scottish || (livesInScotland && !welsh) }
        func isNumber(_ text: Substring) -> Bool {
            !text.isEmpty && text.count <= 6 && text.allSatisfy { $0.isASCII && $0.isNumber }
        }
        if body.hasPrefix("K") { return isNumber(body.dropFirst()) }
        if let last = body.last, "LMNT".contains(last) { body.removeLast() }
        return isNumber(Substring(body))
    }

    /// Код для расчёта: стёртый или непонятный — 1257L, чтобы не считать налог со всей суммы.
    public static func effectiveCode(_ raw: String?, livesInScotland: Bool = false) -> String {
        let code = (raw ?? "").uppercased().filter { !$0.isWhitespace }
        return isValidCode(code, livesInScotland: livesInScotland) ? code : defaultCode
    }

    public static func taxes(gross: Decimal, profile: TaxProfile) -> TaxResult {
        let pay = max(0, gross)
        let code = effectiveCode(profile.ukTaxCode, livesInScotland: profile.ukScotland ?? false)
        let scotland = (profile.ukScotland ?? false) || code.hasPrefix("S")
        let tax = incomeTax(pay: pay, code: code, scotland: scotland)

        let ni = niRound(max(0, min(pay, niUpper) - niPrimary) * d("0.08")) + niRound(max(0, pay - niUpper) * d("0.02"))
        let employerNI = niRound(max(0, pay - niSecondary) * d("0.15"))

        var lines = [
            DeductionLine(id: "income_tax", title: "Income Tax (PAYE)", amount: tax,
                          note: "код \(code)\(scotland ? ", Шотландия" : "")", factID: "uk_income_tax"),
            DeductionLine(id: "ni", title: "National Insurance", amount: ni, note: "8% от £1 048 до £4 189, 2% выше", factID: "uk_ni")
        ]
        var employer = [DeductionLine(id: "ni_employer", title: "National Insurance работодателя", amount: employerNI,
                                      note: "15% сверх £417", factID: "uk_ni")]

        let percent = profile.ukPensionPercent ?? 5
        if percent > 0 && pay >= pensionTrigger {
            let qualifying = max(0, min(pay, pensionUpper) - pensionLower)
            let contribution = Money.round2(qualifying * percent / 100)
            lines.append(DeductionLine(id: "pension", title: "Пенсия \(Format.number(percent))%",
                                       amount: Money.round2(contribution * d("0.8")),
                                       note: "из нетто, 20% добавляет HMRC (relief at source)", factID: "uk_pension"))
            employer.append(DeductionLine(id: "pension_employer", title: "Пенсия работодателя 3%",
                                          amount: Money.round2(qualifying * d("0.03")), factID: "uk_pension"))
        }
        if let plan = profile.ukStudentLoan {
            let rule = loan(plan)
            let repayment = floor(max(0, pay - rule.threshold) * rule.rate, scale: 0)
            if repayment > 0 {
                lines.append(DeductionLine(id: "student_loan", title: "Student Loan", amount: repayment, factID: "uk_student_loan"))
            }
        }
        return TaxResult(lines: lines, employer: employer)
    }

    /// PAYE за месяц по алгоритму HMRC для n = 1, N = 12.
    static func incomeTax(pay: Decimal, code: String, scotland: Bool) -> Decimal {
        var body = code
        if body.hasPrefix("S") || body.hasPrefix("C") { body.removeFirst() }
        for marker in [" W1", " M1", " X", "W1", "M1", "X"] where body.hasSuffix(marker) {
            body.removeLast(marker.count)
        }
        switch body {
        case "NT": return 0
        case "BR": return floor(floor(pay, scale: 0) * d("0.20"), scale: 2)
        case "D0": return floor(floor(pay, scale: 0) * (scotland ? d("0.21") : d("0.40")), scale: 2)
        case "D1": return floor(floor(pay, scale: 0) * (scotland ? d("0.42") : d("0.45")), scale: 2)
        case "D2" where scotland: return floor(floor(pay, scale: 0) * d("0.45"), scale: 2)
        case "D3" where scotland: return floor(floor(pay, scale: 0) * d("0.48"), scale: 2)
        default: break
        }
        var taxable = pay
        if body.hasPrefix("K"), let number = Int(body.dropFirst()) {
            taxable += freePay(number)
        } else if let number = Int(body.filter(\.isNumber)) {
            taxable -= freePay(number)
        }
        guard taxable > 0 else { return 0 }
        let whole = floor(taxable, scale: 0)
        let tops = scotland ? scotTops : rukTops
        let rates = scotland ? scotRates : rukRates
        let bandTax = scotland ? scotBandTax : rukBandTax
        var previousTop: Decimal = 0
        var previousTax: Decimal = 0
        for index in tops.indices {
            let top = truncate4(tops[index] / 12)
            if taxable <= ceil(top, scale: 0) {
                return floor(previousTax + (whole - previousTop) * rates[index], scale: 2)
            }
            previousTop = top
            previousTax = truncate4(bandTax[index] / 12)
        }
        return floor(previousTax + (whole - previousTop) * rates[rates.count - 1], scale: 2)
    }

    /// Free pay месяца для числа из кода (1257L → £1 048,26).
    static func freePay(_ number: Int) -> Decimal {
        guard number > 0 else { return 0 }
        let q = (number - 1) / 500
        let r = (number - 1) % 500 + 1
        let part = ceil(truncate4(Decimal(r * 10 + 9) / 12), scale: 2)
        return part + Decimal(q) * d("416.67")
    }

    // MARK: - Округления HMRC

    static func truncate4(_ value: Decimal) -> Decimal { floor(value, scale: 4) }

    static func floor(_ value: Decimal, scale: Int) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, scale, .down)
        return result
    }

    static func ceil(_ value: Decimal, scale: Int) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, scale, .up)
        return result
    }

    /// NI: до пенни по третьему знаку — 5 и меньше вниз, 6 и больше вверх.
    static func niRound(_ value: Decimal) -> Decimal {
        let thousandths = floor(value * 1000, scale: 0)
        let pennies = floor(thousandths / 10, scale: 0)
        let digit = thousandths - pennies * 10
        return (pennies + (digit >= 6 ? 1 : 0)) / 100
    }

    // MARK: - Законы для чтения

    private static let rates = SourceRef(title: "HMRC: Rates and thresholds for employers 2026 to 2027",
                                         url: "https://www.gov.uk/guidance/rates-and-thresholds-for-employers-2026-to-2027", official: true)
    private static let nmw = SourceRef(title: "GOV.UK: National Minimum Wage and National Living Wage rates",
                                       url: "https://www.gov.uk/national-minimum-wage-rates", official: true)
    private static let incomeTaxRates = SourceRef(title: "GOV.UK: Income Tax rates and Personal Allowances",
                                                  url: "https://www.gov.uk/income-tax-rates", official: true)
    private static let scottish = SourceRef(title: "GOV.UK: Scottish Income Tax",
                                            url: "https://www.gov.uk/scottish-income-tax", official: true)
    private static let pensions = SourceRef(title: "GOV.UK: Workplace pensions — what you, your employer and the government pay",
                                            url: "https://www.gov.uk/workplace-pensions/what-you-your-employer-and-the-government-pay", official: true)
    private static let overtime = SourceRef(title: "GOV.UK: Overtime — your rights", url: "https://www.gov.uk/overtime-your-rights", official: true)
    private static let night = SourceRef(title: "GOV.UK: Night working hours", url: "https://www.gov.uk/night-working-hours", official: true)
    private static let holidays = SourceRef(title: "GOV.UK: Holiday entitlement", url: "https://www.gov.uk/holiday-entitlement-rights", official: true)
    private static let sick = SourceRef(title: "GOV.UK: Statutory Sick Pay", url: "https://www.gov.uk/statutory-sick-pay/what-youll-get", official: true)
    private static let loans = SourceRef(title: "GOV.UK: Repaying your student loan",
                                         url: "https://www.gov.uk/repaying-your-student-loan/what-you-pay", official: true)

    public static let facts: [LegalFact] = [
        LegalFact(id: "uk_minimum_wage", topic: .minimumWage, title: "National Living Wage",
                  value: "£12,71 в час с 21 года; £10,85 — 18–20 лет; £8,00 — до 18 и ученики", effective: "с 1 апреля 2026",
                  sources: [nmw]),
        LegalFact(id: "uk_income_tax", topic: .incomeTax, title: "Income Tax (PAYE)",
                  value: "Личная льгота £12 570; 20% — следующие £37 700, 40% — до £125 140, 45% — выше. Netto считает каждый месяц по коду, как Month 1",
                  effective: "2026/27", sources: [incomeTaxRates, rates]),
        LegalFact(id: "uk_scotland", topic: .incomeTax, title: "Шотландия",
                  value: "19% / 20% / 21% / 42% / 45% / 48% по шотландским полосам", effective: "2026/27", sources: [scottish]),
        LegalFact(id: "uk_ni", topic: .bituachLeumi, title: "National Insurance",
                  value: "Работник: 8% от £1 048 до £4 189 в месяц, 2% выше. Работодатель: 15% сверх £417", effective: "2026/27",
                  sources: [rates]),
        LegalFact(id: "uk_pension", topic: .pension, title: "Пенсия (auto-enrolment)",
                  value: "Работник 5%, работодатель 3% от заработка £520–£4 189 в месяц; автоматически — с £833 в месяц",
                  effective: "2026/27", sources: [pensions]),
        LegalFact(id: "uk_student_loan", topic: .incomeTax, title: "Student Loan",
                  value: "9% сверх порога: Plan 1 £26 900, Plan 2 £29 385, Plan 4 £33 795, Plan 5 £25 000 в год; Postgraduate 6% сверх £21 000",
                  effective: "2026/27", sources: [loans]),
        LegalFact(id: "uk_overtime", topic: .hours, title: "Сверхурочные",
                  value: "Надбавки по закону нет — только по договору; в среднем не меньше минимальной ставки", effective: "2026",
                  sources: [overtime]),
        LegalFact(id: "uk_night", topic: .night, title: "Ночная работа", value: "Надбавки по закону нет", effective: "2026",
                  sources: [night]),
        LegalFact(id: "uk_bank_holidays", topic: .holidays, title: "Bank holidays",
                  value: "Надбавки за работу по закону нет; выходные могут входить в 5,6 недели отпуска", effective: "2026",
                  sources: [holidays]),
        LegalFact(id: "uk_holiday", topic: .vacation, title: "Отпуск", value: "5,6 недели в год (28 дней при пятидневке)",
                  effective: "2026", sources: [holidays]),
        LegalFact(id: "uk_sick", topic: .sick, title: "Statutory Sick Pay",
                  value: "£123,25 в неделю или 80% средней оплаты — что меньше; с первого дня болезни", effective: "с 6 апреля 2026",
                  sources: [sick])
    ]
}
