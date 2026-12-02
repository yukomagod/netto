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

/// Делит смены на рабочие дни (день начала смены) и раскладывает минуты по ставкам.
public enum DaySplitter {
    public static func split(_ shifts: [Shift], rules: JobRules, now: Date, calendar: IsraelCalendar) -> [DaySplit] {
        let rest = RestWindows(rule: rules.restWindow, holidaysAsRest: rules.holidaysAsRest, calendar: calendar)
        let groups = Dictionary(grouping: shifts) { calendar.workDay(of: $0.start) }
        var result: [DaySplit] = []
        for (day, dayShifts) in groups {
            let sorted = dayShifts.sorted { $0.start < $1.start }
            var paid: [Date] = []
            var hashlama = 0
            for shift in sorted {
                let minutes = PaidMinutes.minuteStarts(of: shift, now: now)
                paid.append(contentsOf: minutes)
                if rules.hashlamaMinMinutes > 0, shift.end != nil, minutes.count < rules.hashlamaMinMinutes {
                    hashlama += rules.hashlamaMinMinutes - minutes.count
                }
            }
            paid.sort()
            let night = rules.nightRule && NightRule.isNightShift(paid, calendar: calendar)
            let norm = normMinutes(day: day, night: night, rules: rules, calendar: calendar)
            var counts: [PayCategory: Int] = [:]
            for (index, minute) in paid.enumerated() {
                let category = self.category(ordinal: index + 1, norm: norm, rules: rules, isRest: rest.isRest(minute))
                counts[category, default: 0] += 1
            }
            if hashlama > 0 {
                counts[.hashlama, default: 0] += hashlama
            }
            result.append(DaySplit(day: day, minutes: counts, shiftIDs: sorted.map(\.id), isNight: night))
        }
        return result.sorted { $0.day < $1.day }
    }

    /// Норма дня в минутах: ночь 7 ч; пятидневка 8,6 ч; шестидневка 8 ч, в пятницу 7 ч.
    public static func normMinutes(day: Date, night: Bool, rules: JobRules, calendar: IsraelCalendar) -> Int {
        if night { return 420 }
        switch rules.weekType {
        case .fiveDay:
            return 516
        case .sixDay:
            return calendar.weekday(day) == 6 ? 420 : 480
        }
    }

    /// Категория n-й оплачиваемой минуты дня.
    static func category(ordinal: Int, norm: Int, rules: JobRules, isRest: Bool) -> PayCategory {
        let tier = ordinal <= norm ? 0 : (ordinal <= norm + rules.otTier1Minutes ? 1 : 2)
        if isRest {
            return [PayCategory.rest150, .rest175, .rest200][tier]
        }
        return [PayCategory.base, .ot125, .ot150][tier]
    }
}
