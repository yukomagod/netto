import Foundation

/// Строка начислений месяца.
public struct PayLine: Equatable, Identifiable, Sendable {
    public var id: String
    public var category: PayCategory
    public var minutes: Int?
    public var rate: Decimal?
    public var percent: Decimal?
    public var amount: Decimal
    public var title: String
    public var formula: String
    public var shiftIDs: [UUID]
    /// Правило из «Законов и ставок», по которому посчитана строка.
    public var factID: String?
    /// Выходные — суббота и воскресенье (Украина), а не шабат и праздники: так и называть строку.
    public var restIsWeekend: Bool = false
}

public struct MonthResult: Equatable, Sendable {
    public var month: YearMonth
    public var lines: [PayLine]
    public var gross: Decimal
    public var taxable: Decimal
    public var pensionBase: Decimal
    public var pensionActive: Bool
    public var deductions: Deductions
    public var net: Decimal
    public var employer: EmployerContributions
    public var paramsYear: Int
    public var paramsAreFallback: Bool
    public var paidMinutes: Int
    /// Минуты в дороге за поездки месяца (вне смен), если поездки идут в зарплату.
    public var tripMinutes: Int = 0
    /// Страна, по законам которой посчитан месяц.
    public var country: Country
    /// Удержания строками (для любой страны); `deductions` и `employer` — подробности для Израиля.
    public var taxLines: [DeductionLine]
    public var employerLines: [DeductionLine]
}

public enum MonthCalculator {
    /// Смены месяца для отчёта — по дню начала, по порядку, и идущая тоже: её часы до «сейчас» уже в итогах месяца.
    public static func shifts(in month: YearMonth, data: AppData, calendar: IsraelCalendar = .shared) -> [Shift] {
        let range = calendar.monthRange(month)
        return data.shifts.filter { range.contains($0.start) }.sorted { $0.start < $1.start }
    }

    public static func calculate(month: YearMonth, data: AppData, now: Date,
                                 calendar: IsraelCalendar = .shared) -> MonthResult {
        let rules = data.job
        let range = calendar.monthRange(month)
        let lower = range.lowerBound.addingTimeInterval(-7 * 86_400)
        let upper = range.upperBound.addingTimeInterval(7 * 86_400)
        let nearby = data.shifts.filter { $0.start >= lower && $0.start < upper }
        let days = WeeklyOvertime.apply(DaySplitter.split(nearby, rules: rules, now: now, calendar: calendar),
                                        rules: rules, calendar: calendar)
            .filter { range.contains($0.day) }

        var minutesBy: [PayCategory: Int] = [:]
        var shiftsBy: [PayCategory: [UUID]] = [:]
        for day in days {
            for (category, minutes) in day.minutes where minutes > 0 {
                minutesBy[category, default: 0] += minutes
                shiftsBy[category, default: []].append(contentsOf: day.shiftIDs)
            }
        }

        var lines: [PayLine] = []
        let weekend = rules.restWindow == .weekend
        for category in PayCategory.allCases {
            guard let minutes = minutesBy[category], minutes > 0,
                  let percent = DaySplitter.percent(category, rules: rules) else { continue }
            lines.append(PayLine(
                id: category.rawValue, category: category, minutes: minutes, rate: rules.hourlyRate, percent: percent,
                amount: Money.amount(minutes: minutes, rate: rules.hourlyRate, percent: percent),
                title: title(category, percent: percent, weekend: weekend),
                formula: "\(Format.hours(minutes)) ч × \(Format.number(rules.hourlyRate)) × \(Format.number(percent))%",
                shiftIDs: unique(shiftsBy[category] ?? []),
                factID: factID(category),
                restIsWeekend: weekend))
        }

        // Отпуск, больничные, праздничные — после часов, до проезда; в налог и в пенсию, как обычная оплата.
        let leave = LeaveCalculator.monthLines(month, data: data, now: now, calendar: calendar)
        lines.append(contentsOf: leave)

        let workDays = days.filter { $0.minutes.values.reduce(0, +) > 0 }
        switch rules.travel {
        case .none:
            break
        case let .perWorkDay(perDay):
            if !workDays.isEmpty {
                lines.append(PayLine(
                    id: PayCategory.travel.rawValue, category: .travel, minutes: nil, rate: perDay, percent: nil,
                    amount: Money.round2(perDay * Decimal(workDays.count)), title: "Проезд",
                    formula: "\(workDays.count) дн. × \(Format.number(perDay))",
                    shiftIDs: unique(workDays.flatMap(\.shiftIDs)), factID: "travel"))
            }
        case let .perMonth(amount):
            if !workDays.isEmpty {
                lines.append(PayLine(
                    id: PayCategory.travel.rawValue, category: .travel, minutes: nil, rate: nil, percent: nil,
                    amount: Money.round2(amount), title: "Проезд", formula: "за месяц",
                    shiftIDs: [], factID: "travel"))
            }
        case .trips:
            // Поездки месяца (по дате начала) вместо проезда за день; налог как у проезда, в пенсию не идут.
            let trips = TripPay.total(data.trips, in: calendar.monthRange(month), settings: data.tripSettings)
            if trips.count > 0 {
                lines.append(PayLine(
                    id: "trips", category: .travel, minutes: nil, rate: nil, percent: nil,
                    amount: trips.amount, title: "Поездки", formula: "поездок: \(trips.count)",
                    shiftIDs: [], factID: nil))
            }
        }

        let extras = data.extras.filter { $0.month == month }
        for extra in extras {
            lines.append(PayLine(
                id: "extra-\(extra.id.uuidString)", category: .extra, minutes: nil, rate: nil, percent: nil,
                amount: Money.round2(extra.amount), title: extra.lineTitle, formula: extra.resolvedKind.formula,
                shiftIDs: [], factID: nil))
        }

        let gross = lines.reduce(Decimal(0)) { $0 + $1.amount }
        // Доплаты: в брутто — всегда (строками выше); «не в налог» — вычитаются из налоговой базы.
        let untaxed = extras.filter { !$0.taxable }.reduce(Decimal(0)) { $0 + Money.round2($1.amount) }
        let taxable = gross - untaxed
        let pensionMinutes = (minutesBy[.base] ?? 0) + (minutesBy[.rest150] ?? 0) + (minutesBy[.hashlama] ?? 0)
        let pensionBase = Money.amount(minutes: pensionMinutes, rate: rules.hourlyRate, percent: 100)
            + extras.filter(\.pensionable).reduce(Decimal(0)) { $0 + Money.round2($1.amount) }
            + leave.reduce(Decimal(0)) { $0 + $1.amount }
        let country = rules.jurisdiction
        let pensionActive = PensionEligibility.isActive(in: month, rules: rules, profile: data.tax, calendar: calendar)

        let (params, fallback) = LawParams.params(for: month.year)
        let deductions: Deductions
        let employer: EmployerContributions
        let taxes: TaxResult
        if country == .israel {
            (deductions, employer) = TaxCalculator.compute(taxable: taxable, pensionBase: pensionBase,
                                                           pensionActive: pensionActive, profile: data.tax, params: params)
            taxes = data.tax.applyIsraeliTax
                ? .israel(deductions, employer, profile: data.tax, pensionActive: pensionActive, pensionBase: pensionBase)
                : .none
        } else {
            deductions = .zero
            employer = .zero
            taxes = ForeignTax.compute(country, taxable: taxable, month: month, profile: data.tax, state: rules.usState)
        }
        let paid = days.reduce(0) { total, day in
            total + day.minutes.filter { $0.key != .hashlama && $0.key != .nightBonus }.values.reduce(0, +)
        }
        // Время в дороге — для «на руки за час»: деньги за поездки уже в зарплате, а часы дороги — свои.
        let tripMinutes = rules.travel == .trips
            ? TripPay.travelMinutes(data.trips, shifts: data.shifts, in: range, now: now) : 0
        return MonthResult(month: month, lines: lines, gross: gross, taxable: taxable, pensionBase: pensionBase,
                           pensionActive: pensionActive, deductions: deductions, net: gross - taxes.total,
                           employer: employer, paramsYear: params.year, paramsAreFallback: fallback,
                           paidMinutes: paid, tripMinutes: tripMinutes, country: country, taxLines: taxes.lines,
                           employerLines: taxes.employer)
    }

    /// Название строки. `weekend` — выходные суббота и воскресенье (Украина) вместо шабата и праздников.
    public static func title(_ category: PayCategory, percent: Decimal = 0, weekend: Bool = false) -> String {
        let p = Format.number(percent)
        switch category {
        case .base: return "Обычные часы"
        case .ot125, .ot150: return "Переработка \(p)%"
        case .rest150: return weekend ? "Выходной день \(p)%" : "Шабат и праздники \(p)%"
        case .rest175, .rest200: return weekend ? "Переработка в выходной \(p)%" : "Переработка в шабат \(p)%"
        case .nightBonus: return "Ночная надбавка \(p)%"
        case .hashlama: return "Доплата до минимума (השלמה)"
        case .vacation: return "Отпуск"
        case .sick: return "Больничный"
        case .holidayPay: return "Праздничные"
        case .travel: return "Проезд"
        case .extra: return "Доплата"
        }
    }

    static func factID(_ category: PayCategory) -> String? {
        switch category {
        case .base, .ot125, .ot150: return "hours_overtime"
        case .rest150, .rest175, .rest200: return "rest_days"
        case .nightBonus: return "night"
        case .vacation: return "vacation"
        case .sick: return "sick"
        case .holidayPay: return "holidays"
        case .travel: return "travel"
        case .hashlama, .extra: return nil
        }
    }

    private static func unique(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }
}

/// Форматирование для формул: «25,7», «45», «56,25».
enum Format {
    static func hours(_ minutes: Int) -> String {
        number(Decimal(minutes) / 60, maxFraction: 2)
    }

    static func number(_ value: Decimal, maxFraction: Int = 2) -> String {
        var input = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &input, maxFraction, .plain)
        var text = NSDecimalNumber(decimal: rounded).stringValue
        text = text.replacingOccurrences(of: ".", with: ",")
        return text
    }
}
