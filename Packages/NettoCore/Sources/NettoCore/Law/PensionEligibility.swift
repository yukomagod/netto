import Foundation

public enum PensionEligibility {
    /// Первый месяц пенсионных отчислений: с прежним фондом — месяц начала работы,
    /// без него — 7-й месяц работы (месяц начала + 6).
    public static func firstPensionMonth(employmentStart: Date, hadFundBefore: Bool, calendar: IsraelCalendar) -> YearMonth {
        let start = calendar.yearMonth(employmentStart)
        return hadFundBefore ? start : start.adding(months: 6)
    }
}
