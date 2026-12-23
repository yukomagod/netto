import Foundation

public enum PensionEligibility {
    /// Первый месяц пенсионных отчислений: с прежним фондом — месяц начала работы,
    /// без него — 7-й месяц работы (месяц начала + 6).
    public static func firstPensionMonth(employmentStart: Date, hadFundBefore: Bool, calendar: IsraelCalendar) -> YearMonth {
        let start = calendar.yearMonth(employmentStart)
        return hadFundBefore ? start : start.adding(months: 6)
    }

    /// Первый месяц пенсии с учётом и стажа, и возраста (мужчины с 21 года, женщины с 20 — с месяца дня
    /// рождения; пол не указан — как мужчина). nil — ограничений нет: не заданы ни начало работы, ни дата рождения.
    public static func firstMonth(rules: JobRules, profile: TaxProfile, calendar: IsraelCalendar) -> YearMonth? {
        let byService = rules.employmentStart.map {
            firstPensionMonth(employmentStart: $0, hadFundBefore: rules.hadPensionFundBefore, calendar: calendar)
        }
        let byAge = profile.birthDate.map {
            calendar.yearMonth($0).adding(months: 12 * (profile.sex ?? .male).pensionAge)
        }
        return [byService, byAge].compactMap { $0 }.max()
    }

    /// Удерживается ли пенсия в месяце `month`: только Израиль и не раньше `firstMonth`.
    /// Один ответ для расчёта месяца и для порога «без налога».
    public static func isActive(in month: YearMonth, rules: JobRules, profile: TaxProfile = TaxProfile(),
                                calendar: IsraelCalendar) -> Bool {
        guard rules.jurisdiction == .israel else { return false }
        guard let first = firstMonth(rules: rules, profile: profile, calendar: calendar) else { return true }
        return month >= first
    }
}
