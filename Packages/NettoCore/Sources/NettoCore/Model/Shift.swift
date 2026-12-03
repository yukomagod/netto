import Foundation

/// Откуда взялась смена.
public enum ShiftSource: String, Codable, Sendable {
    case timer
    case manual
    case report
}

/// Неоплачиваемый перерыв. Открытый перерыв (`end == nil`) идёт до «сейчас».
public struct BreakPeriod: Codable, Equatable, Sendable {
    public var start: Date
    public var end: Date?

    public init(start: Date, end: Date? = nil) {
        self.start = start
        self.end = end
    }
}

/// Смена. Активная смена — без `end`. Время хранится абсолютное.
public struct Shift: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var start: Date
    public var end: Date?
    public var breaks: [BreakPeriod]
    public var note: String
    public var source: ShiftSource
    public var updatedAt: Date

    public init(id: UUID = UUID(), start: Date, end: Date?, breaks: [BreakPeriod] = [],
                note: String = "", source: ShiftSource = .manual, updatedAt: Date = Date()) {
        self.id = id
        self.start = start
        self.end = end
        self.breaks = breaks
        self.note = note
        self.source = source
        self.updatedAt = updatedAt
    }

    public var isActive: Bool { end == nil }

    /// Смена, введённая вручную. Перерыв ставится в середину смены, с точностью до минуты.
    public static func manual(start: Date, end: Date, breakMinutes: Int, note: String = "") -> Shift {
        var breaks: [BreakPeriod] = []
        // Перерыв не длиннее самой смены — иначе он вылез бы за её края.
        let breakMinutes = min(breakMinutes, max(0, Int(end.timeIntervalSince(start) / 60)))
        if breakMinutes > 0 {
            let middle = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
            let raw = middle.addingTimeInterval(-Double(breakMinutes) * 30)
            let breakStart = Date(timeIntervalSinceReferenceDate: (raw.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60)
            breaks = [BreakPeriod(start: breakStart, end: breakStart.addingTimeInterval(Double(breakMinutes) * 60))]
        }
        return Shift(start: start, end: end, breaks: breaks, note: note, source: .manual)
    }

    /// Сумма закрытых перерывов в минутах.
    public var closedBreakMinutes: Int {
        breaks.reduce(0) { total, item in
            guard let end = item.end else { return total }
            return total + Int(end.timeIntervalSince(item.start) / 60)
        }
    }
}
