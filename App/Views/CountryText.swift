import NettoCore

/// Подписи стран, штатов и налоговых вариантов по-русски.
extension Country {
    var title: String {
        switch self {
        case .israel: return L("Израиль")
        case .ukraine: return L("Украина")
        case .uk: return L("Великобритания")
        case .usa: return L("США")
        }
    }

    var flag: String {
        switch self {
        case .israel: return "🇮🇱"
        case .ukraine: return "🇺🇦"
        case .uk: return "🇬🇧"
        case .usa: return "🇺🇸"
        }
    }

    var symbol: String {
        switch self {
        case .israel: return "₪"
        case .ukraine: return "₴"
        case .uk: return "£"
        case .usa: return "$"
        }
    }

    /// Мелкая монета — для подписи «счётчик может обгонять на несколько …».
    var minorUnit: String {
        switch self {
        case .israel: return L("агорот")
        case .ukraine: return L("копеек")
        case .uk: return L("пенсов")
        case .usa: return L("центов")
        }
    }

    /// Что значит выбор страны: валюта и законы.
    var lawSummary: String {
        switch self {
        case .israel: return L("Шекели, законы Израиля 2026: переработки, шабат, налоги, пенсия.")
        case .ukraine: return L("Гривны, законы Украины: сверхурочные ×2, выходные ×2, ночные +20%, ПДФО и военный сбор.")
        case .uk: return L("Фунты, законы Великобритании: PAYE, National Insurance, пенсия auto-enrolment.")
        case .usa: return L("Доллары, законы США: переработка ×1,5 сверх 40 ч, федеральные налоги и налоги штата.")
        }
    }

    func overtimeFooter(state: USState?) -> String {
        switch self {
        case .israel:
            return L("По закону: после 8:36 смены — 125%, ещё через 2 ч — 150%. Поменяй, если у работодателя иначе.")
        case .ukraine:
            return L("По закону Украины сверхурочные — двойная оплата: больше 8 ч в день или 40 ч в неделю.")
        case .uk:
            return L("По закону надбавки за переработку нет. Добавь уровень, если она есть в твоём договоре.")
        case .usa:
            return state == .california
                ? L("Калифорния: ×1,5 сверх 8 ч и ×2 сверх 12 ч в день, ×1,5 сверх 40 ч в неделю.")
                : L("По закону США: ×1,5 сверх 40 ч в рабочую неделю. Дневной переработки нет.")
        }
    }
}

extension USState {
    var title: String {
        switch self {
        case .california: return L("Калифорния")
        case .newYork: return L("Нью-Йорк")
        case .texas: return L("Техас")
        case .florida: return L("Флорида")
        case .washington: return L("Вашингтон")
        case .illinois: return L("Иллинойс")
        case .massachusetts: return L("Массачусетс")
        case .newJersey: return L("Нью-Джерси")
        }
    }
}

extension USFilingStatus {
    var title: String {
        switch self {
        case .single: return L("Один / отдельно")
        case .marriedJointly: return L("В браке, совместно")
        case .headOfHousehold: return L("Глава семьи")
        }
    }
}

extension UKStudentLoan {
    var title: String {
        switch self {
        case .plan1: return "Plan 1"
        case .plan2: return "Plan 2"
        case .plan4: return L("Plan 4 (Шотландия)")
        case .plan5: return "Plan 5"
        case .postgraduate: return "Postgraduate"
        }
    }
}
