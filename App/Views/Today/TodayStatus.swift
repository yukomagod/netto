import SwiftUI
import NettoCore

/// Всё, что показывает карточка активной смены, на момент `now`.
struct TodayStatus {
    struct Arc: Identifiable {
        let id: Int
        let start: Double
        let end: Double
        let color: Color
    }

    let elapsedSeconds: Int
    let earned: Decimal
    let progress: Double
    let arcs: [Arc]
    let caption: String
    let rateLabel: String
    let rateColor: Color
    let nextEvent: String

    init(shift: Shift, rules: JobRules, now: Date, display: EarningsDisplay = .perSecond,
         calendar: IsraelCalendar = .shared) {
        let breakSeconds = shift.breaks.reduce(0.0) { $0 + (($1.end ?? now).timeIntervalSince($1.start)) }
        elapsedSeconds = max(0, Int(now.timeIntervalSince(shift.start) - breakSeconds))
        earned = ShiftProjection.earnedLive(shift, rules: rules, now: now, calendar: calendar, display: display)

        let split = DaySplitter.split([shift], rules: rules, now: now, calendar: calendar).first
        let minutes = split?.minutes ?? [:]
        let paid = minutes.filter { $0.key != .hashlama }.values.reduce(0, +)
        let goalAt = ShiftProjection.goalReachedAt(shift, rules: rules, now: now, calendar: calendar)

        let goalMinutes: Int
        switch rules.dailyGoal {
        case let .hours(target):
            goalMinutes = max(target, 1)
        case .money:
            if let goalAt, goalAt > now {
                goalMinutes = max(paid + Int(goalAt.timeIntervalSince(now) / 60), 1)
            } else {
                goalMinutes = max(paid, 1)
            }
        }
        progress = min(Double(paid) / Double(goalMinutes), 1)

        let scale = Double(max(goalMinutes, paid))
        var cursor = 0.0
        var arcs: [Arc] = []
        let order: [PayCategory] = [.base, .rest150, .ot125, .rest175, .ot150, .rest200]
        for (index, category) in order.enumerated() {
            let value = Double(minutes[category] ?? 0)
            guard value > 0 else { continue }
            let end = min(cursor + value / scale, 1)
            arcs.append(Arc(id: index, start: cursor, end: end, color: Palette.color(category)))
            cursor = end
        }
        self.arcs = arcs

        if let goalAt, goalAt > now {
            caption = "до цели " + Fmt.hm(seconds: Int(goalAt.timeIntervalSince(now)))
        } else {
            let over = max(0, paid - goalMinutes)
            caption = "Цель выполнена · +" + Fmt.hm(minutes: over)
        }

        let thresholds = OvertimeThresholds(rules: rules, night: split?.isNight ?? false)
        let tier = thresholds.tier(ordinal: max(paid, 1))
        let tiers = rules.overtimeTiers.sorted { $0.afterMinutes < $1.afterMinutes }
        let percent: Decimal
        switch tier {
        case 0: percent = rules.percents.base
        case 1: percent = tiers.first?.percent ?? rules.percents.base
        default: percent = tiers.count > 1 ? tiers[1].percent : (tiers.first?.percent ?? rules.percents.base)
        }
        rateLabel = "\(Fmt.number(percent))% · \(Fmt.rate(rules.hourlyRate * percent / 100))"
        rateColor = [Palette.base, Palette.ot1, Palette.ot2][min(tier, 2)]

        func at(_ ordinal: Int) -> String {
            Fmt.time(now.addingTimeInterval(Double(max(0, ordinal - paid)) * 60))
        }
        switch tier {
        case 0 where thresholds.tier1 != Int.max:
            nextEvent = "В \(at(thresholds.tier1)) ставка станет \(Fmt.number(tiers.first?.percent ?? 125))%"
        case 1 where thresholds.tier2 != Int.max && tiers.count > 1:
            nextEvent = "В \(at(thresholds.tier2)) ставка станет \(Fmt.number(tiers[1].percent))%"
        case 0, 1:
            nextEvent = "Ставка не изменится до конца смены"
        default:
            nextEvent = "Идёт переработка \(Fmt.number(percent))%"
        }
    }
}
