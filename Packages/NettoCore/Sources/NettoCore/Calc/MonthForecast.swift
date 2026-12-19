import Foundation

/// Прогноз на месяц: сколько получится к его концу, если и дальше идти тем же темпом.
public enum MonthForecast {
    /// Доля месяца, с которой прогноз уже не слишком шумный (около пяти дней из тридцати).
    public static let minimumShare = 0.15

    /// `soFar` — набранное на этот момент. nil — месяц не идёт сейчас, ещё слишком рано или набрано 0.
    public static func total(soFar: Decimal, month: YearMonth, now: Date, calendar: IsraelCalendar = .shared) -> Decimal? {
        let range = calendar.monthRange(month)
        guard soFar > 0, range.contains(now) else { return nil }
        let length = range.upperBound.timeIntervalSince(range.lowerBound)
        let elapsed = now.timeIntervalSince(range.lowerBound)
        guard length > 0, elapsed / length >= minimumShare else { return nil }
        return soFar * Decimal(length) / Decimal(elapsed)
    }
}
