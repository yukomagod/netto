import Foundation

public enum PensionEligibility {
    /// Первый месяц пенсионных отчислений: с прежним фондом — месяц начала работы,
    /// без него — 7-й месяц работы (месяц начала + 6).
    public static func firstPensionMonth(employmentStart: Date, hadFundBefore: Bool, calendar: IsraelCalendar) -> YearMonth {
        let start = calendar.yearMonth(employmentStart)
        return hadFundBefore ? start : start.adding(months: 6)
    }

    /// Удерживается ли пенсия в месяце `month` по правилам работы: только Израиль; дата начала работы не задана —
    /// да; задана — с первого пенсионного месяца. Один ответ для расчёта месяца и для порога «без налога».
    public static func isActive(in month: YearMonth, rules: JobRules, calendar: IsraelCalendar) -> Bool {
        guard rules.jurisdiction == .israel else { return false }
        guard let start = rules.employmentStart else { return true }
        return month >= firstPensionMonth(employmentStart: start, hadFundBefore: rules.hadPensionFundBefore,
                                          calendar: calendar)
    }
}
