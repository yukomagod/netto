import Foundation
import NettoCore

/// Что показать на плашке для смены и когда её продлевать.
enum LiveActivityPlan {
    static func contentState(for shift: Shift, rules: JobRules, now: Date,
                             calendar: IsraelCalendar = .shared) -> ShiftActivityAttributes.ContentState {
        let closedBreaks = shift.breaks.reduce(0.0) { total, item in
            guard let end = item.end else { return total }
            return total + end.timeIntervalSince(item.start)
        }
        let displayStart = shift.start.addingTimeInterval(closedBreaks)
        let pausedAt = shift.breaks.last { $0.end == nil }?.start
        let thresholds = OvertimeThresholds(rules: rules, night: false)
        let overtimeAt = displayStart.addingTimeInterval(Double(thresholds.tier1 == Int.max ? 24 * 60 : thresholds.tier1) * 60)
        let goalAt = ShiftProjection.goalReachedAt(shift, rules: rules, now: now, calendar: calendar)
        let earned = ShiftProjection.earned(shift, rules: rules, now: now, calendar: calendar)
        let rate = rules.hourlyRate.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "ru_RU")))
        return ShiftActivityAttributes.ContentState(
            displayStart: displayStart, pausedAt: pausedAt, goalAt: goalAt, overtimeAt: overtimeAt,
            earnedAt: now, earned: earned, rateLabel: "\(rate) ₪/ч")
    }

    /// С 7 ч 30 мин плашка помечается устаревшей и показывает «Продлить».
    static func staleDate(activityStartedAt: Date) -> Date {
        activityStartedAt.addingTimeInterval(7.5 * 3600)
    }

    /// Запасное напоминание открыть приложение до 8-часового предела iOS.
    static func refreshReminderDate(activityStartedAt: Date) -> Date {
        activityStartedAt.addingTimeInterval(7.75 * 3600)
    }
}
