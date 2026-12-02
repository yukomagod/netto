import Foundation

/// Прогноз по текущей смене: сколько заработано и когда будет достигнута цель дня.
public enum ShiftProjection {
    /// Заработано за смену к `now`, без проезда.
    public static func earned(_ shift: Shift, rules: JobRules, now: Date, calendar: IsraelCalendar) -> Decimal {
        let days = DaySplitter.split([shift], rules: rules, now: now, calendar: calendar)
        var total = Decimal(0)
        for day in days {
            for (category, minutes) in day.minutes {
                guard let percent = DaySplitter.percent(category, rules: rules) else { continue }
                total += Money.amount(minutes: minutes, rate: rules.hourlyRate, percent: percent)
            }
        }
        return total
    }

    /// «Заработано» для экрана. Каждую секунду — с долей идущей минуты по её ставке
    /// (на границе минуты совпадает с `earned`); по минутам — ровно `earned`.
    /// На перерыве и у закрытой смены не растёт.
    public static func earnedLive(_ shift: Shift, rules: JobRules, now: Date, calendar: IsraelCalendar,
                                  display: EarningsDisplay) -> Decimal {
        let exact = earned(shift, rules: rules, now: now, calendar: calendar)
        let elapsed = now.timeIntervalSince(shift.start)
        guard display == .perSecond, shift.end == nil, elapsed > 0 else { return exact }
        let minuteStart = shift.start.addingTimeInterval((elapsed / 60).rounded(.down) * 60)
        let next = earned(shift, rules: rules, now: minuteStart.addingTimeInterval(60), calendar: calendar)
        let fraction = Decimal(now.timeIntervalSince(minuteStart) / 60)
        return Money.round2(exact + (next - exact) * fraction)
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
            var nightMinutes = 0
            var sum = Decimal(0)
            func thresholds() -> OvertimeThresholds {
                OvertimeThresholds(rules: rules, night: rules.nightRule && nightMinutes >= 120)
            }
            func add(_ minute: Date, ordinal: Int) -> Bool {
                let m = calendar.minuteOfDay(minute)
                if m >= 22 * 60 || m < 6 * 60 { nightMinutes += 1 }
                let category = DaySplitter.category(tier: thresholds().tier(ordinal: ordinal), isRest: rest.isRest(minute))
                if let percent = DaySplitter.percent(category, rules: rules) {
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

}
