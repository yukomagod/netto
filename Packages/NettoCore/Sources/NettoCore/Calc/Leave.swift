import Foundation

/// Отпуск, больничные, хавраа и праздничные на сегодня — по правилам Израиля (`LeaveRules`).
public struct LeaveSummary: Equatable, Sendable {
    public struct Vacation: Equatable, Sendable {
        /// Календарный год работы (год начала — первый).
        public var seniority: Int
        /// Положено за полный год по стажу.
        public var yearDays: Int
        /// Набрано в этом году пока, с точностью до 0,1.
        public var accruedThisYear: Decimal
        public var takenThisYear: Int
        /// Набрано за этот и два прошлых года (дни переносятся до 2 лет) минус взятое за них, не меньше 0.
        public var balance: Decimal
        /// Остаток по дневной ставке.
        public var balanceValue: Decimal
    }

    public struct Sick: Equatable, Sendable {
        /// Накоплено с начала работы.
        public var accrued: Decimal
        public var taken: Int
        /// Остаток (не больше 90).
        public var balance: Decimal
    }

    public struct Havraa: Equatable, Sendable {
        /// Отработан первый год — хавраа положена.
        public var eligible: Bool
        public var eligibleFrom: Date
        /// Дни за текущий год стажа (до года работы — за первый).
        public var days: Int
        /// Доля ставки: средние часы в месяц за 12 месяцев ÷ 182, не больше 1.
        public var fraction: Decimal
        /// Ставка дня года.
        public var rate: Decimal
        public var amount: Decimal
    }

    public enum HolidayReason: String, Equatable, Sendable {
        case shabbat, friday, tooEarly
    }

    public struct Holiday: Equatable, Sendable {
        public var date: Date
        /// Почему не оплачивается; nil — оплачивается.
        public var reason: HolidayReason?
        public var paid: Bool { reason == nil }
    }

    public var employmentStart: Date
    /// Дневная ставка для отпуска, больничных и праздничных.
    public var dailyValue: Decimal
    public var vacation: Vacation
    public var sick: Sick
    public var havraa: Havraa
    /// С какого дня положены праздничные (3 месяца работы).
    public var holidayPayFrom: Date
    /// Праздники этого года.
    public var holidays: [Holiday]
}

public enum LeaveCalculator {
    // MARK: - На сегодня

    /// nil — не Израиль или не вписана дата начала работы.
    public static func summary(data: AppData, now: Date, calendar: IsraelCalendar = .shared) -> LeaveSummary? {
        guard data.job.jurisdiction == .israel, let start = data.job.employmentStart else { return nil }
        let current = calendar.yearMonth(now)
        let daily = dailyValue(before: current, data: data, now: now, calendar: calendar)
        let vacation = vacationSummary(start: start, data: data, now: now, daily: daily, calendar: calendar)
        let sick = sickBalance(before: current.adding(months: 1), start: start, data: data, calendar: calendar)
        return LeaveSummary(
            employmentStart: start, dailyValue: daily, vacation: vacation,
            sick: LeaveSummary.Sick(accrued: Money.round2(sick.accrued), taken: sick.taken, balance: Money.round2(sick.balance)),
            havraa: havraa(start: start, data: data, now: now, calendar: calendar),
            holidayPayFrom: holidayPayStart(start, calendar: calendar),
            holidays: holidays(year: current.year, start: start, calendar: calendar))
    }

    // MARK: - Дневная ставка

    /// Обычная оплата (часы по 100%, без переработок и проезда) за 3 полных месяца до `month` ÷ отработанные в них дни.
    /// Нет смен — по сменам самого месяца; совсем нет — 8:36 × ставка.
    public static func dailyValue(before month: YearMonth, data: AppData, now: Date,
                                  calendar: IsraelCalendar = .shared) -> Decimal {
        let window = calendar.monthRange(month.adding(months: -3)).lowerBound..<calendar.monthRange(month).lowerBound
        var work = regularWork(in: window, data: data, now: now, calendar: calendar)
        if work.days == 0 {
            work = regularWork(in: calendar.monthRange(month), data: data, now: now, calendar: calendar)
        }
        guard work.days > 0 else {
            return Money.amount(minutes: LeaveRules.defaultDayMinutes, rate: data.job.hourlyRate, percent: 100)
        }
        return Money.round2(Decimal(work.minutes) * data.job.hourlyRate / (Decimal(work.days) * 60))
    }

    /// Минуты по 100% (обычные, шабат без надбавки, השלמה) и дни с работой в промежутке.
    static func regularWork(in range: Range<Date>, data: AppData, now: Date,
                            calendar: IsraelCalendar) -> (minutes: Int, days: Int) {
        let shifts = data.shifts.filter { range.contains($0.start) }
        guard !shifts.isEmpty else { return (0, 0) }
        var minutes = 0
        var days = 0
        for day in DaySplitter.split(shifts, rules: data.job, now: now, calendar: calendar) where range.contains(day.day) {
            minutes += (day.minutes[.base] ?? 0) + (day.minutes[.rest150] ?? 0) + (day.minutes[.hashlama] ?? 0)
            let paid = day.minutes.filter { $0.key != .hashlama && $0.key != .nightBonus }.values.reduce(0, +)
            if paid > 0 { days += 1 }
        }
        return (minutes, days)
    }

    /// Отработанные дни: дни со сменами плюс отмеченные отпуск и больничный.
    static func workedDays(in range: Range<Date>, data: AppData, calendar: IsraelCalendar) -> Int {
        var days = Set<Date>()
        for shift in data.shifts where range.contains(shift.start) && (shift.end.map { $0 > shift.start } ?? true) {
            days.insert(calendar.workDay(of: shift.start))
        }
        for absence in data.absences where range.contains(absence.day) {
            days.insert(calendar.workDay(of: absence.day))
        }
        return days.count
    }

    // MARK: - Отпуск

    static func vacationSummary(start: Date, data: AppData, now: Date, daily: Decimal,
                                calendar: IsraelCalendar) -> LeaveSummary.Vacation {
        let startYear = calendar.yearMonth(start).year
        let year = calendar.yearMonth(now).year
        let seniority = max(1, year - startYear + 1)
        var accrued: Decimal = 0
        var taken = 0
        if startYear <= year {
            for past in max(startYear, year - 2)...year {
                accrued += vacationAccrued(year: past, start: start, data: data, now: now, calendar: calendar)
                taken += absences(.vacation, in: yearRange(past, calendar: calendar), data: data)
            }
        }
        let balance = max(0, accrued - Decimal(taken))
        return LeaveSummary.Vacation(
            seniority: seniority,
            yearDays: LeaveRules.vacationDays(seniority: seniority, order1990: data.job.vacationOrder1990 ?? false),
            accruedThisYear: vacationAccrued(year: year, start: start, data: data, now: now, calendar: calendar),
            takenThisYear: absences(.vacation, in: yearRange(year, calendar: calendar), data: data),
            balance: balance, balanceValue: Money.round2(balance * daily))
    }

    /// Дни отпуска за календарный год: по стажу × min(1, отработанные ÷ 200 или ÷ 240 за часть года).
    /// Закончившийся год — дробь отбрасывается; идущий — с точностью до 0,1.
    static func vacationAccrued(year: Int, start: Date, data: AppData, now: Date, calendar: IsraelCalendar) -> Decimal {
        let startYear = calendar.yearMonth(start).year
        guard year >= startYear else { return 0 }
        let range = yearRange(year, calendar: calendar)
        let from = max(range.lowerBound, calendar.workDay(of: start))
        let upTo = min(range.upperBound, now)
        guard upTo > from else { return 0 }
        let worked = Decimal(workedDays(in: from..<upTo, data: data, calendar: calendar))
        let entitlement = Decimal(LeaveRules.vacationDays(seniority: year - startYear + 1,
                                                          order1990: data.job.vacationOrder1990 ?? false))
        let full = Decimal(LeaveRules.vacationFullYearDays(wholeYear: start <= range.lowerBound))
        // Сначала умножить, потом делить: 12 × (100 ÷ 240) — это 4,999…, и округление вниз дало бы 4,9 вместо 5.
        let accrued = worked >= full ? entitlement : entitlement * worked / full
        return rounded(accrued, places: year < calendar.yearMonth(now).year ? 0 : 1)
    }

    // MARK: - Больничные

    /// Больничные до начала месяца `month`: накоплено с начала работы, взято дней и остаток (до 90).
    static func sickBalance(before month: YearMonth, start: Date, data: AppData,
                            calendar: IsraelCalendar) -> (accrued: Decimal, taken: Int, balance: Decimal) {
        var accrued: Decimal = 0
        var balance: Decimal = 0
        var taken = 0
        var current = calendar.yearMonth(start)
        let first = calendar.workDay(of: start)
        while current < month {
            let range = calendar.monthRange(current)
            let worked = Decimal(workedDays(in: max(range.lowerBound, first)..<range.upperBound, data: data, calendar: calendar))
            let accrual = worked >= LeaveRules.workDaysPerFullMonth ? LeaveRules.sickDaysPerFullMonth
                : LeaveRules.sickDaysPerFullMonth * worked / LeaveRules.workDaysPerFullMonth
            accrued += accrual
            balance = min(LeaveRules.sickMaxBalance, balance + accrual)
            let sick = absences(.sick, in: range, data: data)
            taken += sick
            balance = max(0, balance - Decimal(sick))
            current = current.adding(months: 1)
        }
        return (accrued, taken, balance)
    }

    /// Дни болезни месяца (до `now`) и сколько из них к оплате в днях: 1-й день болезни — 0, 2-й и 3-й — половина,
    /// дальше — полный; суббота, пятница и праздники болезнь не прерывают и в счёт не идут. Без остатка — без оплаты.
    static func sickPaidDays(_ month: YearMonth, start: Date, data: AppData, now: Date,
                             calendar: IsraelCalendar) -> (days: Int, paid: Decimal) {
        let range = calendar.monthRange(month)
        let all = Set(data.absences.filter { $0.kind == .sick }.map { calendar.workDay(of: $0.day) })
        let days = all.filter { range.contains($0) && $0 <= now }.sorted()
        guard !days.isEmpty else { return (0, 0) }
        var available = sickBalance(before: month, start: start, data: data, calendar: calendar).balance
        var paid: Decimal = 0
        for day in days {
            var ordinal = 1
            var previous = previousWorkDay(day, calendar: calendar)
            while ordinal < 4, all.contains(previous) {
                ordinal += 1
                previous = previousWorkDay(previous, calendar: calendar)
            }
            guard available >= 1 else { continue }
            available -= 1
            paid += LeaveRules.sickPayPercent(dayOfIllness: ordinal) / 100
        }
        return (days.count, paid)
    }

    /// Предыдущий рабочий день: без пятниц, суббот и праздников.
    static func previousWorkDay(_ day: Date, calendar: IsraelCalendar) -> Date {
        var date = calendar.calendar.date(byAdding: .day, value: -1, to: day) ?? day.addingTimeInterval(-86_400)
        while isDayOff(date, calendar: calendar) {
            date = calendar.calendar.date(byAdding: .day, value: -1, to: date) ?? date.addingTimeInterval(-86_400)
        }
        return date
    }

    /// Пятница, суббота или праздник — не рабочий день пятидневки.
    public static func isDayOff(_ day: Date, calendar: IsraelCalendar) -> Bool {
        let weekday = calendar.weekday(day)
        return weekday == 6 || weekday == 7 || Holidays.allKeys.contains(calendar.dayKey(day))
    }

    /// Рабочие дни промежутка (оба конца включительно) для отметки отпуска или больничного: без пятниц, суббот и
    /// праздников; не больше года.
    public static func markableDays(from: Date, to: Date, calendar: IsraelCalendar = .shared) -> [Date] {
        var day = calendar.workDay(of: min(from, to))
        let last = calendar.workDay(of: max(from, to))
        var result: [Date] = []
        while day <= last && result.count < 366 {
            if !isDayOff(day, calendar: calendar) { result.append(day) }
            guard let next = calendar.calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }

    // MARK: - Хавраа

    static func havraa(start: Date, data: AppData, now: Date, calendar: IsraelCalendar) -> LeaveSummary.Havraa {
        let first = calendar.workDay(of: start)
        let eligibleFrom = calendar.calendar.date(byAdding: .year, value: 1, to: first) ?? first
        let eligible = now >= eligibleFrom
        let completed = calendar.calendar.dateComponents([.year], from: first, to: now).year ?? 0
        let days = LeaveRules.havraaDays(seniority: eligible ? completed + 1 : 1)
        // Доля ставки — по часам за 12 полных месяцев до этого (только месяцы работы).
        let current = calendar.yearMonth(now)
        var minutes = 0
        var months = 0
        for back in 1...12 {
            let range = calendar.monthRange(current.adding(months: -back))
            guard range.upperBound > first else { continue }
            months += 1
            minutes += data.shifts.filter { range.contains($0.start) }
                .reduce(0) { $0 + PaidMinutes.minuteStarts(of: $1, now: now).count }
        }
        let fraction: Decimal = months == 0 ? 1
            : min(1, Money.round2(Decimal(minutes) / (60 * Decimal(months) * LeaveRules.havraaFullMonthHours)))
        let rate = LawParams.params(for: current.year).params.havraaDaily
        return LeaveSummary.Havraa(eligible: eligible, eligibleFrom: eligibleFrom, days: days, fraction: fraction,
                                   rate: rate, amount: Money.round2(Decimal(days) * rate * fraction))
    }

    // MARK: - Праздничные

    static func holidayPayStart(_ start: Date, calendar: IsraelCalendar) -> Date {
        let first = calendar.workDay(of: start)
        return calendar.calendar.date(byAdding: .month, value: LeaveRules.holidayPayAfterMonths, to: first) ?? first
    }

    /// Праздники года: в субботу и пятницу (работа вс–чт) не оплачиваются; до 3 месяцев работы — тоже.
    static func holidays(year: Int, start: Date, calendar: IsraelCalendar) -> [LeaveSummary.Holiday] {
        guard let days = Holidays.restDays(year: year) else { return [] }
        let from = holidayPayStart(start, calendar: calendar)
        return days.compactMap { parts -> LeaveSummary.Holiday? in
            guard let month = parts.month, let day = parts.day else { return nil }
            let date = calendar.date(year, month, day)
            let weekday = calendar.weekday(date)
            let reason: LeaveSummary.HolidayReason? = weekday == 7 ? .shabbat
                : weekday == 6 ? .friday
                : date < from ? .tooEarly : nil
            return LeaveSummary.Holiday(date: date, reason: reason)
        }
    }

    // MARK: - Строки месяца

    /// «Отпуск», «Больничный», «Праздничные» — по дневной ставке; только прошедшие дни (до `now`).
    /// Праздничные — только в месяцы, когда работал (иначе праздники приходили бы и без работы).
    public static func monthLines(_ month: YearMonth, data: AppData, now: Date,
                                  calendar: IsraelCalendar = .shared) -> [PayLine] {
        guard data.job.jurisdiction == .israel else { return [] }
        let range = calendar.monthRange(month)
        let vacationDays = data.absences.filter { $0.kind == .vacation && range.contains($0.day) && $0.day <= now }.count
        let hasSick = data.absences.contains { $0.kind == .sick && range.contains($0.day) && $0.day <= now }
        let start = data.job.employmentStart ?? data.shifts.map(\.start).min()
        let holidays = start.map { start in
            Self.holidays(year: month.year, start: start, calendar: calendar)
                .filter { $0.paid && range.contains($0.date) && $0.date <= now }
        } ?? []
        let worked = !holidays.isEmpty && workedDays(in: range, data: data, calendar: calendar) > 0
        guard vacationDays > 0 || hasSick || worked else { return [] }

        let value = dailyValue(before: month, data: data, now: now, calendar: calendar)
        let valueText = Format.number(value)
        var lines: [PayLine] = []
        if vacationDays > 0 {
            lines.append(PayLine(
                id: "vacation", category: .vacation, minutes: nil, rate: value, percent: nil,
                amount: Money.round2(value * Decimal(vacationDays)), title: "Отпуск",
                formula: "\(vacationDays) дн. × \(valueText)", shiftIDs: [], factID: "vacation"))
        }
        if hasSick, let start {
            let sick = sickPaidDays(month, start: start, data: data, now: now, calendar: calendar)
            if sick.paid > 0 {
                lines.append(PayLine(
                    id: "sick", category: .sick, minutes: nil, rate: value, percent: nil,
                    amount: Money.round2(value * sick.paid), title: "Больничный",
                    formula: "\(Format.number(sick.paid)) дн. × \(valueText)", shiftIDs: [], factID: "sick"))
            }
        }
        if worked {
            lines.append(PayLine(
                id: "holidayPay", category: .holidayPay, minutes: nil, rate: value, percent: nil,
                amount: Money.round2(value * Decimal(holidays.count)), title: "Праздничные",
                formula: "\(holidays.count) дн. × \(valueText)", shiftIDs: [], factID: "holidays"))
        }
        return lines
    }

    // MARK: - Помощники

    static func absences(_ kind: AbsenceKind, in range: Range<Date>, data: AppData) -> Int {
        data.absences.filter { $0.kind == kind && range.contains($0.day) }.count
    }

    static func yearRange(_ year: Int, calendar: IsraelCalendar) -> Range<Date> {
        calendar.date(year, 1, 1)..<calendar.date(year + 1, 1, 1)
    }

    static func rounded(_ value: Decimal, places: Int) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, places, .down)
        return result
    }
}
