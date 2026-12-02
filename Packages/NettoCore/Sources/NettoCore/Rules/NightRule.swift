import Foundation

/// Ночная смена: не меньше 2 оплачиваемых часов между 22:00 и 06:00 (research §7).
public enum NightRule {
    /// Минута между 22:00 и 06:00 по местному времени.
    public static func isNightMinute(_ minute: Date, calendar: IsraelCalendar) -> Bool {
        let m = calendar.minuteOfDay(minute)
        return m >= 22 * 60 || m < 6 * 60
    }

    public static func isNightShift(_ paid: [Date], calendar: IsraelCalendar) -> Bool {
        var count = 0
        var lastHour = Int.min
        var nightHour = false
        for minute in paid {
            // 22:00 и 06:00 — целые часы, поэтому признак ночи один на весь час.
            let hour = Int((minute.timeIntervalSinceReferenceDate / 3600).rounded(.down))
            if hour != lastHour {
                lastHour = hour
                let m = calendar.minuteOfDay(minute)
                nightHour = m >= 22 * 60 || m < 6 * 60
            }
            if nightHour {
                count += 1
                if count >= 120 { return true }
            }
        }
        return false
    }

    /// Сколько оплачиваемых минут приходится на 22:00–06:00 — для ночной надбавки.
    public static func nightMinutes(_ paid: [Date], calendar: IsraelCalendar) -> Int {
        var count = 0
        var lastHour = Int.min
        var nightHour = false
        for minute in paid {
            let hour = Int((minute.timeIntervalSinceReferenceDate / 3600).rounded(.down))
            if hour != lastHour {
                lastHour = hour
                let m = calendar.minuteOfDay(minute)
                nightHour = m >= 22 * 60 || m < 6 * 60
            }
            if nightHour { count += 1 }
        }
        return count
    }
}
