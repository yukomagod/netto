import Foundation

/// Еврейские праздники — дни отдыха в Израиле (research §9, hebcal + Kol-Zchut): Песах I и VII, День независимости,
/// Шавуот, Рош ха-Шана I и II, Йом Кипур, Суккот I, Шмини Ацерет. Считаются по еврейскому календарю на любой год.
public enum Holidays {
    /// Годы, посчитанные заранее; остальные — по запросу.
    public static let coveredYears: ClosedRange<Int> = 2020...2040

    private static let table: [Int: [(month: Int, day: Int)]] =
        Dictionary(uniqueKeysWithValues: coveredYears.map { ($0, compute(year: $0)) })

    /// Дни отдыха года; nil — календарь их не дал.
    public static func restDays(year: Int) -> [DateComponents]? {
        let days = table[year] ?? compute(year: year)
        guard !days.isEmpty else { return nil }
        return days.map { DateComponents(year: year, month: $0.month, day: $0.day) }
    }

    /// Ключи дней вида 20260921 за посчитанные заранее годы.
    static let allKeys: Set<Int> = Set(table.flatMap { year, days in
        days.map { year * 10_000 + $0.month * 100 + $0.day }
    })

    /// Праздники григорианского года: весенние — из еврейского года `year + 3760`, осенние — уже из следующего.
    /// Месяцы еврейского календаря Foundation: тишрей — 1, нисан — 8, ияр — 9, сиван — 10 (в любой год).
    static func compute(year: Int) -> [(month: Int, day: Int)] {
        let zone = TimeZone(identifier: "Asia/Jerusalem") ?? .current
        var hebrew = Calendar(identifier: .hebrew)
        hebrew.timeZone = zone
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = zone
        func date(_ hebrewYear: Int, _ month: Int, _ day: Int) -> Date? {
            hebrew.date(from: DateComponents(year: hebrewYear, month: month, day: day, hour: 12))
        }
        let spring = year + 3760
        let autumn = year + 3761
        var dates = [date(spring, 8, 15), date(spring, 8, 21), independenceDay(date(spring, 9, 5), calendar: gregorian),
                     date(spring, 10, 6)]
        dates += [date(autumn, 1, 1), date(autumn, 1, 2), date(autumn, 1, 10), date(autumn, 1, 15), date(autumn, 1, 22)]
        let days = dates.compactMap { $0 }.map { gregorian.dateComponents([.year, .month, .day], from: $0) }
        guard days.count == 9, days.allSatisfy({ $0.year == year }) else { return [] }
        return days.compactMap { parts -> (month: Int, day: Int)? in
            guard let month = parts.month, let day = parts.day else { return nil }
            return (month, day)
        }
    }

    /// День независимости — 5 ияра; в пятницу или субботу — в четверг перед ним, в понедельник — во вторник.
    private static func independenceDay(_ fifth: Date?, calendar: Calendar) -> Date? {
        guard let fifth else { return nil }
        switch calendar.component(.weekday, from: fifth) {
        case 6: return calendar.date(byAdding: .day, value: -1, to: fifth)
        case 7: return calendar.date(byAdding: .day, value: -2, to: fifth)
        case 2: return calendar.date(byAdding: .day, value: 1, to: fifth)
        default: return fifth
        }
    }
}
