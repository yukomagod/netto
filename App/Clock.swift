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
    var flooredToMinute: Date {
        Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
    }
}
