import Foundation

/// Смена из чужого файла (экспорт другого приложения, отчёт часов, скриншот): местные дата и время.
/// Ключи — как в JSON-схеме запроса к Claude.
public struct ImportedShift: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var date: String
    public var start: String
    public var end: String
    public var breakMinutes: Int?
    public var note: String?

    public var id: String { "\(date) \(start)–\(end)" }

    public init(date: String, start: String, end: String, breakMinutes: Int? = nil, note: String? = nil) {
        self.date = date
        self.start = start
        self.end = end
        self.breakMinutes = breakMinutes
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case date, start, end
        case breakMinutes = "break_minutes"
        case note
    }

    /// Смена в календаре страны. Конец раньше начала — значит, на следующий день.
    public func shift(calendar: IsraelCalendar) -> Shift? {
        let day = date.split(separator: "-").compactMap { Int($0) }
        guard day.count == 3, (1...12).contains(day[1]), (1...31).contains(day[2]),
              let from = Self.minutes(start), let to = Self.minutes(end) else { return nil }
        let begin = calendar.date(day[0], day[1], day[2], from / 60, from % 60)
        var finish = calendar.date(day[0], day[1], day[2], to / 60, to % 60)
        if finish <= begin {
            finish = calendar.calendar.date(byAdding: .day, value: 1, to: finish) ?? finish
        }
        let length = Int(finish.timeIntervalSince(begin) / 60)
        let pause = min(max(breakMinutes ?? 0, 0), max(length - 1, 0))
        var shift = Shift.manual(start: begin, end: finish, breakMinutes: pause)
        shift.note = note ?? ""
        return shift
    }

    /// «8:05» или «08:05» → минуты суток.
    static func minutes(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...24).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return min(parts[0] * 60 + parts[1], 24 * 60 - 1)
    }
}

/// Что Claude нашёл в чужом файле.
public struct ImportedShifts: Codable, Equatable, Sendable {
    public var shifts: [ImportedShift]
    public var notes: [String]

    public init(shifts: [ImportedShift], notes: [String] = []) {
        self.shifts = shifts
        self.notes = notes
    }
}

/// Таблица из другого приложения (CSV, текст) без ИИ: в каждой строке — дата и два времени.
/// Третье время до 4 ч считается перерывом («0:30»).
public enum ShiftTableParser {
    public static func parse(_ text: String) -> [ImportedShift] {
        var result: [ImportedShift] = []
        for line in text.components(separatedBy: .newlines) {
            guard let date = date(in: line) else { continue }
            let times = matches(#"(?<![\d:])(\d{1,2}):(\d{2})(?![\d:])"#, in: line)
            guard times.count >= 2 else { continue }
            var pause: Int?
            if times.count >= 3, let value = ImportedShift.minutes(times[2]), value < 4 * 60 {
                pause = value
            }
            result.append(ImportedShift(date: date, start: times[0], end: times[1], breakMinutes: pause))
        }
        return result
    }

    /// Дата строки: 2026-11-12, 12.11.2026, 12/11/26 (день первым, как в Израиле и Европе).
    static func date(in line: String) -> String? {
        if let iso = matches(#"\b(\d{4})-(\d{1,2})-(\d{1,2})\b"#, in: line, groups: true).first {
            let parts = iso.split(separator: "|").compactMap { Int($0) }
            if parts.count == 3 { return format(parts[0], parts[1], parts[2]) }
        }
        if let local = matches(#"\b(\d{1,2})[./](\d{1,2})[./](\d{2,4})\b"#, in: line, groups: true).first {
            let parts = local.split(separator: "|").compactMap { Int($0) }
            guard parts.count == 3 else { return nil }
            var (day, month, year) = (parts[0], parts[1], parts[2])
            if month > 12 && day <= 12 { swap(&day, &month) }
            if year < 100 { year += 2000 }
            return format(year, month, day)
        }
        return nil
    }

    private static func format(_ year: Int, _ month: Int, _ day: Int) -> String? {
        guard (2000...2100).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Совпадения: целиком (`groups: false`) или группы через «|».
    private static func matches(_ pattern: String, in text: String, groups: Bool = false) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            if groups {
                let parts = (1..<match.numberOfRanges).compactMap { index in
                    Range(match.range(at: index), in: text).map { String(text[$0]) }
                }
                return parts.joined(separator: "|")
            }
            return Range(match.range, in: text).map { String(text[$0]) }
        }
    }
}
