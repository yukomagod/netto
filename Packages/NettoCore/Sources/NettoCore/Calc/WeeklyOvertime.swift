import Foundation

/// Недельные переработки: обычные минуты недели (вс–сб) сверх нормы (Израиль 42 ч, Украина и США 40 ч)
/// переходят в первый уровень, после его длины (в Израиле 2 ч) — во второй.
public enum WeeklyOvertime {
    public static let weeklyNormMinutes = 42 * 60

    public static func apply(_ days: [DaySplit], rules: JobRules, calendar: IsraelCalendar) -> [DaySplit] {
        guard rules.weeklyOvertime else { return days }
        let norm = rules.weeklyNormMinutes ?? weeklyNormMinutes
        let thresholds = OvertimeThresholds(rules: rules, night: false)
        let firstBlock = thresholds.tier2 == Int.max ? Int.max : thresholds.tier2 - thresholds.tier1
        var result = days.sorted { $0.day < $1.day }
        let weeks = Dictionary(grouping: result.indices) { calendar.weekStart(of: result[$0].day) }
        for (_, indices) in weeks {
            var cumulative = 0
            var weeklyOT = 0
            for index in indices.sorted() {
                let base = result[index].minutes[.base] ?? 0
                let before = cumulative
                cumulative += base
                let excess = max(0, cumulative - max(before, norm))
                guard excess > 0 else { continue }
                let toTier1 = firstBlock == Int.max ? excess : max(0, min(excess, firstBlock - weeklyOT))
                let toTier2 = excess - toTier1
                weeklyOT += excess
                let remaining = base - excess
                result[index].minutes[.base] = remaining > 0 ? remaining : nil
                if toTier1 > 0 { result[index].minutes[.ot125, default: 0] += toTier1 }
                if toTier2 > 0 { result[index].minutes[.ot150, default: 0] += toTier2 }
            }
        }
        return result
    }
}
