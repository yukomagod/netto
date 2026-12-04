import Foundation

/// Ставка, которая начнётся в `at`, если работать без перерыва.
public struct RateChange: Equatable, Sendable {
    public var at: Date
    public var category: PayCategory
    /// С этого момента к ставке идёт ночная надбавка (`JobRules.nightPremiumPercent`, 22:00–06:00).
    public var nightPremium: Bool

    public init(at: Date, category: PayCategory, nightPremium: Bool = false) {
        self.at = at
        self.category = category
        self.nightPremium = nightPremium
    }
}

/// Смена в контексте своего дня и недели — так, как её посчитает зарплата за месяц.
public struct ShiftStatus: Equatable, Sendable {
    /// Оплачиваемые минуты этой смены по категориям (с недельными переработками).
    public var minutes: [PayCategory: Int]
    /// Сумма этой смены по категориям; вместе дают `earned`.
    public var amounts: [PayCategory: Decimal]
    /// Заработано по полным минутам, без проезда.
    public var earned: Decimal
    /// Для счётчика: с долей идущей минуты (каждую секунду) или ровно `earned`.
    public var live: Decimal
    /// Категория идущей минуты (обычные, переработка, выходной); nil — перерыв или смена закрыта.
    /// Ночная надбавка сюда не попадает — она в `nightPremium`.
    public var current: PayCategory?
    /// Следующая смена ставки, если работать без перерыва (в пределах суток).
    public var nextChange: RateChange?
    /// День смены считается ночным.
    public var isNight: Bool
    /// Ночная надбавка идущей минуты в процентах (Украина: 20) — сверх ставки `current`; nil — сейчас её нет.
    public var nightPremium: Decimal?
    /// Идущая смена дошла до начала записанной позже: с этого времени она не считается (его считает та смена).
    public var stoppedAt: Date? = nil
}

/// Прогноз по смене: сколько заработано, какая ставка сейчас и когда будет достигнута цель дня.
public enum ShiftProjection {
    /// Заработано за одну смену к `now`, без других смен и проезда.
    public static func earned(_ shift: Shift, rules: JobRules, now: Date, calendar: IsraelCalendar) -> Decimal {
        status(shift, among: [shift], rules: rules, now: now, calendar: calendar).earned
    }

    /// Заработано за смену с учётом других смен того же дня и недели — как в расчёте месяца. Без проезда.
    public static func earned(_ shift: Shift, among shifts: [Shift], rules: JobRules, now: Date,
                              calendar: IsraelCalendar) -> Decimal {
        status(shift, among: shifts, rules: rules, now: now, calendar: calendar).earned
    }

    /// «Заработано» для экрана. Каждую секунду — с долей идущей минуты по её ставке
    /// (на границе минуты совпадает с `earned`); по минутам — ровно `earned`.
    /// На перерыве и у закрытой смены не растёт.
    public static func earnedLive(_ shift: Shift, among shifts: [Shift] = [], rules: JobRules, now: Date,
                                  calendar: IsraelCalendar, display: EarningsDisplay) -> Decimal {
        status(shift, among: shifts, rules: rules, now: now, calendar: calendar, display: display).live
    }

    /// Всё о смене к `now`: минуты и суммы по ставкам, ставка идущей минуты, следующая смена ставки.
    /// Смена считается вместе с более ранними сменами той же недели: от них зависят переработки.
    public static func status(_ shift: Shift, among shifts: [Shift], rules: JobRules, now: Date,
                              calendar: IsraelCalendar, display: EarningsDisplay = .perMinute) -> ShiftStatus {
        // Позже записана другая смена — идущая считается только до её начала, как в месяце и как её закончит «Закончить».
        let limit = shift.end == nil ? shift.clippedEnd(.distantFuture, among: shifts) : .distantFuture
        if limit < now {
            var stopped = status(shift, among: shifts, rules: rules, now: limit, calendar: calendar, display: display)
            stopped.current = nil
            stopped.nextChange = nil
            stopped.nightPremium = nil
            stopped.live = stopped.earned
            stopped.stoppedAt = limit
            return stopped
        }
        let before = context(of: shift, among: shifts, calendar: calendar)
        let beforeTotals = totals(DaySplitter.split(before, rules: rules, now: now, calendar: calendar),
                                  rules: rules, calendar: calendar)
        let withSplit = DaySplitter.split(before + [shift], rules: rules, now: now, calendar: calendar)
        let withTotals = totals(withSplit, rules: rules, calendar: calendar)
        let minutes = difference(withTotals, beforeTotals)
        let amounts = amountDifference(withTotals, beforeTotals, rules: rules)
        let earned = amounts.values.reduce(Decimal(0), +)
        let daySplit = withSplit.first { $0.day == calendar.workDay(of: shift.start) }
        let isNight = daySplit?.isNight ?? false

        let elapsed = now.timeIntervalSince(shift.start)
        guard shift.end == nil, elapsed > 0 else {
            return ShiftStatus(minutes: minutes, amounts: amounts, earned: earned, live: earned,
                               current: nil, nextChange: nil, isNight: isNight, nightPremium: nil)
        }
        let minuteStart = shift.start.addingTimeInterval((elapsed / 60).rounded(.down) * 60)
        let nextTotals = totals(DaySplitter.split(before + [shift], rules: rules, now: minuteStart.addingTimeInterval(60),
                                                  calendar: calendar),
                                rules: rules, calendar: calendar)
        // Идущая минута добавляет одну минуту в свою категорию; ночная надбавка идёт отдельно, поверх неё.
        let step = difference(nextTotals, withTotals)
        let current = step.filter { $0.key != .nightBonus && $0.key != .hashlama && $0.value > 0 }
            .max { $0.value < $1.value }?.key
        let nightPremium = current != nil && (step[.nightBonus] ?? 0) > 0 ? rules.nightPremiumPercent : nil
        var live = earned
        if display == .perSecond, current != nil {
            let nextEarned = amountDifference(nextTotals, beforeTotals, rules: rules).values.reduce(Decimal(0), +)
            let fraction = Decimal(now.timeIntervalSince(minuteStart) / 60)
            live = Money.round2(earned + (nextEarned - earned) * fraction)
        }
        var nextChange: RateChange?
        if current != nil {
            // Ночные минуты дня до сих пор: с 2 ч с 22:00 до 06:00 день станет ночной сменой и норма — 7 ч.
            let workDay = calendar.workDay(of: shift.start)
            let dayPaid = (before + [shift]).filter { calendar.workDay(of: $0.start) == workDay }
                .flatMap { PaidMinutes.minuteStarts(of: $0, now: now) }
            let nightSoFar = rules.nightRule ? NightRule.nightMinutes(dayPaid, calendar: calendar) : 0
            nextChange = scanRateChange(from: minuteStart, day: daySplit, week: withSplit, rules: rules,
                                        nightMinutes: nightSoFar, calendar: calendar)
            if let change = nextChange, change.at >= limit { nextChange = nil }
        }
        return ShiftStatus(minutes: minutes, amounts: amounts, earned: earned, live: live,
                           current: current, nextChange: nextChange, isNight: isNight, nightPremium: nightPremium)
    }

    /// Момент достижения цели дня (конец минуты, на которой цель набрана). nil — не набирается за 24 ч.
    /// Цель в деньгах считается по ставкам дня: если раньше в тот же рабочий день была смена (`among`), минуты этой
    /// идут дальше по уровням переработки и ночной норме, а не с нуля.
    public static func goalReachedAt(_ shift: Shift, among shifts: [Shift] = [], rules: JobRules, now: Date,
                                     calendar: IsraelCalendar) -> Date? {
        // Дальше начала записанной позже смены идущая не считается: не набранное до него уже не наберётся.
        let limit = shift.end == nil ? shift.clippedEnd(.distantFuture, among: shifts) : .distantFuture
        let paid = PaidMinutes.minuteStarts(of: shift, now: min(now, limit))
        switch rules.dailyGoal {
        case let .hours(target):
            guard target > 0 else { return shift.start }
            if paid.count >= target {
                return paid[target - 1].addingTimeInterval(60)
            }
            let reached = now.addingTimeInterval(Double(target - paid.count) * 60)
            return now < limit && reached <= limit ? reached : nil
        case let .money(target):
            var rest = RestLookup(rules: rules, calendar: calendar)
            let workDay = calendar.workDay(of: shift.start)
            let earlier = shifts
                .filter { $0.id != shift.id && $0.start < shift.start && calendar.workDay(of: $0.start) == workDay }
                .flatMap { PaidMinutes.minuteStarts(of: $0, now: now) }
            var nightMinutes = earlier.filter { NightRule.isNightMinute($0, calendar: calendar) }.count
            var sum = Decimal(0)
            let premium = rules.nightPremiumPercent ?? 0
            func thresholds() -> OvertimeThresholds {
                OvertimeThresholds(rules: rules, night: rules.nightRule && nightMinutes >= 120)
            }
            func add(_ minute: Date, ordinal: Int) -> Bool {
                let night = NightRule.isNightMinute(minute, calendar: calendar)
                if night { nightMinutes += 1 }
                let category = DaySplitter.category(tier: thresholds().tier(ordinal: ordinal), isRest: rest.isRest(minute))
                if let percent = DaySplitter.percent(category, rules: rules) {
                    sum += Money.rawPerMinute(rate: rules.hourlyRate, percent: percent)
                }
                // Ночная надбавка (Украина: +20% с 22:00 до 06:00) — сверх ставки минуты.
                if night && premium > 0 {
                    sum += Money.rawPerMinute(rate: rules.hourlyRate, percent: premium)
                }
                return sum >= target
            }
            var ordinal = earlier.count
            for minute in paid {
                ordinal += 1
                if add(minute, ordinal: ordinal) { return minute.addingTimeInterval(60) }
            }
            let startMinute = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
            for step in 0..<(24 * 60) {
                let minute = startMinute.addingTimeInterval(Double(step) * 60)
                guard minute < limit else { return nil }
                ordinal += 1
                if add(minute, ordinal: ordinal) { return minute.addingTimeInterval(60) }
            }
            return nil
        }
    }

    // MARK: - Контекст недели

    /// Смены той же недели (вс–сб), начавшиеся раньше этой: от них зависят её ставки.
    static func context(of shift: Shift, among shifts: [Shift], calendar: IsraelCalendar) -> [Shift] {
        let earliest = shift.start.addingTimeInterval(-8 * 86_400)
        let week = calendar.weekStart(of: shift.start)
        return shifts.filter {
            $0.id != shift.id && $0.start < shift.start && $0.start > earliest
                && calendar.weekStart(of: $0.start) == week
        }
    }

    /// Минуты по категориям для набора дней — с недельными переработками, как в расчёте месяца.
    static func totals(_ days: [DaySplit], rules: JobRules, calendar: IsraelCalendar) -> [PayCategory: Int] {
        var result: [PayCategory: Int] = [:]
        for day in WeeklyOvertime.apply(days, rules: rules, calendar: calendar) {
            for (category, count) in day.minutes {
                result[category, default: 0] += count
            }
        }
        return result
    }

    static func difference(_ a: [PayCategory: Int], _ b: [PayCategory: Int]) -> [PayCategory: Int] {
        var result = a
        for (category, count) in b {
            result[category, default: 0] -= count
        }
        return result.filter { $0.value != 0 }
    }

    /// Сколько добавляет смена в каждой категории: сумма месяца с ней минус без неё.
    static func amountDifference(_ a: [PayCategory: Int], _ b: [PayCategory: Int], rules: JobRules) -> [PayCategory: Decimal] {
        var result: [PayCategory: Decimal] = [:]
        for category in Set(a.keys).union(b.keys) {
            guard let percent = DaySplitter.percent(category, rules: rules) else { continue }
            let value = Money.amount(minutes: a[category] ?? 0, rate: rules.hourlyRate, percent: percent)
                - Money.amount(minutes: b[category] ?? 0, rate: rules.hourlyRate, percent: percent)
            if value != 0 {
                result[category] = value
            }
        }
        return result
    }

    /// Первая минута после идущей, где ставка станет другой, если работать без перерыва (до 24 ч вперёд).
    /// При ночной надбавке начало и конец ночных часов (22:00, 06:00) — тоже смена ставки. `nightMinutes` — ночные
    /// минуты дня до идущей: когда их наберётся 2 ч, день станет ночной сменой (норма 7 ч) — с этой минуты пороги
    /// переработки ночные (иначе вечерняя смена ждала бы 150% по дневной норме, а он наступает в полночь).
    static func scanRateChange(from minuteStart: Date, day: DaySplit?, week: [DaySplit], rules: JobRules,
                               nightMinutes: Int = 0, calendar: IsraelCalendar) -> RateChange? {
        let dayPaid = (day?.minutes ?? [:]).filter { $0.key != .hashlama && $0.key != .nightBonus }.values.reduce(0, +)
        let norm = rules.weeklyNormMinutes ?? WeeklyOvertime.weeklyNormMinutes
        var isNightDay = day?.isNight ?? false
        var thresholds = OvertimeThresholds(rules: rules, night: isNightDay)
        let watchNightRule = rules.nightRule && !isNightDay
        var nightCount = nightMinutes
        let firstBlock = WeeklyOvertime.firstBlock(rules)
        let premium = (rules.nightPremiumPercent ?? 0) > 0
        var weekBase = week.reduce(0) { $0 + ($1.minutes[.base] ?? 0) }
        var rest = RestLookup(rules: rules, calendar: calendar)
        // 22:00 и 06:00 — целые часы, поэтому признак ночи считается раз на час (как в NightRule).
        var lastHour = Int.min
        var nightHour = false
        var reference: (category: PayCategory, night: Bool)?
        for step in 0...(24 * 60) {
            let minute = minuteStart.addingTimeInterval(Double(step) * 60)
            if premium || watchNightRule {
                let hour = Int((minute.timeIntervalSinceReferenceDate / 3600).rounded(.down))
                if hour != lastHour {
                    lastHour = hour
                    nightHour = NightRule.isNightMinute(minute, calendar: calendar)
                }
            }
            if watchNightRule && !isNightDay && nightHour {
                nightCount += 1
                if nightCount >= 120 {
                    isNightDay = true
                    thresholds = OvertimeThresholds(rules: rules, night: true)
                }
            }
            var category = DaySplitter.category(tier: thresholds.tier(ordinal: dayPaid + 1 + step),
                                                isRest: rest.isRest(minute))
            if category == .base {
                weekBase += 1
                let excess = weekBase - norm
                if rules.weeklyOvertime && excess > 0 {
                    category = excess <= firstBlock ? .ot125 : .ot150
                }
            }
            let night = premium && nightHour
            guard let current = reference else {
                reference = (category, night)
                continue
            }
            if category != current.category || night != current.night {
                return RateChange(at: minute, category: category, nightPremium: night)
            }
        }
        return nil
    }
}
