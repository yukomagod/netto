import NettoCore

/// Подписи стран, штатов и налоговых вариантов по-русски.
extension Country {
    var title: String {
        switch self {
        case .israel: return "Израиль"
        case .ukraine: return "Украина"
        case .uk: return "Великобритания"
        case .usa: return "США"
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
        case .israel: return "агорот"
        case .ukraine: return "копеек"
        case .uk: return "пенсов"
        case .usa: return "центов"
        }
    }

    /// Что значит выбор страны: валюта и законы.
    var lawSummary: String {
        switch self {
        case .israel: return "Шекели, законы Израиля 2026: переработки, шабат, налоги, пенсия."
        case .ukraine: return "Гривны, законы Украины: сверхурочные ×2, выходные ×2, ночные +20%, ПДФО и военный сбор."
        case .uk: return "Фунты, законы Великобритании: PAYE, National Insurance, пенсия auto-enrolment."
        case .usa: return "Доллары, законы США: переработка ×1,5 сверх 40 ч, федеральные налоги и налоги штата."
        }
    }

    func overtimeFooter(state: USState?) -> String {
        switch self {
        case .israel:
            return "По закону: после 8:36 смены — 125%, ещё через 2 ч — 150%. Поменяй, если у работодателя иначе."
        case .ukraine:
            return "По закону Украины сверхурочные — двойная оплата: больше 8 ч в день или 40 ч в неделю."
        case .uk:
            return "По закону надбавки за переработку нет. Добавь уровень, если она есть в твоём договоре."
        case .usa:
            return state == .california
                ? "Калифорния: ×1,5 сверх 8 ч и ×2 сверх 12 ч в день, ×1,5 сверх 40 ч в неделю."
                : "По закону США: ×1,5 сверх 40 ч в рабочую неделю. Дневной переработки нет."
        }
    }
}

extension USState {
    var title: String {
        switch self {
        case .california: return "Калифорния"
        case .newYork: return "Нью-Йорк"
        case .texas: return "Техас"
        case .florida: return "Флорида"
        case .washington: return "Вашингтон"
        case .illinois: return "Иллинойс"
        case .massachusetts: return "Массачусетс"
        case .newJersey: return "Нью-Джерси"
        }
    }
}

extension USFilingStatus {
    var title: String {
        switch self {
        case .single: return "Один / отдельно"
        case .marriedJointly: return "В браке, совместно"
        case .headOfHousehold: return "Глава семьи"
        }
    }
}

extension UKStudentLoan {
    var title: String {
        switch self {
        case .plan1: return "Plan 1"
        case .plan2: return "Plan 2"
        case .plan4: return "Plan 4 (Шотландия)"
        case .plan5: return "Plan 5"
        case .postgraduate: return "Postgraduate"
        }
    }
}
