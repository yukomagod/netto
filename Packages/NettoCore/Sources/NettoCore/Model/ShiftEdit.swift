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
        // Идущая смена: её перерывы живые, их ставят кнопкой; только перерывы до нового начала — уже не её.
        guard let newEnd = shift.end else {
            shift.breaks = shift.breaksClipped(toStart: shift.start)
            return shift
        }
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

extension Shift {
    /// Перерывы после того, как начало сдвинули на `start`: закончившиеся до него — уже не этой смены, шедший через
    /// него начинается с него (иначе он вычитался бы из чужого времени).
    public func breaksClipped(toStart start: Date) -> [BreakPeriod] {
        breaks.compactMap { period in
            if let end = period.end, end <= start { return nil }
            var cut = period
            cut.start = max(period.start, start)
            return cut
        }
    }

    /// Секунды перерывов в пределах смены до `limit`. Идущий перерыв — до `limit`, если `countingOpen`, иначе не в счёт.
    public func breakSeconds(upTo limit: Date, countingOpen: Bool = true) -> TimeInterval {
        var total: TimeInterval = 0
        for period in breaks {
            guard let end = period.end ?? (countingOpen ? limit : nil) else { continue }
            let from = min(period.start, limit)
            let to = min(end, limit)
            total += max(0, to.timeIntervalSince(from))
        }
        return total
    }

    /// Конец идущей смены: `end`, но не позже начала записанной смены, которая началась после этой, — иначе одно
    /// и то же время посчиталось бы дважды (вечерняя смена записана заранее, а таймер утренней забыли остановить).
    public func clippedEnd(_ end: Date, among shifts: [Shift]) -> Date {
        let next = shifts
            .filter { $0.id != id && $0.end != nil && $0.start > start && $0.start < end }
            .map(\.start)
            .min()
        return next ?? end
    }

    /// Идущая смена, законченная в `end`: открытый перерыв закрывается там же, перерывы после конца отбрасываются,
    /// а залезающие за него — обрезаются.
    public func ended(at end: Date) -> Shift {
        var shift = self
        shift.end = end
        shift.breaks = breaks.compactMap { period in
            guard period.start < end else { return nil }
            var cut = period
            cut.end = min(period.end ?? end, end)
            return cut
        }
        return shift
    }
}

/// Почему нельзя начать смену таймером в это время.
public enum StartConflict: Equatable, Sendable {
    /// Это время уже занято записанной сменой.
    case inside(Shift)
    /// Записанная смена начинается совсем скоро — скорее всего, это та же смена, и с таймером её часы посчитались бы
    /// дважды. Смены позже не мешают: идущая закончится там, где они начинаются (`Shift.clippedEnd`).
    case startsSoon(Shift)

    /// «Совсем скоро» — в ближайший час, и через полночь тоже.
    public static let soon: TimeInterval = 3600

    public var shift: Shift {
        switch self {
        case .inside(let shift), .startsSoon(let shift): return shift
        }
    }

    /// nil — начать можно.
    public static func find(at start: Date, among shifts: [Shift]) -> StartConflict? {
        if let other = shifts.first(where: { $0.start <= start && start < ($0.end ?? .distantFuture) }) {
            return .inside(other)
        }
        let next = shifts
            .filter { $0.end != nil && $0.start > start && $0.start <= start.addingTimeInterval(soon) }
            .min { $0.start < $1.start }
        return next.map { .startsSoon($0) }
    }
}
