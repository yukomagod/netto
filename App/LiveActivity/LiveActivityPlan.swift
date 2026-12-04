import Foundation
import NettoCore

/// Что показать на плашке для смены и когда её продлевать.
enum LiveActivityPlan {
    static func contentState(for shift: Shift, among shifts: [Shift], rules: JobRules, now: Date,
                             calendar: IsraelCalendar = .shared) -> ShiftActivityAttributes.ContentState {
        let closedBreaks = shift.breaks.reduce(0.0) { total, item in
            guard let end = item.end else { return total }
            return total + end.timeIntervalSince(item.start)
        }
        let displayStart = shift.start.addingTimeInterval(closedBreaks)
        let pausedAt = shift.breaks.last { $0.end == nil }?.start
        let status = ShiftProjection.status(shift, among: shifts, rules: rules, now: now, calendar: calendar)
        let goalAt = ShiftProjection.goalReachedAt(shift, rules: rules, now: now, calendar: calendar)
        let goalEarned = pausedAt == nil
            ? goalAt.flatMap { $0 > now ? ShiftProjection.earned(shift, among: shifts, rules: rules, now: $0, calendar: calendar) : nil }
            : nil
        let percent = status.current.flatMap { DaySplitter.percent($0, rules: rules) } ?? rules.percents.base
        // Ночная надбавка — отдельно от ставки: «100% + 20% · 144 ₴/ч», «100% + 20% с 22:00».
        let night = status.nightPremium
        let next = status.nextChange.flatMap { change in
            DaySplitter.percent(change.category, rules: rules).map {
                L("%@ с %@", Fmt.percent($0, night: change.nightPremium ? rules.nightPremiumPercent : nil), Fmt.time(change.at))
            }
        }
        return ShiftActivityAttributes.ContentState(
            displayStart: displayStart, pausedAt: pausedAt, goalAt: goalAt, goalEarned: goalEarned,
            rateLabel: L("%@ · %@/ч", Fmt.percent(percent, night: night),
                         Fmt.rate(rules.hourlyRate * (percent + (night ?? 0)) / 100)),
            nextRateText: next,
            rateColor: PayColors.hex(status.current ?? .base))
    }

    /// Сколько «Точно закончить?» на плашке ждёт второго нажатия.
    static let endConfirmWindow: TimeInterval = 8

    /// Второе нажатие «Закончить» на плашке — в течение `endConfirmWindow` после первого.
    static func endConfirmed(armedAt: Date?, now: Date) -> Bool {
        guard let armedAt else { return false }
        let elapsed = now.timeIntervalSince(armedAt)
        return elapsed >= 0 && elapsed <= endConfirmWindow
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
