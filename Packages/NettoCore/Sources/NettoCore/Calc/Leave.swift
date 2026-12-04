import Foundation

/// Отпуск, больничные, хавраа и праздничные на сегодня — по правилам Израиля (`LeaveRules`).
public struct LeaveSummary: Equatable, Sendable {
    public struct Vacation: Equatable, Sendable {
        /// Календарный год работы (год начала — первый).
        public var seniority: Int
        /// Положено за полный год по стажу.
        public var yearDays: Int
        /// Набрано в этом году пока, с точностью до 0,1 (с даты остатков из тлуша, если она в этом году).
        public var accruedThisYear: Decimal
        public var takenThisYear: Int
        /// Остатки из тлуша вписаны на дату в этом году: «набрано» и «взято» — с неё; nil — с 1 января.
        public var countedFrom: Date?
        /// Остаток из тлуша плюс набранное после и минус взятое; без остатков — набрано за этот и два прошлых года
        /// (дни переносятся до 2 лет) минус взятое за них. Не меньше 0.
        public var balance: Decimal
        /// Остаток по дневной ставке.
        public var balanceValue: Decimal
    }

    public struct Sick: Equatable, Sendable {
        /// Накоплено с начала работы (или остаток из тлуша плюс накопленное после).
        public var accrued: Decimal
        public var taken: Int
        /// Остаток (не больше 90).
        public var balance: Decimal
    }

    public struct Havraa: Equatable, Sendable {
        /// Отработан первый год — хавраа положена.
        public var eligible: Bool
        public var eligibleFrom: Date
        /// Идущий год работы (до года работы — первый).
        public var yearOfWork: Int
        /// Дни за этот год работы.
        public var days: Int
        /// Доля ставки: средние часы в месяц за 12 месяцев ÷ 182, не больше 1 (см. `havraaFraction`).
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
    /// С какого дня в Netto есть смены или отметки; nil — ничего нет.
    public var dataFrom: Date?
    /// Netto не знает, сколько набралось раньше: остатков из тлуша нет, а данные начинаются больше чем через месяц
    /// после начала работы — остатки отпуска и больничных меньше настоящих.
    public var historyMissing: Bool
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
            holidays: holidays(year: current.year, start: start, calendar: calendar),
            dataFrom: firstRecord(data: data, calendar: calendar),
            historyMissing: historyMissing(data: data, start: start, now: now, calendar: calendar))
    }

    /// Остатки из тлуша на «сейчас»: на начало месяца — остаток отпуска до отпуска этого месяца и остаток больничных.
    /// Вписать их как есть — «Осталось» не меняется; поправить по тлушу — расчёт пойдёт от них.
    public static func openingSuggestion(data: AppData, now: Date, calendar: IsraelCalendar = .shared) -> LeaveOpening {
        let month = calendar.yearMonth(now)
        let monthStart = calendar.monthRange(month).lowerBound
        guard data.job.jurisdiction == .israel, let start = data.job.employmentStart else {
            return LeaveOpening(date: monthStart, vacationDays: 0, sickDays: 0)
        }
        let base = vacationBase(at: monthStart, start: start, data: data, calendar: calendar)
        let accrued = base.days + vacationAccrual(from: base.from, at: monthStart, start: start, data: data, calendar: calendar)
        let paid = vacationPaid(before: month, base: base, start: start, data: data, now: now, calendar: calendar)
        let sick = sickBalance(before: month, start: start, data: data, calendar: calendar).balance
        return LeaveOpening(date: monthStart, vacationDays: Money.round2(max(0, accrued - paid)), sickDays: Money.round2(sick))
    }

    /// Остатков из тлуша нет, а записи в Netto начинаются позже, чем через месяц после начала работы: сколько отпуска
    /// и больничных набрано и взято раньше — неизвестно, поэтому дни отпуска и больничного не урезаются остатком.
    static func historyMissing(data: AppData, start: Date, now: Date, calendar: IsraelCalendar) -> Bool {
        let dataFrom = firstRecord(data: data, calendar: calendar)
        let monthAfterStart = calendar.calendar.date(byAdding: .month, value: 1, to: calendar.workDay(of: start)) ?? start
        return data.job.leaveOpening == nil && (dataFrom ?? now) > monthAfterStart
    }

    /// Остатки из тлуша действуют с начала своего месяца: тлуш даёт остаток на месяц, а не на день.
    static func openingStart(_ opening: LeaveOpening, calendar: IsraelCalendar) -> Date {
        calendar.monthRange(calendar.yearMonth(opening.date)).lowerBound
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

    /// Первый день, с которого в Netto есть смена или отметка отпуска или больничного; nil — нет ничего.
    static func firstRecord(data: AppData, calendar: IsraelCalendar) -> Date? {
        (data.shifts.map(\.start) + data.absences.map(\.day)).min().map { calendar.workDay(of: $0) }
    }

    /// Дни со сменой (с оплаченным временем или идущей).
    static func shiftDays(data: AppData, calendar: IsraelCalendar) -> Set<Date> {
        Set(data.shifts.filter { shift in shift.end.map { $0 > shift.start } ?? true }.map { calendar.workDay(of: $0.start) })
    }

    /// Отмеченные дни отпуска или больничного, по порядку, — без дней со сменой: такой день уже оплачен работой.
    static func absenceDays(_ kind: AbsenceKind, data: AppData, calendar: IsraelCalendar) -> [Date] {
        let worked = shiftDays(data: data, calendar: calendar)
        return Set(data.absences.filter { $0.kind == kind }.map { calendar.workDay(of: $0.day) })
            .subtracting(worked).sorted()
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
        let thisYear = yearRange(year, calendar: calendar)
        let month = calendar.yearMonth(now)
        let monthStart = calendar.monthRange(month).lowerBound
        let base = vacationBase(at: now, start: start, data: data, calendar: calendar)
        let accrued = base.days + vacationAccrual(from: base.from, at: now, start: start, data: data, calendar: calendar)
        let paid = vacationPaid(before: month, base: base, start: start, data: data, now: now, calendar: calendar)
        // С начала этого месяца до конца года — отмеченные дни (и прошедшие, и запланированные) тратят остаток.
        let ahead = Decimal(absenceDays(.vacation, data: data, calendar: calendar)
            .filter { max(base.from, monthStart) <= $0 && $0 < thisYear.upperBound }.count)
        let countedFrom = data.job.leaveOpening.map { openingStart($0, calendar: calendar) }
            .flatMap { thisYear.contains($0) && $0 <= now ? $0 : nil }
        let from = countedFrom ?? thisYear.lowerBound
        let balance = max(0, max(0, accrued - paid) - ahead)
        return LeaveSummary.Vacation(
            seniority: seniority,
            yearDays: LeaveRules.vacationDays(seniority: seniority, order1990: data.job.vacationOrder1990 ?? false),
            accruedThisYear: vacationAccrued(year: year, start: start, data: data, now: now, calendar: calendar,
                                             since: countedFrom),
            takenThisYear: absenceDays(.vacation, data: data, calendar: calendar)
                .filter { from <= $0 && $0 < thisYear.upperBound }.count,
            countedFrom: countedFrom,
            balance: balance, balanceValue: Money.round2(balance * daily))
    }

    /// С чего считается отпуск на момент `date`: с остатков из тлуша (с начала их месяца) или, без них, с начала
    /// позапрошлого года — дни переносятся до 2 лет.
    static func vacationBase(at date: Date, start: Date, data: AppData,
                             calendar: IsraelCalendar) -> (from: Date, days: Decimal) {
        if let opening = data.job.leaveOpening {
            let from = openingStart(opening, calendar: calendar)
            if from <= date { return (from, opening.vacationDays) }
        }
        let first = max(calendar.yearMonth(start).year, calendar.yearMonth(date).year - 2)
        return (yearRange(first, calendar: calendar).lowerBound, 0)
    }

    /// Набрано дней отпуска с `from` к моменту `date` — по календарным годам (закончившийся год — целыми днями).
    static func vacationAccrual(from: Date, at date: Date, start: Date, data: AppData,
                                calendar: IsraelCalendar) -> Decimal {
        let year = calendar.yearMonth(date).year
        let first = max(calendar.yearMonth(start).year, calendar.yearMonth(from).year)
        guard first <= year else { return 0 }
        return (first...year).reduce(Decimal(0)) { total, past in
            total + vacationAccrued(year: past, start: start, data: data, now: date, calendar: calendar, since: from)
        }
    }

    /// Оплаченные дни отпуска с `base` до месяца `month` (не включая): каждый месяц — не больше остатка на его конец.
    /// Дни сверх остатка — отпуск без оплаты: остаток они не тратят.
    static func vacationPaid(before month: YearMonth, base: (from: Date, days: Decimal), start: Date, data: AppData,
                             now: Date, calendar: IsraelCalendar) -> Decimal {
        let days = absenceDays(.vacation, data: data, calendar: calendar).filter { $0 >= base.from && $0 <= now }
        var paid: Decimal = 0
        var current = calendar.yearMonth(base.from)
        while current < month {
            let range = calendar.monthRange(current)
            let marked = Decimal(days.filter { range.contains($0) }.count)
            if marked > 0 {
                let end = min(range.upperBound.addingTimeInterval(-1), now)
                let accrued = base.days + vacationAccrual(from: base.from, at: end, start: start, data: data, calendar: calendar)
                paid += min(marked, max(0, accrued - paid))
            }
            current = current.adding(months: 1)
        }
        return paid
    }

    /// Дни отпуска за календарный год: по стажу × min(1, отработанные ÷ 200 или ÷ 240 за часть года). С `since` — только
    /// набранное после него: всё за год минус набранное до (год уже полный — после `since` не добавляется ничего).
    /// Закончившийся год — дробь отбрасывается; идущий — с точностью до 0,1.
    static func vacationAccrued(year: Int, start: Date, data: AppData, now: Date, calendar: IsraelCalendar,
                                since: Date? = nil) -> Decimal {
        let startYear = calendar.yearMonth(start).year
        guard year >= startYear else { return 0 }
        let range = yearRange(year, calendar: calendar)
        let from = max(range.lowerBound, calendar.workDay(of: start))
        let upTo = min(range.upperBound, now)
        let counted = min(max(since ?? from, from), upTo)
        guard upTo > counted else { return 0 }
        let entitlement = Decimal(LeaveRules.vacationDays(seniority: year - startYear + 1,
                                                          order1990: data.job.vacationOrder1990 ?? false))
        let full = Decimal(LeaveRules.vacationFullYearDays(wholeYear: start <= range.lowerBound))
        let total = min(full, Decimal(workedDays(in: from..<upTo, data: data, calendar: calendar)))
        let before = min(full, Decimal(workedDays(in: from..<counted, data: data, calendar: calendar)))
        // Сначала умножить, потом делить: 12 × (100 ÷ 240) — это 4,999…, и округление вниз дало бы 4,9 вместо 5.
        let accrued = entitlement * (total - before) / full
        return rounded(accrued, places: year < calendar.yearMonth(now).year ? 0 : 1)
    }

    // MARK: - Больничные

    /// Больничные до начала месяца `month`: накоплено, взято дней и остаток (до 90) — с начала работы или, если
    /// вписаны остатки из тлуша на дату не позже начала месяца, с их остатка.
    static func sickBalance(before month: YearMonth, start: Date, data: AppData,
                            calendar: IsraelCalendar) -> (accrued: Decimal, taken: Int, balance: Decimal) {
        var accrued: Decimal = 0
        var balance: Decimal = 0
        var taken = 0
        var first = calendar.workDay(of: start)
        if let opening = data.job.leaveOpening, openingStart(opening, calendar: calendar) <= calendar.monthRange(month).lowerBound {
            first = openingStart(opening, calendar: calendar)
            accrued = opening.sickDays
            balance = min(LeaveRules.sickMaxBalance, opening.sickDays)
        }
        let sickDays = absenceDays(.sick, data: data, calendar: calendar)
        var current = calendar.yearMonth(first)
        while current < month {
            let range = calendar.monthRange(current)
            let from = max(range.lowerBound, first)
            let worked = Decimal(workedDays(in: from..<range.upperBound, data: data, calendar: calendar))
            let accrual = worked >= LeaveRules.workDaysPerFullMonth ? LeaveRules.sickDaysPerFullMonth
                : LeaveRules.sickDaysPerFullMonth * worked / LeaveRules.workDaysPerFullMonth
            accrued += accrual
            balance = min(LeaveRules.sickMaxBalance, balance + accrual)
            let sick = sickDays.filter { from <= $0 && $0 < range.upperBound }.count
            taken += sick
            balance = max(0, balance - Decimal(sick))
            current = current.adding(months: 1)
        }
        return (accrued, taken, balance)
    }

    /// Дни болезни месяца (до `now`) и сколько из них к оплате в днях: 1-й день болезни — 0, 2-й и 3-й — половина,
    /// дальше — полный; суббота, пятница и праздники болезнь не прерывают и в счёт не идут. Каждый день тратит день
    /// остатка; остатка меньше дня — платится его доля, без остатка — ничего.
    static func sickPaidDays(_ month: YearMonth, start: Date, data: AppData, now: Date,
                             calendar: IsraelCalendar) -> (days: Int, paid: Decimal) {
        let range = calendar.monthRange(month)
        let all = Set(absenceDays(.sick, data: data, calendar: calendar))
        let days = all.filter { range.contains($0) && $0 <= now }.sorted()
        guard !days.isEmpty else { return (0, 0) }
        // Остаток неизвестен (нет ни истории, ни остатков из тлуша) — не урезать: платить по правилу дней.
        var available = historyMissing(data: data, start: start, now: now, calendar: calendar)
            ? Decimal(days.count)
            : sickBalance(before: month, start: start, data: data, calendar: calendar).balance
        var paid: Decimal = 0
        for day in days {
            var ordinal = 1
            var previous = previousWorkDay(day, calendar: calendar)
            while ordinal < 4, all.contains(previous) {
                ordinal += 1
                previous = previousWorkDay(previous, calendar: calendar)
            }
            guard available > 0 else { continue }
            let share = min(1, available)
            available -= share
            paid += LeaveRules.sickPayPercent(dayOfIllness: ordinal) * share / 100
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
        let yearOfWork = eligible ? completed + 1 : 1
        let days = LeaveRules.havraaDays(seniority: yearOfWork)
        let fraction = havraaFraction(start: first, data: data, now: now, calendar: calendar)
        let rate = LawParams.params(for: calendar.yearMonth(now).year).params.havraaDaily
        return LeaveSummary.Havraa(eligible: eligible, eligibleFrom: eligibleFrom, yearOfWork: yearOfWork, days: days,
                                   fraction: fraction, rate: rate, amount: Money.round2(Decimal(days) * rate * fraction))
    }

    /// Доля ставки для хавраа: средние часы в месяц за 12 полных месяцев до этого ÷ 182, не больше 1. Только месяцы,
    /// где в Netto уже есть смены или отметки; месяц, где они начинаются не с 1-го, — по своей доле дней. Дни отпуска
    /// и больничных — как средний день работы. Данных нет — 1.
    static func havraaFraction(start: Date, data: AppData, now: Date, calendar: IsraelCalendar) -> Decimal {
        guard let record = firstRecord(data: data, calendar: calendar) else { return 1 }
        let dataFrom = max(start, record)
        let leaveDays = absenceDays(.vacation, data: data, calendar: calendar)
            + absenceDays(.sick, data: data, calendar: calendar)
        let current = calendar.yearMonth(now)
        var minutes = 0
        var weight: Decimal = 0
        var workDays = 0
        var leave = 0
        for back in 1...12 {
            let month = calendar.monthRange(current.adding(months: -back))
            guard month.upperBound > dataFrom else { continue }
            let from = max(month.lowerBound, dataFrom)
            let length = calendar.calendar.dateComponents([.day], from: month.lowerBound, to: month.upperBound).day ?? 30
            let covered = calendar.calendar.dateComponents([.day], from: from, to: month.upperBound).day ?? length
            weight += Decimal(covered) / Decimal(max(length, 1))
            let shifts = data.shifts.filter { from <= $0.start && $0.start < month.upperBound }
            minutes += shifts.reduce(0) { $0 + PaidMinutes.minuteStarts(of: $1, now: now).count }
            workDays += Set(shifts.map { calendar.workDay(of: $0.start) }).count
            leave += leaveDays.filter { from <= $0 && $0 < month.upperBound }.count
        }
        guard weight > 0 else { return 1 }
        if leave > 0 {
            minutes += leave * (workDays > 0 ? minutes / workDays : LeaveRules.defaultDayMinutes)
        }
        return min(1, Money.round2(Decimal(minutes) / (60 * weight * LeaveRules.havraaFullMonthHours)))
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
        let vacationDays = absenceDays(.vacation, data: data, calendar: calendar).filter { range.contains($0) && $0 <= now }.count
        let hasSick = absenceDays(.sick, data: data, calendar: calendar).contains { range.contains($0) && $0 <= now }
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
            // С датой начала работы — не больше остатка на конец месяца: дни сверх него — отпуск без оплаты.
            // Остаток неизвестен (нет ни истории, ни остатков из тлуша) — не урезать.
            let marked = Decimal(vacationDays)
            var paid = marked
            if let employed = data.job.employmentStart,
               !historyMissing(data: data, start: employed, now: now, calendar: calendar) {
                let end = min(range.upperBound.addingTimeInterval(-1), now)
                let base = vacationBase(at: end, start: employed, data: data, calendar: calendar)
                let accrued = base.days + vacationAccrual(from: base.from, at: end, start: employed, data: data,
                                                          calendar: calendar)
                let before = vacationPaid(before: month, base: base, start: employed, data: data, now: now,
                                          calendar: calendar)
                paid = min(marked, max(0, accrued - before))
            }
            if paid > 0 {
                let count = paid == marked ? Format.number(marked) : "\(Format.number(paid)) из \(Format.number(marked))"
                lines.append(PayLine(
                    id: "vacation", category: .vacation, minutes: nil, rate: value, percent: nil,
                    amount: Money.round2(value * paid), title: "Отпуск",
                    formula: "\(count) дн. × \(valueText)", shiftIDs: [], factID: "vacation"))
            }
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
