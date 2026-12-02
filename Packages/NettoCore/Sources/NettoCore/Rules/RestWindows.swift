import Foundation

/// Окна шабата и праздников. Праздник: с вечера накануне (как шабат в пятницу) до вечера самого дня.
public struct RestWindows: Sendable {
    private let fridayFrom: Int
    private let saturdayTo: Int
    private let holidaysAsRest: Bool
    private let calendar: IsraelCalendar

    public init(rule: RestWindowRule, holidaysAsRest: Bool, calendar: IsraelCalendar) {
        switch rule {
        case let .fixed(fridayFromMinute, saturdayToMinute):
            fridayFrom = fridayFromMinute
            saturdayTo = saturdayToMinute
        }
        self.holidaysAsRest = holidaysAsRest
        self.calendar = calendar
    }

    public func isRest(_ minuteStart: Date) -> Bool {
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
