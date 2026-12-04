import Foundation
import NettoCore

/// Что показать на плашке для смены и когда её продлевать.
enum LiveActivityPlan {
    static func contentState(for shift: Shift, among shifts: [Shift], rules: JobRules, now: Date,
                             calendar: IsraelCalendar = .shared) -> ShiftActivityAttributes.ContentState {
        let status = ShiftProjection.status(shift, among: shifts, rules: rules, now: now, calendar: calendar)
        // Перерывы после того, как смена перестала считаться, таймер не сдвигают.
        let closedBreaks = shift.breakSeconds(upTo: status.stoppedAt ?? .distantFuture, countingOpen: false)
        let displayStart = shift.start.addingTimeInterval(closedBreaks)
        let pausedAt = shift.breaks.last { $0.end == nil }?.start
        let goalAt = ShiftProjection.goalReachedAt(shift, among: shifts, rules: rules, now: now, calendar: calendar)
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
        // Записана смена позже — с её начала эта не считается: таймер на плашке встаёт там же.
        if let stoppedAt = status.stoppedAt {
            return ShiftActivityAttributes.ContentState(
                displayStart: displayStart, pausedAt: pausedAt, goalAt: goalAt, goalEarned: nil,
                rateLabel: L("С %@ не считается", Fmt.time(stoppedAt)), nextRateText: nil, rateColor: nil,
                countedUntil: stoppedAt)
        }
        return ShiftActivityAttributes.ContentState(
            displayStart: displayStart, pausedAt: pausedAt, goalAt: goalAt, goalEarned: goalEarned,
            rateLabel: L("%@ · %@/ч", Fmt.percent(percent, night: night),
                         Fmt.rate(rules.hourlyRate * (percent + (night ?? 0)) / 100)),
            nextRateText: next,
            rateColor: PayColors.hex(status.current ?? .base))
    }

    /// Сколько «Точно закончить?» на плашке ждёт второго нажатия: iOS обновляет плашку не сразу (бывает, через
    /// несколько секунд), и человеку нужно время увидеть вопрос и нажать ещё раз.
    static let endConfirmWindow: TimeInterval = 30

    /// Неизменные данные плашки: язык, валюта, пояс страны и название работы. Они не обновляются на живой плашке —
    /// если поменялись, нужна новая.
    static func attributes(for data: AppData, timeZone: TimeZone) -> ShiftActivityAttributes {
        ShiftActivityAttributes(jobName: data.job.displayName, currencyCode: data.settings.currencyCode,
                                language: data.settings.language.rawValue, timeZone: timeZone.identifier)
    }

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
