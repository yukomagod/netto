import SwiftUI
import NettoCore

/// Всё, что показывает карточка активной смены, на момент `now`. Суммы и ставки — с учётом других смен
/// недели, шабата и праздников, как в расчёте месяца.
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

    init(shift: Shift, among shifts: [Shift], rules: JobRules, now: Date, display: EarningsDisplay = .perSecond,
         calendar: IsraelCalendar = .shared) {
        let status = ShiftProjection.status(shift, among: shifts, rules: rules, now: now, calendar: calendar, display: display)
        // Позже записана другая смена — идущая считается только до её начала.
        let limit = shift.end == nil ? shift.clippedEnd(.distantFuture, among: shifts) : .distantFuture
        let counted = status.stoppedAt ?? now
        elapsedSeconds = max(0, Int(counted.timeIntervalSince(shift.start) - shift.breakSeconds(upTo: counted)))
        earned = status.live

        let paid = PaidMinutes.minuteStarts(of: shift, now: counted).count
        let goalAt = ShiftProjection.goalReachedAt(shift, among: shifts, rules: rules, now: now, calendar: calendar)

        // Цель этой сменой уже не набрать: до начала записанной позже она не успевает.
        let outOfReach = goalAt == nil && limit < .distantFuture
        let goalMinutes: Int
        switch rules.dailyGoal {
        case let .hours(target):
            goalMinutes = max(target, 1)
        case let .money(target):
            if let goalAt, goalAt > now {
                goalMinutes = max(paid + Int(goalAt.timeIntervalSince(now) / 60), 1)
            } else if outOfReach, target > 0, status.earned > 0 {
                // Кольцо — доля набранного от цели в деньгах.
                let share = min(NSDecimalNumber(decimal: status.earned / target).doubleValue, 1)
                goalMinutes = max(Int((Double(paid) / share).rounded()), 1)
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
            let value = Double(max(status.minutes[category] ?? 0, 0))
            guard value > 0 else { continue }
            let end = min(cursor + value / scale, 1)
            arcs.append(Arc(id: index, start: cursor, end: end, color: Palette.color(category)))
            cursor = end
        }
        self.arcs = arcs

        if let goalAt, goalAt > now {
            caption = L("до цели ") + Fmt.hm(seconds: Int(goalAt.timeIntervalSince(now)))
        } else if outOfReach {
            caption = L("С %@ не считается", Fmt.time(limit))
        } else {
            let over = max(0, paid - goalMinutes)
            caption = L("Цель выполнена · +") + Fmt.hm(minutes: over)
        }

        func percent(_ category: PayCategory) -> Decimal {
            DaySplitter.percent(category, rules: rules) ?? rules.percents.base
        }
        // Ночная надбавка показывается отдельно: «100% + 20% · 144 ₴/ч».
        if status.stoppedAt != nil {
            rateLabel = "—"
            rateColor = .secondary
        } else if let current = status.current {
            let p = percent(current)
            let night = status.nightPremium ?? 0
            rateLabel = "\(Fmt.percent(p, night: status.nightPremium)) · \(Fmt.rate(rules.hourlyRate * (p + night) / 100))"
            rateColor = Palette.color(current)
        } else {
            rateLabel = L("перерыв")
            rateColor = .secondary
        }

        let restCategories: [PayCategory] = [.rest150, .rest175, .rest200]
        if let stoppedAt = status.stoppedAt {
            nextEvent = L("С %@ записана другая смена — нажми «Закончить»", Fmt.time(stoppedAt))
        } else if let current = status.current {
            if let change = status.nextChange {
                let p = Fmt.percent(percent(change.category),
                                    night: change.nightPremium ? rules.nightPremiumPercent : nil)
                if change.category == .rest150 && !restCategories.contains(current) {
                    // Выходной по закону страны: в Израиле шабат, в Украине суббота и воскресенье.
                    nextEvent = rules.restWindow == .weekend
                        ? L("В %@ начнётся выходной — ставка %@", Fmt.time(change.at), p)
                        : L("В %@ начнётся шабат — ставка %@", Fmt.time(change.at), p)
                } else {
                    nextEvent = L("В %@ ставка станет %@", Fmt.time(change.at), p)
                }
            } else if current != .base || status.nightPremium != nil {
                nextEvent = L("Ставка %@ до конца смены", Fmt.percent(percent(current), night: status.nightPremium))
            } else {
                nextEvent = L("Ставка не изменится до конца смены")
            }
        } else {
            nextEvent = L("Перерыв: время не оплачивается")
        }
    }
}
