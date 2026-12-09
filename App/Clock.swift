import Foundation

/// Источник текущего времени. В тестах подменяется.
protocol Clock: AnyObject {
    var now: Date { get }
}

final class SystemClock: Clock {
    var now: Date { Date() }
}

extension Date {
    /// Начало текущей минуты.
    /// Вниз до кратного `minutes` (0 — без округления).
    func floored(toMinutes minutes: Int) -> Date {
        guard minutes > 0 else { return self }
        let step = Double(minutes * 60)
        return Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / step).rounded(.down) * step)
    }

    var flooredToMinute: Date {
        Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}
