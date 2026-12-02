import Foundation

/// Оплачиваемые минуты смены: по одной дате на каждую полную минуту, без перерывов.
public enum PaidMinutes {
    public static func minuteStarts(of shift: Shift, now: Date) -> [Date] {
        let end = shift.end ?? now
        guard end > shift.start else { return [] }
        let breaks = shift.breaks.map { ($0.start, $0.end ?? now) }
        var result: [Date] = []
        result.reserveCapacity(Int(end.timeIntervalSince(shift.start) / 60))
        var minute = shift.start
        while minute.addingTimeInterval(60) <= end {
            if !breaks.contains(where: { minute >= $0.0 && minute < $0.1 }) {
                result.append(minute)
            }
            minute = minute.addingTimeInterval(60)
        }
        return result
    }
}
