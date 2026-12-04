import Foundation

/// Минуты рабочего дня по категориям.
public struct DaySplit: Equatable, Sendable {
    public var day: Date
    public var minutes: [PayCategory: Int]
    public var shiftIDs: [UUID]
    public var isNight: Bool

    public init(day: Date, minutes: [PayCategory: Int], shiftIDs: [UUID], isNight: Bool) {
        self.day = day
        self.minutes = minutes
        self.shiftIDs = shiftIDs
        self.isNight = isNight
    }
}

/// Пороги уровней переработки в минутах смены.
public struct OvertimeThresholds: Equatable, Sendable {
    public var tier1: Int
    public var tier2: Int

    /// Пороги из правил; ночная смена сдвигает их так, чтобы первый уровень начинался после 7 ч.
    public init(rules: JobRules, night: Bool) {
        let tiers = rules.overtimeTiers.sorted { $0.afterMinutes < $1.afterMinutes }
        var first = tiers.first?.afterMinutes ?? Int.max
        var second = tiers.count > 1 ? tiers[1].afterMinutes : Int.max
        if night && rules.nightRule && first != Int.max && first > 420 {
            let shift = first - 420
            first = 420
            if second != Int.max { second -= shift }
        }
        tier1 = first
        tier2 = second
    }

    /// 0 — обычные, 1 — первый уровень, 2 — второй.
    public func tier(ordinal: Int) -> Int {
        ordinal <= tier1 ? 0 : (ordinal <= tier2 ? 1 : 2)
    }
}

/// Делит смены на рабочие дни (день начала смены) и раскладывает минуты по ставкам.
public enum DaySplitter {
    public static func split(_ shifts: [Shift], rules: JobRules, now: Date, calendar: IsraelCalendar) -> [DaySplit] {
        var rest = RestLookup(rules: rules, calendar: calendar)
        let groups = Dictionary(grouping: shifts) { calendar.workDay(of: $0.start) }
        var result: [DaySplit] = []
        for (day, dayShifts) in groups {
            let sorted = dayShifts.sorted { $0.start < $1.start }
            var paid: [Date] = []
            var hashlama = 0
            for shift in sorted {
                // Идущая смена, дошедшая до начала записанной (вечерней), считается до неё: её время уже посчитано там.
                var counted = shift
                if shift.end == nil {
                    let clip = shift.clippedEnd(now, among: shifts)
                    if clip < now { counted = shift.ended(at: clip) }
                }
                let minutes = PaidMinutes.minuteStarts(of: counted, now: now)
                paid.append(contentsOf: minutes)
                // Смена без единой оплаченной минуты («начал и сразу закончил») — работы не было, минимум не положен.
                if rules.hashlamaMinMinutes > 0, shift.end != nil, !minutes.isEmpty, minutes.count < rules.hashlamaMinMinutes {
                    hashlama += rules.hashlamaMinMinutes - minutes.count
                }
            }
            paid.sort()
            let night = rules.nightRule && NightRule.isNightShift(paid, calendar: calendar)
            let thresholds = OvertimeThresholds(rules: rules, night: night)
            var counts: [PayCategory: Int] = [:]
            for (index, minute) in paid.enumerated() {
                let category = self.category(tier: thresholds.tier(ordinal: index + 1), isRest: rest.isRest(minute))
                counts[category, default: 0] += 1
            }
            if hashlama > 0 {
                counts[.hashlama, default: 0] += hashlama
            }
            if let premium = rules.nightPremiumPercent, premium > 0 {
                let nightCount = NightRule.nightMinutes(paid, calendar: calendar)
                if nightCount > 0 { counts[.nightBonus] = nightCount }
            }
            result.append(DaySplit(day: day, minutes: counts, shiftIDs: sorted.map(\.id), isNight: night))
        }
        return result.sorted { $0.day < $1.day }
    }

    /// Категория минуты по уровню и признаку шабата/праздника.
    static func category(tier: Int, isRest: Bool) -> PayCategory {
        if isRest {
            return [PayCategory.rest150, .rest175, .rest200][tier]
        }
        return [PayCategory.base, .ot125, .ot150][tier]
    }

    /// Процент для категории по правилам работы. nil — категория без часовой ставки.
    public static func percent(_ category: PayCategory, rules: JobRules) -> Decimal? {
        let tiers = rules.overtimeTiers.sorted { $0.afterMinutes < $1.afterMinutes }
        switch category {
        case .base, .hashlama: return rules.percents.base
        case .ot125: return tiers.first?.percent ?? rules.weeklyOvertimePercent ?? rules.percents.base
        case .ot150:
            return tiers.count > 1 ? tiers[1].percent
                : (tiers.first?.percent ?? rules.weeklyOvertimePercent ?? rules.percents.base)
        case .nightBonus: return rules.nightPremiumPercent
        case .rest150: return rules.percents.rest
        case .rest175: return rules.percents.restOt1
        case .rest200: return rules.percents.restOt2
        case .vacation, .sick, .holidayPay, .travel, .extra: return nil
        }
    }
}
