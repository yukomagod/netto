import Foundation

/// Прогноз по текущей смене: сколько заработано и когда будет достигнута цель дня.
public enum ShiftProjection {
    /// Заработано за смену к `now`, без проезда.
    public static func earned(_ shift: Shift, rules: JobRules, now: Date, calendar: IsraelCalendar) -> Decimal {
        let days = DaySplitter.split([shift], rules: rules, now: now, calendar: calendar)
        var total = Decimal(0)
        for day in days {
            for (category, minutes) in day.minutes {
                guard let percent = percent(category, rules.percents) else { continue }
                total += Money.amount(minutes: minutes, rate: rules.hourlyRate, percent: percent)
            }
        }
        return total
    }

    /// Момент достижения цели дня (конец минуты, на которой цель набрана). nil — не набирается за 24 ч.
    public static func goalReachedAt(_ shift: Shift, rules: JobRules, now: Date, calendar: IsraelCalendar) -> Date? {
        let paid = PaidMinutes.minuteStarts(of: shift, now: now)
        switch rules.dailyGoal {
        case let .hours(target):
            guard target > 0 else { return shift.start }
            if paid.count >= target {
                return paid[target - 1].addingTimeInterval(60)
            }
            return now.addingTimeInterval(Double(target - paid.count) * 60)
        case let .money(target):
            let rest = RestWindows(rule: rules.restWindow, holidaysAsRest: rules.holidaysAsRest, calendar: calendar)
            let day = calendar.workDay(of: shift.start)
            var nightMinutes = 0
            var sum = Decimal(0)
            func norm() -> Int {
                DaySplitter.normMinutes(day: day, night: rules.nightRule && nightMinutes >= 120, rules: rules, calendar: calendar)
            }
            func add(_ minute: Date, ordinal: Int) -> Bool {
                let m = calendar.minuteOfDay(minute)
                if m >= 22 * 60 || m < 6 * 60 { nightMinutes += 1 }
                let category = DaySplitter.category(ordinal: ordinal, norm: norm(), rules: rules, isRest: rest.isRest(minute))
                if let percent = percent(category, rules.percents) {
                    sum += Money.rawPerMinute(rate: rules.hourlyRate, percent: percent)
                }
                return sum >= target
            }
            var ordinal = 0
            for minute in paid {
                ordinal += 1
                if add(minute, ordinal: ordinal) { return minute.addingTimeInterval(60) }
            }
            let startMinute = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
            for step in 0..<(24 * 60) {
                let minute = startMinute.addingTimeInterval(Double(step) * 60)
                ordinal += 1
                if add(minute, ordinal: ordinal) { return minute.addingTimeInterval(60) }
            }
            return nil
        }
    }

    static func percent(_ category: PayCategory, _ p: OvertimePercents) -> Decimal? {
        switch category {
        case .base, .hashlama: return p.base
        case .ot125: return p.ot1
        case .ot150: return p.ot2
        case .rest150: return p.rest
        case .rest175: return p.restOt1
        case .rest200: return p.restOt2
        case .travel, .extra: return nil
        }
    }
}
