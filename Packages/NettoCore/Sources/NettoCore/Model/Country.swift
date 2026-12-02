import Foundation

/// Страна, по законам которой считается зарплата. Валюта выбирает страну:
/// ₪ — Израиль, ₴ — Украина, £ — Великобритания, $ — США.
public enum Country: String, Codable, CaseIterable, Sendable {
    case israel
    case ukraine
    case uk
    case usa

    public var currencyCode: String {
        switch self {
        case .israel: return "ILS"
        case .ukraine: return "UAH"
        case .uk: return "GBP"
        case .usa: return "USD"
        }
    }

    public static func forCurrency(_ code: String) -> Country? {
        allCases.first { $0.currencyCode == code }
    }

    /// Часовой пояс страны; для США — пояс штата, без штата — nil (пояс устройства).
    public func timeZoneIdentifier(state: USState?) -> String? {
        switch self {
        case .israel: return "Asia/Jerusalem"
        case .ukraine: return "Europe/Kyiv"
        case .uk: return "Europe/London"
        case .usa:
            switch state {
            case .california, .washington: return "America/Los_Angeles"
            case .texas, .illinois: return "America/Chicago"
            case .newYork, .florida, .massachusetts, .newJersey: return "America/New_York"
            case nil: return nil
            }
        }
    }

    /// 1 — неделя с воскресенья (Израиль, США), 2 — с понедельника (Украина, Великобритания).
    public var firstWeekday: Int {
        self == .ukraine || self == .uk ? 2 : 1
    }

    /// Правила расчёта по закону страны (и штата США). Ставка берётся та, что передана.
    public static func lawRules(_ country: Country, state: USState?, hourlyRate: Decimal) -> JobRules {
        var rules = JobRules(hourlyRate: hourlyRate)
        switch country {
        case .israel:
            break
        case .ukraine:
            // КЗпП: сверхурочные — двойная оплата (ст. 106) сверх 8 ч в день и 40 ч в неделю,
            // работа в выходной — двойная (ст. 107), ночные 22–06 — не меньше +20% (ст. 108).
            rules.restWindow = .weekend
            rules.holidaysAsRest = false
            rules.nightRule = false
            rules.weeklyOvertime = true
            rules.weeklyNormMinutes = 40 * 60
            rules.weeklyOvertimePercent = 200
            rules.overtimeTiers = [OvertimeTier(afterMinutes: 8 * 60, percent: 200)]
            rules.percents = OvertimePercents(base: 100, rest: 200, restOt1: 200, restOt2: 200)
            rules.nightPremiumPercent = 20
            rules.travel = .none
            rules.dailyGoal = .hours(minutes: 8 * 60)
        case .uk:
            // Надбавок за переработку, ночь и выходные по закону нет — только по договору.
            rules.restWindow = .none
            rules.holidaysAsRest = false
            rules.nightRule = false
            rules.weeklyOvertime = false
            rules.overtimeTiers = []
            rules.travel = .none
            rules.dailyGoal = .hours(minutes: 8 * 60)
        case .usa:
            // FLSA: ×1,5 сверх 40 ч в рабочую неделю. Калифорния ещё и по дням: ×1,5 сверх 8 ч, ×2 сверх 12 ч.
            rules.restWindow = .none
            rules.holidaysAsRest = false
            rules.nightRule = false
            rules.weeklyOvertime = true
            rules.weeklyNormMinutes = 40 * 60
            rules.weeklyOvertimePercent = 150
            rules.overtimeTiers = state == .california
                ? [OvertimeTier(afterMinutes: 8 * 60, percent: 150), OvertimeTier(afterMinutes: 12 * 60, percent: 200)]
                : []
            rules.travel = .none
            rules.dailyGoal = .hours(minutes: 8 * 60)
        }
        return rules
    }
}

/// Штаты США со своими правилами. Остальные — только федеральные.
public enum USState: String, Codable, CaseIterable, Sendable {
    case california = "CA"
    case newYork = "NY"
    case texas = "TX"
    case florida = "FL"
    case washington = "WA"
    case illinois = "IL"
    case massachusetts = "MA"
    case newJersey = "NJ"
}
