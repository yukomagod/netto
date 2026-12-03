import Foundation

// Сгенерировано из docs/research/legal-sources-2026.json (ссылки проверены 02.12.2026).
// Первый источник — официальный (gov.il, Битуах Леуми, Налоговое управление), второй — Kol-Zchut на русском.
let legalSources2026: [String: [SourceRef]] = [
    "tax_brackets": [
        SourceRef(title: "Налоговое управление: таблица удержаний с зарплаты 2026 (ред. 04.2026)", url: "https://www.gov.il/BlobFolder/generalpage/income-tax-monthly-deductions-booklet/he/generalInformation_income-tax-monthly-deductions-booklet_monthly-deductions-booklet-2026.pdf", official: true),
        SourceRef(title: "Коль-Зхут: ступени подоходного налога", url: "https://www.kolzchut.org.il/ru/%D0%A1%D1%82%D1%83%D0%BF%D0%B5%D0%BD%D0%B8_%D0%BF%D0%BE%D0%B4%D0%BE%D1%85%D0%BE%D0%B4%D0%BD%D0%BE%D0%B3%D0%BE_%D0%BD%D0%B0%D0%BB%D0%BE%D0%B3%D0%B0", official: false)
    ],
    "credit_point": [
        SourceRef(title: "Налоговое управление: таблица удержаний 2026 (стоимость נקודת זיכוי)", url: "https://www.gov.il/BlobFolder/generalpage/income-tax-monthly-deductions-booklet/he/generalInformation_income-tax-monthly-deductions-booklet_monthly-deductions-booklet-2026.pdf", official: true),
        SourceRef(title: "Коль-Зхут: льготные единицы (נקודות זיכוי)", url: "https://www.kolzchut.org.il/ru/%D0%9B%D1%8C%D0%B3%D0%BE%D1%82%D0%BD%D1%8B%D0%B5_%D0%B5%D0%B4%D0%B8%D0%BD%D0%B8%D1%86%D1%8B", official: false)
    ],
    "bl_health": [
        SourceRef(title: "Битуах леуми: циркуляр 1522 — взносы БЛ и здравоохранения 2026", url: "https://www.btl.gov.il/Insurance/HozrimBituah/Hozrim/%D7%A9%D7%99%D7%A0%D7%95%D7%99%20%D7%91%D7%AA%D7%A9%D7%9C%D7%95%D7%9D%20%D7%93%D7%9E%D7%99%20%D7%91%D7%99%D7%98%D7%95%D7%97%20%D7%9C%D7%90%D7%95%D7%9E%D7%99%20%D7%95%D7%93%D7%9E%D7%99%20%D7%91%D7%99%D7%98%D7%95%D7%97%20%D7%91%D7%A8%D7%99%D7%90%D7%95%D7%AA%20%D7%9C%D7%A9%D7%A0%D7%AA%202026.pdf", official: true),
        SourceRef(title: "Коль-Зхут: страховые взносы за наёмного работника", url: "https://www.kolzchut.org.il/ru/%D0%A1%D1%82%D1%80%D0%B0%D1%85%D0%BE%D0%B2%D1%8B%D0%B5_%D0%B2%D0%B7%D0%BD%D0%BE%D1%81%D1%8B_%D0%B7%D0%B0_%D0%BD%D0%B0%D0%B5%D0%BC%D0%BD%D0%BE%D0%B3%D0%BE_%D1%80%D0%B0%D0%B1%D0%BE%D1%82%D0%BD%D0%B8%D0%BA%D0%B0", official: false)
    ],
    "pension": [
        SourceRef(title: "Минтруда: право на пенсионное страхование", url: "https://www.gov.il/he/pages/pension-insurance", official: true),
        SourceRef(title: "Коль-Зхут: обязательное пенсионное страхование работников", url: "https://www.kolzchut.org.il/ru/%D0%9E%D0%B1%D1%8F%D0%B7%D0%B0%D1%82%D0%B5%D0%BB%D1%8C%D0%BD%D0%BE%D0%B5_%D0%BF%D0%B5%D0%BD%D1%81%D0%B8%D0%BE%D0%BD%D0%BD%D0%BE%D0%B5_%D1%81%D1%82%D1%80%D0%B0%D1%85%D0%BE%D0%B2%D0%B0%D0%BD%D0%B8%D0%B5_%D1%80%D0%B0%D0%B1%D0%BE%D1%82%D0%BD%D0%B8%D0%BA%D0%BE%D0%B2", official: false)
    ],
    "pension_credit": [
        SourceRef(title: "Налоговое управление: руководство «Знай свои права» 2025 (ст. 45א)", url: "https://www.gov.il/BlobFolder/generalpage/income-tax-guide-knowyourright/he/Guides_IncomeTax_da-2025.pdf", official: true),
        SourceRef(title: "Коль-Зхут: налоговая льгота за пенсионные отчисления", url: "https://www.kolzchut.org.il/ru/%D0%9D%D0%B0%D0%BB%D0%BE%D0%B3%D0%BE%D0%B2%D0%B0%D1%8F_%D0%BB%D1%8C%D0%B3%D0%BE%D1%82%D0%B0_%D0%BF%D1%80%D0%B8_%D0%BE%D0%BF%D0%BB%D0%B0%D1%82%D0%B5_%D0%BF%D0%BE%D0%B4%D0%BE%D1%85%D0%BE%D0%B4%D0%BD%D0%BE%D0%B3%D0%BE_%D0%BD%D0%B0%D0%BB%D0%BE%D0%B3%D0%B0_%D0%B2_%D1%81%D0%BB%D1%83%D1%87%D0%B0%D0%B5_%D0%BF%D0%B5%D0%BD%D1%81%D0%B8%D0%BE%D0%BD%D0%BD%D1%8B%D1%85_%D0%BE%D1%82%D1%87%D0%B8%D1%81%D0%BB%D0%B5%D0%BD%D0%B8%D0%B9", official: false)
    ],
    "minimum_wage": [
        SourceRef(title: "Битуах леуми: минимальная зарплата", url: "https://www.btl.gov.il/Mediniyut/GeneralData/Pages/%D7%A9%D7%9B%D7%A8%20%D7%9E%D7%99%D7%A0%D7%99%D7%9E%D7%95%D7%9D.aspx", official: true),
        SourceRef(title: "Коль-Зхут: минимальная заработная плата", url: "https://www.kolzchut.org.il/ru/%D0%9C%D0%B8%D0%BD%D0%B8%D0%BC%D0%B0%D0%BB%D1%8C%D0%BD%D0%B0%D1%8F_%D0%B7%D0%B0%D1%80%D0%B0%D0%B1%D0%BE%D1%82%D0%BD%D0%B0%D1%8F_%D0%BF%D0%BB%D0%B0%D1%82%D0%B0", official: false)
    ],
    "travel": [
        SourceRef(title: "Минтруда: צו הרחבה о расходах работодателя на проезд (2016)", url: "https://www.gov.il/BlobFolder/dynamiccollectorresultitem/extention-order-travel-expenses-2016/he/extention-order-travel-expenses-2016.pdf", official: true),
        SourceRef(title: "Коль-Зхут: возмещение расходов на дорогу", url: "https://www.kolzchut.org.il/ru/%D0%92%D0%BE%D0%B7%D0%BC%D0%B5%D1%89%D0%B5%D0%BD%D0%B8%D0%B5_%D1%80%D0%B0%D1%81%D1%85%D0%BE%D0%B4%D0%BE%D0%B2_%D0%BD%D0%B0_%D0%B4%D0%BE%D1%80%D0%BE%D0%B3%D1%83", official: false)
    ],
    "hours_overtime": [
        SourceRef(title: "Минтруда: часы работы и сверхурочные", url: "https://www.gov.il/he/pages/overtime-and-extra-hours", official: true),
        SourceRef(title: "Коль-Зхут: оплата сверхурочных часов", url: "https://www.kolzchut.org.il/ru/%D0%9E%D0%BF%D0%BB%D0%B0%D1%82%D0%B0_%D1%81%D0%B2%D0%B5%D1%80%D1%85%D1%83%D1%80%D0%BE%D1%87%D0%BD%D1%8B%D1%85_%D1%87%D0%B0%D1%81%D0%BE%D0%B2_%D1%80%D0%B0%D0%B1%D0%BE%D1%82%D1%8B", official: false)
    ],
    "night": [
        SourceRef(title: "Минтруда: работа в ночное время", url: "https://www.gov.il/he/pages/working-at-night", official: true),
        SourceRef(title: "Коль-Зхут: работа в ночную смену", url: "https://www.kolzchut.org.il/ru/%D0%A0%D0%B0%D0%B1%D0%BE%D1%82%D0%B0_%D0%B2_%D0%BD%D0%BE%D1%87%D0%BD%D1%83%D1%8E_%D1%81%D0%BC%D0%B5%D0%BD%D1%83", official: false)
    ],
    "rest_days": [
        SourceRef(title: "Минтруда: еженедельный отдых и праздничные дни", url: "https://www.gov.il/he/pages/weekends-and-holidays", official: true),
        SourceRef(title: "Коль-Зхут: вознаграждение за работу в еженедельный выходной", url: "https://www.kolzchut.org.il/ru/%D0%92%D0%BE%D0%B7%D0%BD%D0%B0%D0%B3%D1%80%D0%B0%D0%B6%D0%B4%D0%B5%D0%BD%D0%B8%D0%B5_%D0%B7%D0%B0_%D1%80%D0%B0%D0%B1%D0%BE%D1%82%D1%83_%D0%B2_%D0%B5%D0%B6%D0%B5%D0%BD%D0%B5%D0%B4%D0%B5%D0%BB%D1%8C%D0%BD%D1%8B%D0%B9_%D0%B2%D1%8B%D1%85%D0%BE%D0%B4%D0%BD%D0%BE%D0%B9_%D0%B4%D0%B5%D0%BD%D1%8C", official: false)
    ],
    "holidays": [
        SourceRef(title: "Минтруда: צו הרחבה «הסכם מסגרת 2000», ст. 7 — דמי חגים", url: "https://www.gov.il/BlobFolder/dynamiccollectorresultitem/framework-agreement-2000/he/framework-agreement-2000.pdf", official: true),
        SourceRef(title: "Коль-Зхут: оплата праздничных дней", url: "https://www.kolzchut.org.il/ru/%D0%9E%D0%BF%D0%BB%D0%B0%D1%82%D0%B0_%D0%BF%D1%80%D0%B0%D0%B7%D0%B4%D0%BD%D0%B8%D1%87%D0%BD%D1%8B%D1%85_%D0%B4%D0%BD%D0%B5%D0%B9", official: false)
    ],
    "havraa": [
        SourceRef(title: "Решумот, ילקוט הפרסומים 14863 (18.08.2026): צו הרחבה о дмей хавраа 2026", url: "https://www.gov.il/BlobFolder/dynamiccollectorresultitem/order14863/he/workers-rights_order14863.pdf", official: true),
        SourceRef(title: "Коль-Зхут: выплаты на оздоровление", url: "https://www.kolzchut.org.il/ru/%D0%92%D1%8B%D0%BF%D0%BB%D0%B0%D1%82%D1%8B_%D0%BD%D0%B0_%D0%BE%D0%B7%D0%B4%D0%BE%D1%80%D0%BE%D0%B2%D0%BB%D0%B5%D0%BD%D0%B8%D0%B5", official: false)
    ],
    "sick": [
        SourceRef(title: "Закон об оплате больничных (Битуах Леуми)", url: "https://www.btl.gov.il/Laws1/00_0098_000000.pdf", official: true),
        SourceRef(title: "Коль-Зхут: больничные дни", url: "https://www.kolzchut.org.il/ru/%D0%91%D0%BE%D0%BB%D1%8C%D0%BD%D0%B8%D1%87%D0%BD%D1%8B%D0%B5_%D0%B4%D0%BD%D0%B8", official: false)
    ],
    "vacation": [
        SourceRef(title: "Закон о ежегодном отпуске с поправкой 2016 года (Битуах Леуми)", url: "https://www.btl.gov.il/Laws1/00_0082_000000.pdf", official: true),
        SourceRef(title: "Коль-Зхут: расчёт дней отпуска при 5-дневной неделе", url: "https://www.kolzchut.org.il/ru/%D0%A0%D0%B0%D1%81%D1%87%D0%B5%D1%82_%D0%BA%D0%BE%D0%BB%D0%B8%D1%87%D0%B5%D1%81%D1%82%D0%B2%D0%B0_%D0%B4%D0%BD%D0%B5%D0%B9_%D0%B5%D0%B6%D0%B5%D0%B3%D0%BE%D0%B4%D0%BD%D0%BE%D0%B3%D0%BE_%D0%BE%D1%82%D0%BF%D1%83%D1%81%D0%BA%D0%B0_%D0%B4%D0%BB%D1%8F_%D1%80%D0%B0%D0%B1%D0%BE%D1%82%D0%BD%D0%B8%D0%BA%D0%BE%D0%B2_%D1%81_5-%D0%B4%D0%BD%D0%B5%D0%B2%D0%BD%D0%BE%D0%B9_%D1%80%D0%B0%D0%B1%D0%BE%D1%87%D0%B5%D0%B9_%D0%BD%D0%B5%D0%B4%D0%B5%D0%BB%D0%B5%D0%B9", official: false)
    ],
    "tax_refund": [
        SourceRef(title: "Налоговое управление: заявление на возврат налога (форма 135)", url: "https://www.gov.il/he/service/itc135", official: true),
        SourceRef(title: "Коль-Зхут: возврат подоходного налога", url: "https://www.kolzchut.org.il/ru/%D0%92%D0%BE%D0%B7%D0%B2%D1%80%D0%B0%D1%82_%D0%BF%D0%BE%D0%B4%D0%BE%D1%85%D0%BE%D0%B4%D0%BD%D0%BE%D0%B3%D0%BE_%D0%BD%D0%B0%D0%BB%D0%BE%D0%B3%D0%B0", official: false)
    ]
]

func sources(_ id: String) -> [SourceRef] {
    legalSources2026[id] ?? []
}
