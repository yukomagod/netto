import Foundation

private func dec(_ s: String) -> Decimal { Decimal(string: s)! }

/// Kol-Zchut: пересказ закона простым языком (неофициальный, но с ссылками на законы).
private func plain(_ title: String, _ url: String) -> SourceRef {
    SourceRef(title: "Простым языком: \(title)", url: url, official: false)
}

private func official(_ title: String, _ url: String) -> SourceRef {
    SourceRef(title: title, url: url, official: true)
}

extension YearParams {
    /// Израиль, 2026. Значения и источники — docs/research/israel-payroll-2026.md.
    public static let israel2026 = YearParams(
        year: 2026,
        incomeTaxBrackets: [
            TaxBracket(upTo: 7010, rate: dec("0.10")),
            TaxBracket(upTo: 10060, rate: dec("0.14")),
            TaxBracket(upTo: 19000, rate: dec("0.20")),
            TaxBracket(upTo: 25100, rate: dec("0.31")),
            TaxBracket(upTo: 46690, rate: dec("0.35")),
            TaxBracket(upTo: nil, rate: dec("0.47"))
        ],
        surtaxThreshold: 60130,
        surtaxRate: dec("0.03"),
        creditPointValue: 242,
        blReducedThreshold: 7703,
        blMaxIncome: 51910,
        blEmployee: RatePair(reduced: dec("0.0104"), full: dec("0.07")),
        health: RatePair(reduced: dec("0.0323"), full: dec("0.0517")),
        blEmployer: RatePair(reduced: dec("0.0451"), full: dec("0.076")),
        pensionEmployee: dec("0.06"),
        pensionEmployer: dec("0.065"),
        severance: dec("0.06"),
        pensionBaseCap: 13769,
        pensionCreditRate: dec("0.35"),
        pensionCreditMaxShare: dec("0.07"),
        pensionCreditSalaryCap: 9700,
        minimumWageSteps: [
            (from: YearMonth(year: 2025, month: 4), hourly: dec("34.32"), monthly: dec("6247.67")),
            (from: YearMonth(year: 2026, month: 4), hourly: dec("35.40"), monthly: dec("6443.85"))
        ],
        travelDailyMax: dec("22.60"),
        havraaDaily: dec("451.50"),
        facts: israel2026Facts
    )
}

let israel2026Facts: [LegalFact] = [
    LegalFact(id: "tax_brackets", topic: .incomeTax,
              title: "Шкала подоходного налога (в месяц)",
              value: "до 7 010 ₪ — 10%; до 10 060 — 14%; до 19 000 — 20%; до 25 100 — 31%; до 46 690 — 35%; выше — 47%. Сверх 60 130 ₪ — ещё 3%.",
              effective: "с 01.01.2026 (поправка 288, опубликована 31.03.2026)",
              sources: [plain("מדרגות מס הכנסה", "https://www.kolzchut.org.il/he/%D7%9E%D7%93%D7%A8%D7%92%D7%95%D7%AA_%D7%9E%D7%A1_%D7%94%D7%9B%D7%A0%D7%A1%D7%94")]),
    LegalFact(id: "credit_point", topic: .incomeTax,
              title: "Налоговая точка (נקודת זיכוי)",
              value: "242 ₪ в месяц. Житель — 2,25 точки, женщина — ещё 0,5.",
              effective: "2026 (сумма заморожена на 2025–2027)",
              sources: [plain("נקודות זיכוי לתושב ישראל", "https://www.kolzchut.org.il/he/%D7%A0%D7%A7%D7%95%D7%93%D7%95%D7%AA_%D7%96%D7%99%D7%9B%D7%95%D7%99_%D7%9E%D7%9E%D7%A1_%D7%94%D7%9B%D7%A0%D7%A1%D7%94_%D7%9C%D7%AA%D7%95%D7%A9%D7%91_%D7%99%D7%A9%D7%A8%D7%90%D7%9C")]),
    LegalFact(id: "bl_health", topic: .bituachLeumi,
              title: "Битуах Леуми и налог на здоровье",
              value: "Работник: до 7 703 ₪ — 1,04% + 3,23%; от 7 703 до 51 910 ₪ — 7% + 5,17%. Работодатель: 4,51% / 7,60%.",
              effective: "с 01.01.2026",
              sources: [official("Битуах Леуми: ставки для наёмных работников", "https://www.btl.gov.il/Insurance/Rates/Pages/%D7%9C%D7%A2%D7%95%D7%91%D7%93%D7%99%D7%9D%20%D7%A9%D7%9B%D7%99%D7%A8%D7%99%D7%9D.aspx")]),
    LegalFact(id: "pension", topic: .pension,
              title: "Обязательная пенсия",
              value: "Работник 6%, работодатель 6,5% + 6% на выходное пособие. База — зарплата без переработок, не больше 13 769 ₪. Без прежнего фонда — с 7-го месяца работы.",
              effective: "с 2017, база — 2026",
              sources: [plain("חובת ביטוח פנסיוני לעובדים", "https://www.kolzchut.org.il/he/%D7%97%D7%95%D7%91%D7%AA_%D7%91%D7%99%D7%98%D7%95%D7%97_%D7%A4%D7%A0%D7%A1%D7%99%D7%95%D7%A0%D7%99_%D7%9C%D7%A2%D7%95%D7%91%D7%93%D7%99%D7%9D")]),
    LegalFact(id: "pension_credit", topic: .pension,
              title: "Налоговый кредит за пенсию (ст. 45א)",
              value: "35% от взноса работника, но не больше 7% от зарплаты до 9 700 ₪ — до ~237,65 ₪ в месяц.",
              effective: "2026",
              sources: [plain("זיכוי בגין הפרשות לביטוח פנסיוני", "https://www.kolzchut.org.il/he/%D7%96%D7%99%D7%9B%D7%95%D7%99_%D7%9E%D7%9E%D7%A1_%D7%94%D7%9B%D7%A0%D7%A1%D7%94_%D7%91%D7%92%D7%99%D7%9F_%D7%94%D7%A4%D7%A8%D7%A9%D7%95%D7%AA_%D7%9C%D7%91%D7%99%D7%98%D7%95%D7%97_%D7%A4%D7%A0%D7%A1%D7%99%D7%95%D7%A0%D7%99")]),
    LegalFact(id: "minimum_wage", topic: .minimumWage,
              title: "Минимальная зарплата",
              value: "35,40 ₪ в час (из расчёта 182 ч), 6 443,85 ₪ в месяц. До апреля 2026 — 34,32 ₪.",
              effective: "с 01.04.2026",
              sources: [official("Битуах Леуми: минимальная зарплата", "https://www.btl.gov.il/Mediniyut/GeneralData/Pages/%D7%A9%D7%9B%D7%A8%20%D7%9E%D7%99%D7%A0%D7%99%D7%9E%D7%95%D7%9D.aspx")]),
    LegalFact(id: "travel", topic: .travel,
              title: "Проезд",
              value: "До 22,60 ₪ за день фактической работы. Облагается налогом и БЛ, в пенсию не входит.",
              effective: "с 01.02.2016, действует в 2026",
              sources: [plain("החזר הוצאות נסיעה", "https://www.kolzchut.org.il/he/%D7%94%D7%97%D7%96%D7%A8_%D7%94%D7%95%D7%A6%D7%90%D7%95%D7%AA_%D7%A0%D7%A1%D7%99%D7%A2%D7%94")]),
    LegalFact(id: "hours_overtime", topic: .hours,
              title: "Рабочая неделя и переработки",
              value: "42 ч в неделю; пятидневка — 8,6 ч в день (один день 7,6 ч). Сверх нормы: первые 2 ч — 125%, дальше 150%. Сверх 42 ч в неделю — тоже переработка.",
              effective: "с 01.04.2018",
              sources: [plain("גמול עבור שעות נוספות", "https://www.kolzchut.org.il/he/%D7%92%D7%9E%D7%95%D7%9C_%D7%A2%D7%91%D7%95%D7%A8_%D7%A9%D7%A2%D7%95%D7%AA_%D7%A0%D7%95%D7%A1%D7%A4%D7%95%D7%AA")]),
    LegalFact(id: "night", topic: .night,
              title: "Ночная смена",
              value: "Смена, где не меньше 2 ч приходятся на 22:00–06:00. Норма — 7 ч, с 8-го часа — переработка.",
              effective: "действует",
              sources: [plain("עבודה במשמרת לילה", "https://www.kolzchut.org.il/he/%D7%A2%D7%91%D7%95%D7%93%D7%94_%D7%91%D7%9E%D7%A9%D7%9E%D7%A8%D7%AA_%D7%9C%D7%99%D7%9C%D7%94")]),
    LegalFact(id: "rest_days", topic: .restDays,
              title: "Работа в шабат",
              value: "150%; переработка в шабат — 175% за первые 2 ч и 200% дальше. Шабат — от захода солнца в пятницу до выхода звёзд в субботу; в настройках задаётся время работодателя.",
              effective: "действует",
              sources: [plain("גמול עבור העסקה במנוחה השבועית", "https://www.kolzchut.org.il/he/%D7%92%D7%9E%D7%95%D7%9C_%D7%A2%D7%91%D7%95%D7%A8_%D7%94%D7%A2%D7%A1%D7%A7%D7%94_%D7%91%D7%9E%D7%A0%D7%95%D7%97%D7%94_%D7%94%D7%A9%D7%91%D7%95%D7%A2%D7%99%D7%AA")]),
    LegalFact(id: "holidays", topic: .holidays,
              title: "Праздники",
              value: "9 дней: Рош ха-Шана (2), Йом Кипур, Суккот I, Шмини Ацерет, Песах I и VII, Шавуот, Йом ха-Ацмаут. Работа в праздник — 150%. Оплата праздника почасовику — после 3 месяцев работы.",
              effective: "2026–2027",
              sources: [plain("דמי חגים", "https://www.kolzchut.org.il/he/%D7%93%D7%9E%D7%99_%D7%97%D7%92%D7%99%D7%9D")],
              verified: false),
    LegalFact(id: "havraa", topic: .havraa,
              title: "Дмей авраа (оздоровительные)",
              value: "451,50 ₪ за день; 5–10 дней в год по стажу; право — после 12 месяцев работы.",
              effective: "2026",
              sources: [plain("דמי הבראה", "https://www.kolzchut.org.il/he/%D7%93%D7%9E%D7%99_%D7%94%D7%91%D7%A8%D7%90%D7%94")]),
    LegalFact(id: "sick", topic: .sick,
              title: "Больничные",
              value: "День 1 — без оплаты, дни 2–3 — 50%, с 4-го — 100%. Накапливается 1,5 дня за месяц.",
              effective: "действует",
              sources: [plain("דמי מחלה", "https://www.kolzchut.org.il/he/%D7%93%D7%9E%D7%99_%D7%9E%D7%97%D7%9C%D7%94")]),
    LegalFact(id: "vacation", topic: .vacation,
              title: "Отпуск",
              value: "Пятидневка: 12 рабочих дней в год при стаже 1–5 лет, дальше больше. Таблица зависит от того, действует ли у работодателя приказ 1990 года.",
              effective: "действует",
              sources: [plain("ימי חופשה בשבוע עבודה בן 5 ימים", "https://www.kolzchut.org.il/he/%D7%97%D7%99%D7%A9%D7%95%D7%91_%D7%9E%D7%A1%D7%A4%D7%A8_%D7%99%D7%9E%D7%99_%D7%94%D7%97%D7%95%D7%A4%D7%A9%D7%94_%D7%94%D7%A9%D7%A0%D7%AA%D7%99%D7%AA_%D7%9C%D7%A2%D7%95%D7%91%D7%93%D7%99%D7%9D_%D7%91%D7%9E%D7%A7%D7%95%D7%9E%D7%95%D7%AA_%D7%A2%D7%91%D7%95%D7%93%D7%94_%D7%A9%D7%91%D7%94%D7%9D_%D7%9E%D7%95%D7%A0%D7%94%D7%92_%D7%A9%D7%91%D7%95%D7%A2_%D7%A2%D7%91%D7%95%D7%93%D7%94_%D7%91%D7%9F_5_%D7%99%D7%9E%D7%99%D7%9D")],
              verified: false)
]
