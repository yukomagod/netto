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

    /// Прогноз по твоему графику: набранное + сколько ещё смен, судя по дням недели последних недель.
    /// Выходные и отгулы не считаются «нулём», а ночь/день недели учитываются. Без истории (меньше двух недель)
    /// или без законченной смены в месяце — прежний прогноз по темпу.
    public static func total(soFar: Decimal, month: YearMonth, now: Date, shifts: [Shift],
                             daysOff: [Date] = [], calendar: IsraelCalendar = .shared) -> Decimal? {
        let range = calendar.monthRange(month)
        guard soFar > 0, range.contains(now) else { return nil }
        let day = 86400.0
        let today = calendar.workDay(of: now)
        guard let first = shifts.map(\.start).min(), today.timeIntervalSince(first) >= 14 * day else {
            return total(soFar: soFar, month: month, now: now, calendar: calendar)
        }
        // Какие дни недели обычно рабочие: доля недель, в которых в этот день была смена (последние 8 недель).
        let from = max(first, today.addingTimeInterval(-56 * day))
        let weeks = today.timeIntervalSince(from) / (7 * day)
        var workedDays = [Int: Set<Date>]()
        for shift in shifts where shift.start >= from && shift.start < today {
            let d = calendar.workDay(of: shift.start)
            workedDays[calendar.weekday(d), default: []].insert(d)
        }
        let off = Set(daysOff.map { calendar.workDay(of: $0) })
        func chance(_ date: Date) -> Double {
            if off.contains(date) { return 0 }
            return min(1, Double(workedDays[calendar.weekday(date)]?.count ?? 0) / max(weeks, 1))
        }

        let inMonth = shifts.filter { $0.start <= now && range.contains($0.start) }
        let finished = inMonth.filter { $0.end != nil }
        var done = Double(finished.count)
        if let active = inMonth.first(where: { $0.end == nil }) {
            let average = ShiftAverage.of(shifts, in: month, calendar: calendar).seconds / max(done, 1)
            done += done > 0 && average > 0 ? min(1, now.timeIntervalSince(active.start) / average) : 1
        }
        guard done >= 1 else { return total(soFar: soFar, month: month, now: now, calendar: calendar) }

        var remaining = 0.0
        var cursor = today
        while cursor < range.upperBound {
            if cursor == today {
                let worked = shifts.contains { calendar.workDay(of: $0.start) == today }
                if !worked && !off.contains(today) { remaining += chance(cursor) * (1 - Double(calendar.minuteOfDay(now)) / 1440) }
            } else {
                remaining += chance(cursor)
            }
            cursor = calendar.workDay(of: cursor.addingTimeInterval(day * 1.05))
        }
        return soFar * Decimal(done + remaining) / Decimal(done)
    }
}
