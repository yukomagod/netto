import Foundation

/// Окна выходных. Израиль: шабат и праздники (праздник — с вечера накануне, как шабат в пятницу, до вечера
/// самого дня). Украина: суббота и воскресенье. Великобритания и США: надбавки за выходные по закону нет.
public struct RestWindows: Sendable {
    private let rule: RestWindowRule
    private let fridayFrom: Int
    private let saturdayTo: Int
    private let holidaysAsRest: Bool
    private let calendar: IsraelCalendar

    public init(rule: RestWindowRule, holidaysAsRest: Bool, calendar: IsraelCalendar) {
        self.rule = rule
        switch rule {
        case let .fixed(fridayFromMinute, saturdayToMinute):
            fridayFrom = fridayFromMinute
            saturdayTo = saturdayToMinute
        case .weekend, .none:
            fridayFrom = 0
            saturdayTo = 0
        }
        self.holidaysAsRest = holidaysAsRest
        self.calendar = calendar
    }

    public func isRest(_ minuteStart: Date) -> Bool {
        switch rule {
        case .none:
            return false
        case .weekend:
            let weekday = calendar.weekday(minuteStart)
            return weekday == 7 || weekday == 1
        case .fixed:
            return isShabbatOrHoliday(minuteStart)
        }
    }

    private func isShabbatOrHoliday(_ minuteStart: Date) -> Bool {
        let minute = calendar.minuteOfDay(minuteStart)
        let weekday = calendar.weekday(minuteStart)
        if weekday == 6 && minute >= fridayFrom { return true }
        if weekday == 7 && minute < saturdayTo { return true }
        guard holidaysAsRest else { return false }
        if minute < saturdayTo && Holidays.allKeys.contains(calendar.dayKey(minuteStart)) { return true }
        if minute >= fridayFrom,
           let next = calendar.calendar.date(byAdding: .day, value: 1, to: minuteStart),
           Holidays.allKeys.contains(calendar.dayKey(next)) {
            return true
        }
        return false
    }
}
