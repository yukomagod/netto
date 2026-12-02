import Foundation

/// Ночная смена: не меньше 2 оплачиваемых часов между 22:00 и 06:00 (research §7).
public enum NightRule {
    public static func isNightShift(_ paid: [Date], calendar: IsraelCalendar) -> Bool {
        var count = 0
        for minute in paid {
            let m = calendar.minuteOfDay(minute)
            if m >= 22 * 60 || m < 6 * 60 {
                count += 1
                if count >= 120 { return true }
            }
        }
        return false
    }
}
