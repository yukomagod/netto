import Foundation

extension Shift {
    /// Правка из листа поверх свежей записи смены (`self`): меняется только то, что поменяли на листе по сравнению
    /// с `opened` — какой смена была, когда лист открыли. Пока лист был открыт, смену могли закончить или поставить
    /// на перерыв с экрана блокировки — это остаётся.
    ///
    /// Перерывы смены по таймеру — настоящие времена. Смену сдвинули целиком — перерывы сдвигаются с ней; перерыв
    /// не помещается в новые границы — перерыв той же длины ставится заново, как у записанной руками (иначе он
    /// остался бы вне смены и время перерыва оплатилось бы). `rebuildBreaks` — новая или записанная руками смена:
    /// её перерыв всегда ставится по полю «Перерыв». `start` и `end` — уже с точностью до минуты.
    public func edited(from opened: Shift, start: Date, end: Date?, breakMinutes: Int, note: String,
                       rebuildBreaks: Bool) -> Shift {
        var shift = self
        if start != opened.start { shift.start = start }
        if end != opened.end { shift.end = end }
        if note != opened.note { shift.note = note }
        // Идущая смена: её перерывы живые, их ставят кнопкой.
        guard let newEnd = shift.end else { return shift }
        if rebuildBreaks || breakMinutes != opened.closedBreakMinutes {
            shift.breaks = Shift.manual(start: shift.start, end: newEnd, breakMinutes: breakMinutes).breaks
            return shift
        }
        guard shift.start != self.start || newEnd != self.end else { return shift }
        let delta = shift.start.timeIntervalSince(self.start)
        if let oldEnd = self.end, newEnd.timeIntervalSince(oldEnd) == delta {
            shift.breaks = breaks.map { period in
                var moved = period
                moved.start = period.start.addingTimeInterval(delta)
                moved.end = period.end?.addingTimeInterval(delta)
                return moved
            }
        } else if !breaks.allSatisfy({ $0.start >= shift.start && ($0.end ?? $0.start) <= newEnd }) {
            shift.breaks = Shift.manual(start: shift.start, end: newEnd, breakMinutes: closedBreakMinutes).breaks
        }
        return shift
    }
}

/// Почему нельзя начать смену таймером в это время.
public enum StartConflict: Equatable, Sendable {
    /// Это время уже занято записанной сменой.
    case inside(Shift)
    /// Позже в этот день уже записана смена: идущая залезла бы на неё, и часы посчитались бы дважды.
    case laterToday(Shift)

    public var shift: Shift {
        switch self {
        case .inside(let shift), .laterToday(let shift): return shift
        }
    }

    /// nil — начать можно.
    public static func find(at start: Date, among shifts: [Shift], calendar: IsraelCalendar) -> StartConflict? {
        if let other = shifts.first(where: { $0.start <= start && start < ($0.end ?? .distantFuture) }) {
            return .inside(other)
        }
        let dayStart = calendar.workDay(of: start)
        let dayEnd = calendar.calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let later = shifts
            .filter { $0.end != nil && $0.start > start && $0.start < dayEnd }
            .min { $0.start < $1.start }
        return later.map { .laterToday($0) }
    }
}
