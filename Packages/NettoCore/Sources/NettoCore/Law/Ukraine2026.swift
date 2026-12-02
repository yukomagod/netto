import Foundation

/// Украина, 2026: ставки и пороги из docs/research/ukraine-payroll-2026.md (официальные тексты zakon.rada.gov.ua).
public enum Ukraine2026 {
    public static let minimumMonthly: Decimal = 8647
    public static let minimumHourly: Decimal = 52
    public static let subsistenceMinimum: Decimal = 3328
    public static let pdfoRate = Decimal(string: "0.18")!
    public static let militaryLevyRate = Decimal(string: "0.05")!
    /// Податкова соціальна пільга: 50% ПМ, если доход за месяц не больше лимита (только по заявлению).
    public static let socialBenefit: Decimal = 1664
    public static let socialBenefitIncomeLimit: Decimal = 4660
    public static let esvRate = Decimal(string: "0.22")!
    public static let esvMaxBase: Decimal = 172_940

    /// ПДФО — с брутто минус льгота, военный сбор — с полного брутто, ЄСВ платит работодатель сверху.
    public static func taxes(gross: Decimal, profile: TaxProfile) -> TaxResult {
        let benefitApplies = (profile.uaTaxBenefit ?? false) && gross > 0 && gross <= socialBenefitIncomeLimit
        let benefit = benefitApplies ? min(socialBenefit, gross) : 0
        let pdfo = Money.round2(max(0, gross - benefit) * pdfoRate)
        let levy = Money.round2(max(0, gross) * militaryLevyRate)
        let esv = Money.round2(min(max(0, gross), esvMaxBase) * esvRate)
        return TaxResult(
            lines: [
                DeductionLine(id: "pdfo", title: "ПДФО 18%", amount: pdfo,
                              note: benefitApplies ? "с учётом льготы \(Format.number(benefit)) ₴" : nil, factID: "ua_pdfo"),
                DeductionLine(id: "military_levy", title: "Военный сбор 5%", amount: levy, factID: "ua_military_levy")
            ],
            employer: [
                DeductionLine(id: "esv", title: "ЄСВ 22%", amount: esv, note: "платит работодатель сверху", factID: "ua_esv")
            ])
    }

    private static let budget = SourceRef(title: "Закон «Про Державний бюджет України на 2026 рік» № 4695-IX",
                                          url: "https://zakon.rada.gov.ua/laws/show/4695-20", official: true)
    private static let taxCode = SourceRef(title: "Податковий кодекс України (ст. 164, 167, 169; п. 16-1 підрозд. 10 розд. XX)",
                                           url: "https://zakon.rada.gov.ua/laws/show/2755-17", official: true)
    private static let laborCode = SourceRef(title: "Кодекс законів про працю України",
                                             url: "https://zakon.rada.gov.ua/laws/show/322-08", official: true)
    private static let martialLaw = SourceRef(title: "Закон «Про організацію трудових відносин в умовах воєнного стану» № 2136-IX",
                                              url: "https://zakon.rada.gov.ua/laws/show/2136-20", official: true)
    private static let esvLaw = SourceRef(title: "Закон про ЄСВ № 2464-VI (ст. 8)",
                                          url: "https://zakon.rada.gov.ua/laws/show/2464-17", official: true)
    private static let benefitNews = SourceRef(title: "ДПС: податкова соціальна пільга (06.07.2026)",
                                               url: "https://tax.gov.ua/en/mass-media/news/1027710.html", official: true)

    public static let facts: [LegalFact] = [
        LegalFact(id: "ua_minimum_wage", topic: .minimumWage, title: "Минимальная зарплата",
                  value: "8 647 ₴ в месяц, 52 ₴ в час", effective: "с 1 января 2026", sources: [budget]),
        LegalFact(id: "ua_pdfo", topic: .incomeTax, title: "ПДФО",
                  value: "18% от брутто (минус льгота, если она есть)", effective: "2026", sources: [taxCode]),
        LegalFact(id: "ua_military_levy", topic: .incomeTax, title: "Военный сбор",
                  value: "5% от полного брутто, льгота его не уменьшает", effective: "с 1 декабря 2024", sources: [taxCode]),
        LegalFact(id: "ua_benefit", topic: .incomeTax, title: "Податкова соціальна пільга",
                  value: "1 664 ₴, если зарплата за месяц не больше 4 660 ₴; только по заявлению работника",
                  effective: "2026", sources: [taxCode, benefitNews]),
        LegalFact(id: "ua_esv", topic: .bituachLeumi, title: "ЄСВ",
                  value: "22% платит работодатель сверху; с работника не удерживается. Максимальная база 172 940 ₴",
                  effective: "2026", sources: [esvLaw, budget]),
        LegalFact(id: "ua_hours", topic: .hours, title: "Рабочее время и сверхурочные",
                  value: "40 ч в неделю. Сверхурочные — двойная оплата (ст. 106); лимит сверхурочных в военное положение не действует",
                  effective: "2026", sources: [laborCode, martialLaw]),
        LegalFact(id: "ua_night", topic: .night, title: "Ночные часы",
                  value: "22:00–06:00 — доплата не меньше 20% часовой ставки (ст. 108)", effective: "2026", sources: [laborCode]),
        LegalFact(id: "ua_weekend", topic: .restDays, title: "Работа в выходной",
                  value: "Двойная оплата или другой день отдыха (ст. 72)", effective: "2026", sources: [laborCode]),
        LegalFact(id: "ua_holidays", topic: .holidays, title: "Праздники",
                  value: "В военное положение праздники — обычные рабочие дни (ст. 6 Закона 2136-IX)",
                  effective: "весь 2026, продлено до 29.01.2027", sources: [martialLaw]),
        LegalFact(id: "ua_vacation", topic: .vacation, title: "Отпуск",
                  value: "24 календарных дня в год (ст. 75)", effective: "2026", sources: [laborCode])
    ]
}
