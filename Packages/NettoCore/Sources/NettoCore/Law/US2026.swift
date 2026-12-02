import Foundation

/// США, 2026: федеральное удержание (IRS Pub 15-T, Worksheet 1A, стандартные таблицы), FICA и штаты.
/// Значения — из docs/research/usa-payroll-2026.md. Месяц Netto — один период; штаты считаются через годовые
/// таблицы (годовая сумма ÷ число периодов), поэтому с периодными таблицами возможна разница в центы.
/// Допущения: W-4 без Step 2–4, по штатам одно личное освобождение (allowance / exemption).
public enum US2026 {
    typealias Row = (over: Decimal, plus: Decimal, rate: Decimal)

    private static func d(_ s: String) -> Decimal { Decimal(string: s)! }
    private static func rows(_ items: [(String, String, String)]) -> [Row] {
        items.map { (Decimal(string: $0.0)!, Decimal(string: $0.1)!, Decimal(string: $0.2)!) }
    }

    // Federal: строки «от A, плюс C, ставка D» — Pub 15-T 2026, Worksheet 1A, без отметки Step 2.
    static let federalSingle = rows([("0", "0", "0"), ("7500", "0", "0.10"), ("19900", "1240", "0.12"),
                                     ("57900", "5800", "0.22"), ("113200", "17966", "0.24"), ("209275", "41024", "0.32"),
                                     ("263725", "58448", "0.35"), ("648100", "192979.25", "0.37")])
    static let federalJoint = rows([("0", "0", "0"), ("19300", "0", "0.10"), ("44100", "2480", "0.12"),
                                    ("120100", "11600", "0.22"), ("230700", "35932", "0.24"), ("422850", "82048", "0.32"),
                                    ("531750", "116896", "0.35"), ("788000", "206583.50", "0.37")])
    static let federalHead = rows([("0", "0", "0"), ("15550", "0", "0.10"), ("33250", "1770", "0.12"),
                                   ("83000", "7740", "0.22"), ("121250", "16155", "0.24"), ("217300", "39207", "0.32"),
                                   ("271750", "56631", "0.35"), ("656150", "191171", "0.37")])

    // California, Method B, годовые таблицы 2026.
    static let caSingle = rows([("0", "0", "0.011"), ("11079", "121.87", "0.022"), ("26264", "455.94", "0.044"),
                                ("41452", "1124.21", "0.066"), ("57542", "2186.15", "0.088"), ("72724", "3522.17", "0.1023"),
                                ("371479", "34084.81", "0.1133"), ("445771", "42502.09", "0.1243"),
                                ("742953", "79441.81", "0.1353"), ("1000000", "114220.27", "0.1463")])
    static let caMarried = rows([("0", "0", "0.011"), ("22158", "243.74", "0.022"), ("52528", "911.88", "0.044"),
                                 ("82904", "2248.42", "0.066"), ("115084", "4372.30", "0.088"), ("145448", "7044.33", "0.1023"),
                                 ("742958", "68169.60", "0.1133"), ("891542", "85004.17", "0.1243"),
                                 ("1000000", "98485.50", "0.1353"), ("1485906", "164228.58", "0.1463")])
    static let caHead = rows([("0", "0", "0.011"), ("22173", "243.90", "0.022"), ("52530", "911.75", "0.044"),
                              ("67716", "1579.93", "0.066"), ("83805", "2641.80", "0.088"), ("98990", "3978.08", "0.1023"),
                              ("505208", "45534.18", "0.1133"), ("606251", "56982.35", "0.1243"),
                              ("1000000", "105925.35", "0.1353"), ("1010417", "107334.77", "0.1463")])

    // New York State (NYS-50-T-NYS 1/26) и New York City (NYS-50-T-NYC 1/26).
    static let nySingle = rows([("0", "0", "0.039"), ("8500", "332", "0.044"), ("11700", "472", "0.0515"),
                                ("13900", "586", "0.054"), ("80650", "4190", "0.059"), ("96800", "5143", "0.0703"),
                                ("107650", "5906", "0.0753"), ("157650", "9673", "0.064"), ("215400", "13369", "0.1144"),
                                ("265400", "19091", "0.0735")])
    static let nyMarried = rows([("0", "0", "0.039"), ("8500", "332", "0.044"), ("11700", "472", "0.0515"),
                                 ("13900", "586", "0.054"), ("80650", "4190", "0.059"), ("96800", "5143", "0.0657"),
                                 ("107650", "5855", "0.0707"), ("157650", "9388", "0.0801"), ("211550", "13708", "0.064"),
                                 ("323200", "20854", "0.1349"), ("373200", "27600", "0.0735")])
    static let nycTable = rows([("0", "0", "0.0205"), ("8000", "164", "0.028"), ("8700", "184", "0.0325"),
                           ("15000", "388", "0.0395"), ("25000", "783", "0.0415"), ("60000", "2236", "0.0425")])

    // New Jersey, Rate A (single) и Rate B (вместе, глава семьи).
    static let njRateA = rows([("0", "0", "0.015"), ("20000", "300", "0.02"), ("35000", "600", "0.039"),
                               ("40000", "795", "0.061"), ("75000", "2930", "0.07"), ("500000", "32680", "0.099"),
                               ("1000000", "82180", "0.118")])
    static let njRateB = rows([("0", "0", "0.015"), ("20000", "300", "0.02"), ("50000", "900", "0.027"),
                               ("70000", "1440", "0.039"), ("80000", "1830", "0.061"), ("150000", "6100", "0.07"),
                               ("500000", "30600", "0.099"), ("1000000", "80100", "0.118")])

    static func bracket(_ amount: Decimal, _ table: [Row]) -> Decimal {
        guard amount > 0, let row = table.last(where: { $0.over <= amount }) else { return 0 }
        return row.plus + (amount - row.over) * row.rate
    }

    public static func taxes(gross: Decimal, profile: TaxProfile, state: USState?, periodsPerYear: Int = 12) -> TaxResult {
        let pay = max(0, gross)
        let periods = Decimal(periodsPerYear)
        let status = profile.usFilingStatus ?? .single
        let retirement = Money.round2(pay * (profile.usRetirementPercent ?? 0) / 100)
        let taxablePay = max(0, pay - retirement)
        let annual = taxablePay * periods

        // Federal income tax: Worksheet 1A, строки 1g и 2.
        let standard: Decimal = status == .marriedJointly ? 12_900 : 8_600
        let federalTable = status == .marriedJointly ? federalJoint : (status == .headOfHousehold ? federalHead : federalSingle)
        let federal = Money.round2(bracket(max(0, annual - standard), federalTable) / periods)

        // FICA: Social Security до годовой базы, Medicare и Additional Medicare сверх $200 000 в год.
        let ssBase = min(pay, d("184500") / periods)
        let socialSecurity = Money.round2(ssBase * d("0.062"))
        let medicare = Money.round2(pay * d("0.0145") + max(0, pay - d("200000") / periods) * d("0.009"))

        var lines: [DeductionLine] = []
        if retirement > 0 {
            lines.append(DeductionLine(id: "retirement", title: "401(k)", amount: retirement, note: "до налогов", factID: "us_federal_tax"))
        }
        lines += [
            DeductionLine(id: "federal_tax", title: "Federal income tax", amount: federal,
                          note: "таблицы IRS 2026, W-4: \(statusNote(status))", factID: "us_federal_tax"),
            DeductionLine(id: "social_security", title: "Social Security 6,2%", amount: socialSecurity, factID: "us_fica"),
            DeductionLine(id: "medicare", title: "Medicare 1,45%", amount: medicare, factID: "us_fica")
        ]
        lines += stateLines(state, pay: pay, taxablePay: taxablePay, periods: periods, status: status,
                            nyc: profile.usNewYorkCity ?? false, fica: socialSecurity + medicare)
        let employer = [
            DeductionLine(id: "social_security_employer", title: "Social Security работодателя", amount: socialSecurity, factID: "us_fica"),
            DeductionLine(id: "medicare_employer", title: "Medicare работодателя", amount: Money.round2(pay * d("0.0145")), factID: "us_fica")
        ]
        return TaxResult(lines: lines.filter { $0.amount > 0 || $0.id == "federal_tax" }, employer: employer)
    }

    private static func statusNote(_ status: USFilingStatus) -> String {
        switch status {
        case .single: return "single"
        case .marriedJointly: return "married filing jointly"
        case .headOfHousehold: return "head of household"
        }
    }

    static func stateLines(_ state: USState?, pay: Decimal, taxablePay: Decimal, periods: Decimal, status: USFilingStatus,
                           nyc: Bool, fica: Decimal) -> [DeductionLine] {
        let annual = taxablePay * periods
        func line(_ id: String, _ title: String, _ amount: Decimal, _ fact: String) -> DeductionLine {
            DeductionLine(id: id, title: title, amount: Money.round2(amount), factID: fact)
        }
        switch state {
        case .california:
            let joint = status != .single
            let lowIncome: Decimal = joint ? 37_791 : 18_896
            let deduction: Decimal = joint ? 11_412 : 5_706
            let table = status == .marriedJointly ? caMarried : (status == .headOfHousehold ? caHead : caSingle)
            let allowances: Decimal = status == .marriedJointly ? 2 : 1
            let tax = annual <= lowIncome ? 0 : max(0, bracket(annual - deduction, table) - d("168.30") * allowances)
            return [line("state_tax", "California income tax", tax / periods, "us_california"),
                    line("sdi", "CA SDI 1,3%", pay * d("0.013"), "us_california")]
        case .newYork:
            let married = status == .marriedJointly
            let stateTax = bracket(max(0, annual - (married ? 8_950 : 8_400)), married ? nyMarried : nySingle) / periods
            var result = [line("state_tax", "New York State tax", stateTax, "us_new_york")]
            if nyc {
                let cityTax = bracket(max(0, annual - (married ? 6_500 : 6_000)), nycTable) / periods
                result.append(line("local_tax", "New York City tax", cityTax, "us_new_york"))
            }
            result.append(line("pfl", "NY Paid Family Leave 0,432%", min(pay * d("0.00432"), d("411.91") / periods), "us_new_york"))
            result.append(line("sdi", "NY Disability (DBL)", min(pay * d("0.005"), d("31.20") / periods), "us_new_york"))
            return result
        case .illinois:
            return [line("state_tax", "Illinois income tax 4,95%", max(0, taxablePay - d("2925") / periods) * d("0.0495"), "us_illinois")]
        case .massachusetts:
            let ficaAllowance = min(fica, d("2000") / periods)
            let base = max(0, taxablePay - ficaAllowance - d("4400") / periods)
            return [line("state_tax", "Massachusetts income tax 5%", base * d("0.05"), "us_massachusetts"),
                    line("pfml", "MA PFML 0,46%", pay * d("0.0046"), "us_massachusetts")]
        case .newJersey:
            let table = status == .single ? njRateA : njRateB
            let tax = bracket(max(0, annual - 1_000), table) / periods
            return [line("state_tax", "New Jersey income tax", tax, "us_new_jersey"),
                    line("ui", "NJ UI + WF 0,425%", min(pay, d("44800") / periods) * d("0.00425"), "us_new_jersey"),
                    line("sdi", "NJ TDI 0,19%", min(pay, d("171100") / periods) * d("0.0019"), "us_new_jersey"),
                    line("fli", "NJ FLI 0,23%", min(pay, d("171100") / periods) * d("0.0023"), "us_new_jersey")]
        case .washington:
            return [line("pfml", "WA PFML", pay * d("0.0113") * d("0.7143"), "us_washington"),
                    line("wa_cares", "WA Cares 0,58%", pay * d("0.0058"), "us_washington")]
        case .texas, .florida, nil:
            return []
        }
    }

    // MARK: - Законы для чтения

    private static let p15t = SourceRef(title: "IRS Publication 15-T (2026)", url: "https://www.irs.gov/pub/irs-pdf/p15t.pdf", official: true)
    private static let p15 = SourceRef(title: "IRS Publication 15 (Circular E), 2026", url: "https://www.irs.gov/pub/irs-pdf/p15.pdf", official: true)
    private static let overtime = SourceRef(title: "DOL Fact Sheet #23: Overtime Pay",
                                            url: "https://www.dol.gov/agencies/whd/fact-sheets/23-flsa-overtime-pay", official: true)
    private static let stateMinimum = SourceRef(title: "DOL: State Minimum Wage Laws",
                                                url: "https://www.dol.gov/agencies/whd/minimum-wage/state", official: true)
    private static let ssa = SourceRef(title: "SSA: Contribution and Benefit Base", url: "https://www.ssa.gov/oact/cola/cbb.html", official: true)
    private static let edd = SourceRef(title: "EDD: 2026 Withholding Schedules — Method B",
                                       url: "https://edd.ca.gov/siteassets/files/pdf_pub_ctr/26methb.pdf", official: true)
    private static let eddRates = SourceRef(title: "EDD: Rates and Withholding",
                                            url: "https://edd.ca.gov/en/payroll_taxes/rates_and_withholding/", official: true)
    private static let nys = SourceRef(title: "NYS-50-T-NYS (1/26)",
                                       url: "https://www.tax.ny.gov/pdf/publications/withholding/nys50_t_nys.pdf", official: true)
    private static let nycTables = SourceRef(title: "NYS-50-T-NYC (1/26)",
                                             url: "https://www.tax.ny.gov/pdf/publications/withholding/nys50_t_nyc.pdf", official: true)
    private static let illinois = SourceRef(title: "Illinois Booklet IL-700-T (2026)",
                                            url: "https://tax.illinois.gov/content/dam/soi/en/web/tax/forms/withholding/documents/currentyear/il-700-t.pdf", official: true)
    private static let massachusetts = SourceRef(title: "Massachusetts DOR: Withholding Tax Guide",
                                                 url: "https://www.mass.gov/info-details/withholding-tax-guide", official: true)
    private static let newJersey = SourceRef(title: "NJ-WT (September 2025)",
                                             url: "https://www.nj.gov/treasury/taxation/pdf/current/njwt.pdf", official: true)
    private static let washington = SourceRef(title: "WA ESD: PFML premium 2026",
                                              url: "https://esd.wa.gov/about-us/news-release/2025/paid-family-medical-leave-premium-rate-increases-113-2026", official: true)

    public static let facts: [LegalFact] = [
        LegalFact(id: "us_minimum_wage", topic: .minimumWage, title: "Минимальная ставка",
                  value: "Федеральная $7,25. Штаты: CA $16,90, NY $17 (NYC и пригороды) / $16, WA $17,13, NJ $15,92, IL и MA $15, FL $14 → $15 с 30.09.2026, TX $7,25",
                  effective: "2026", sources: [stateMinimum]),
        LegalFact(id: "us_overtime", topic: .hours, title: "Сверхурочные (FLSA)",
                  value: "×1,5 сверх 40 ч в рабочую неделю. Калифорния: ещё ×1,5 сверх 8 ч и ×2 сверх 12 ч в день. За ночь, выходные и праздники федеральной надбавки нет",
                  effective: "2026", sources: [overtime]),
        LegalFact(id: "us_federal_tax", topic: .incomeTax, title: "Federal income tax",
                  value: "Удержание по таблицам IRS 2026 (Worksheet 1A): из годовой суммы вычитается $8 600 ($12 900 — в браке совместно), дальше 10–37%. 401(k) уменьшает налог, но не FICA",
                  effective: "2026", sources: [p15t]),
        LegalFact(id: "us_fica", topic: .bituachLeumi, title: "FICA",
                  value: "Social Security 6,2% до $184 500 в год, Medicare 1,45% (+0,9% сверх $200 000). Работодатель платит столько же",
                  effective: "2026", sources: [p15, ssa]),
        LegalFact(id: "us_california", topic: .incomeTax, title: "California",
                  value: "Налог штата по Method B (1,1–14,63%), SDI 1,3% без потолка", effective: "2026", sources: [edd, eddRates]),
        LegalFact(id: "us_new_york", topic: .incomeTax, title: "New York",
                  value: "Налог штата 3,9–10,9%, жителям NYC — ещё городской 2,05–4,25%; Paid Family Leave 0,432%, Disability до $0,60 в неделю",
                  effective: "2026", sources: [nys, nycTables]),
        LegalFact(id: "us_illinois", topic: .incomeTax, title: "Illinois", value: "4,95% после вычета $2 925 в год на человека",
                  effective: "2026", sources: [illinois]),
        LegalFact(id: "us_massachusetts", topic: .incomeTax, title: "Massachusetts", value: "5% (+4% сверх $1 107 750), PFML до 0,46%",
                  effective: "2026", sources: [massachusetts]),
        LegalFact(id: "us_new_jersey", topic: .incomeTax, title: "New Jersey",
                  value: "Налог штата 1,5–11,8%; UI 0,3825% + 0,0425%, TDI 0,19%, FLI 0,23%", effective: "2026", sources: [newJersey]),
        LegalFact(id: "us_washington", topic: .bituachLeumi, title: "Washington",
                  value: "Налога штата нет; PFML ≈0,81% (71,43% от 1,13%), WA Cares 0,58%", effective: "2026", sources: [washington]),
        LegalFact(id: "us_no_state_tax", topic: .incomeTax, title: "Texas и Florida", value: "Подоходного налога штата нет",
                  effective: "2026", sources: [stateMinimum])
    ]
}
