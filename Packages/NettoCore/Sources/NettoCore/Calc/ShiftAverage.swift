import Foundation

/// Средняя смена месяца: время закончившихся смен без перерывов, поделённое на их число.
public struct ShiftAverage: Equatable, Sendable {
    public var count: Int
    public var seconds: Double

    /// Среднее в секундах; nil — закончившихся смен в месяце нет.
    public var averageSeconds: Int? {
        count > 0 ? Int((seconds / Double(count)).rounded()) : nil
    }

    public static func of(_ shifts: [Shift], in month: YearMonth, calendar: IsraelCalendar = .shared) -> ShiftAverage {
        of(shifts, calendar: calendar) { calendar.yearMonth($0.start) == month }
    }

    /// Средняя смена года.
    public static func of(_ shifts: [Shift], inYear year: Int, calendar: IsraelCalendar = .shared) -> ShiftAverage {
        of(shifts, calendar: calendar) { calendar.yearMonth($0.start).year == year }
    }

    private static func of(_ shifts: [Shift], calendar: IsraelCalendar, where included: (Shift) -> Bool) -> ShiftAverage {
        var count = 0
        var seconds = 0.0
        for shift in shifts {
            guard let end = shift.end, included(shift) else { continue }
            let pauses = shift.breaks.reduce(0.0) { $0 + max(0, ($1.end ?? $1.start).timeIntervalSince($1.start)) }
            count += 1
            seconds += max(0, end.timeIntervalSince(shift.start) - pauses)
        }
        return ShiftAverage(count: count, seconds: seconds)
    }
}
