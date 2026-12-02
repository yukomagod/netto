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
}

public enum MonthCalculator {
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

        let percents = rules.percents
        let percentFor: [PayCategory: Decimal] = [
            .base: percents.base, .ot125: percents.ot1, .ot150: percents.ot2,
            .rest150: percents.rest, .rest175: percents.restOt1, .rest200: percents.restOt2,
            .hashlama: percents.base
        ]
        var lines: [PayLine] = []
        for category in PayCategory.allCases {
            guard let minutes = minutesBy[category], minutes > 0, let percent = percentFor[category] else { continue }
            lines.append(PayLine(
                id: category.rawValue, category: category, minutes: minutes, rate: rules.hourlyRate, percent: percent,
                amount: Money.amount(minutes: minutes, rate: rules.hourlyRate, percent: percent),
                title: title(category),
                formula: "\(Format.hours(minutes)) ч × \(Format.number(rules.hourlyRate)) × \(Format.number(percent))%",
                shiftIDs: unique(shiftsBy[category] ?? []),
                factID: factID(category)))
        }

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
        }

        let extras = data.extras.filter { $0.month == month }
        for extra in extras {
            lines.append(PayLine(
                id: "extra-\(extra.id.uuidString)", category: .extra, minutes: nil, rate: nil, percent: nil,
                amount: Money.round2(extra.amount), title: extra.title, formula: "разовая доплата",
                shiftIDs: [], factID: nil))
        }

        let gross = lines.reduce(Decimal(0)) { $0 + $1.amount }
        let untaxed = extras.filter { !$0.taxable }.reduce(Decimal(0)) { $0 + $1.amount }
        let taxable = gross - untaxed
        let pensionMinutes = (minutesBy[.base] ?? 0) + (minutesBy[.rest150] ?? 0) + (minutesBy[.hashlama] ?? 0)
        let pensionBase = Money.amount(minutes: pensionMinutes, rate: rules.hourlyRate, percent: 100)
            + extras.filter(\.pensionable).reduce(Decimal(0)) { $0 + $1.amount }
        let pensionActive: Bool
        if let start = rules.employmentStart {
            pensionActive = month >= PensionEligibility.firstPensionMonth(
                employmentStart: start, hadFundBefore: rules.hadPensionFundBefore, calendar: calendar)
        } else {
            pensionActive = true
        }

        let (params, fallback) = LawParams.params(for: month.year)
        let (deductions, employer) = TaxCalculator.compute(taxable: taxable, pensionBase: pensionBase,
                                                           pensionActive: pensionActive, profile: data.tax, params: params)
        let paid = days.reduce(0) { total, day in
            total + day.minutes.filter { $0.key != .hashlama }.values.reduce(0, +)
        }
        return MonthResult(month: month, lines: lines, gross: gross, taxable: taxable, pensionBase: pensionBase,
                           pensionActive: pensionActive, deductions: deductions, net: gross - deductions.total,
                           employer: employer, paramsYear: params.year, paramsAreFallback: fallback,
                           paidMinutes: paid)
    }

    static func title(_ category: PayCategory) -> String {
        switch category {
        case .base: return "Обычные часы"
        case .ot125: return "Переработка 125%"
        case .ot150: return "Переработка 150%"
        case .rest150: return "Шабат и праздники 150%"
        case .rest175: return "Переработка в шабат 175%"
        case .rest200: return "Переработка в шабат 200%"
        case .hashlama: return "Доплата до минимума (השלמה)"
        case .travel: return "Проезд"
        case .extra: return "Доплата"
        }
    }

    static func factID(_ category: PayCategory) -> String? {
        switch category {
        case .base, .ot125, .ot150: return "hours_overtime"
        case .rest150, .rest175, .rest200: return "rest_days"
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
