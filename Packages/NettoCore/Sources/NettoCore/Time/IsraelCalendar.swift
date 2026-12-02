import Foundation

/// Григорианский календарь в часовом поясе Израиля, неделя с воскресенья.
public struct IsraelCalendar: @unchecked Sendable {
    public static let shared = IsraelCalendar()

    public let calendar: Calendar

    public init(timeZone: TimeZone = TimeZone(identifier: "Asia/Jerusalem")!) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.firstWeekday = 1
        calendar = cal
    }

    /// Локальная дата и время Израиля.
    public func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Начало местных суток.
    public func workDay(of date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    /// Воскресенье 00:00 той недели, в которую попадает дата.
    public func weekStart(of date: Date) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        return calendar.date(byAdding: .day, value: -(weekday - 1), to: day)!
    }

    public func minuteOfDay(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour! * 60 + parts.minute!
    }

    /// 1 — воскресенье … 7 — суббота.
    public func weekday(_ date: Date) -> Int {
        calendar.component(.weekday, from: date)
    }

    public func yearMonth(_ date: Date) -> YearMonth {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return YearMonth(year: parts.year!, month: parts.month!)
    }

    public func monthRange(_ month: YearMonth) -> Range<Date> {
        let start = date(month.year, month.month, 1)
        let end = calendar.date(byAdding: .month, value: 1, to: start)!
        return start..<end
    }

    /// Ключ дня вида 20261121 — для быстрых сравнений.
    func dayKey(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return parts.year! * 10_000 + parts.month! * 100 + parts.day!
    }
}
