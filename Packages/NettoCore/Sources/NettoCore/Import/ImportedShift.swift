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

    /// На сколько лет год смены может отстоять от текущего: дальше — скорее всего, ошибка чтения.
    public static let yearWindow = 2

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

    /// Смена в календаре страны. Конец раньше начала — значит, на следующий день; «24:00» — полночь
    /// следующего дня. Начало и конец в одну минуту — не смена (nil), а не 24 часа.
    public func shift(calendar: IsraelCalendar) -> Shift? {
        let day = date.split(separator: "-").compactMap { Int($0) }
        guard day.count == 3, (1...12).contains(day[1]), (1...31).contains(day[2]),
              let from = Self.minutes(start), let to = Self.minutes(end),
              from < 24 * 60, from != to else { return nil }
        let begin = calendar.date(day[0], day[1], day[2], from / 60, from % 60)
        var finish: Date
        if to == 24 * 60 {
            let midnight = calendar.date(day[0], day[1], day[2])
            finish = calendar.calendar.date(byAdding: .day, value: 1, to: midnight) ?? midnight
        } else {
            finish = calendar.date(day[0], day[1], day[2], to / 60, to % 60)
        }
        if finish <= begin {
            finish = calendar.calendar.date(byAdding: .day, value: 1, to: finish) ?? finish
        }
        let length = Int(finish.timeIntervalSince(begin) / 60)
        let pause = min(max(breakMinutes ?? 0, 0), max(length - 1, 0))
        var shift = Shift.manual(start: begin, end: finish, breakMinutes: pause)
        shift.note = note ?? ""
        return shift
    }

    /// То же, но год смены — не дальше `yearWindow` лет от года `now`; иначе nil (ошибка чтения).
    public func shift(calendar: IsraelCalendar, now: Date) -> Shift? {
        guard let shift = self.shift(calendar: calendar) else { return nil }
        let year = calendar.yearMonth(shift.start).year
        guard abs(year - calendar.yearMonth(now).year) <= Self.yearWindow else { return nil }
        return shift
    }

    /// «8:05», «08:05» или «08:05:30» → минуты суток; «24:00» → 1440 (полночь следующего дня).
    static func minutes(_ text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3, let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...59).contains(minute) else { return nil }
        if parts.count == 3 {
            guard let second = Int(parts[2]), (0...59).contains(second) else { return nil }
        }
        if hour == 24 && minute == 0 { return 24 * 60 }
        guard (0...23).contains(hour) else { return nil }
        return hour * 60 + minute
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
/// Дата — 2026-11-12, 12.11.2026 или 11/12/26. Порядок дня и месяца решается по всему файлу: число больше 12
/// на первом месте — день первым, на втором — месяц первым; если таких нет — `monthFirst` (так пишут в США).
/// Время — 24-часовое или с AM/PM, с секундами или без, в том числе ISO «2026-11-12T08:00:00+02:00».
/// Третье время до 4 ч считается перерывом («0:30»), если оно не похоже на длину смены.
/// Строки, где начало и конец совпадают («00:00–00:00»), пропускаются.
public enum ShiftTableParser {
    public static func parse(_ text: String, monthFirst: Bool = false) -> [ImportedShift] {
        let lines = text.components(separatedBy: .newlines)
        let order = monthFirstOrder(lines, byDefault: monthFirst)
        var result: [ImportedShift] = []
        for line in lines {
            guard let date = date(in: line, monthFirst: order) else { continue }
            let times = clockTimes(in: line)
            guard times.count >= 2 else { continue }
            let start = times[0]
            let end = times[1]
            if let from = start.minutes, let to = end.minutes, from == to { continue }
            var pause: Int?
            if times.count >= 3, let value = times[2].minutes, value < 4 * 60 {
                if let from = start.minutes, let to = end.minutes {
                    // Больше половины смены — это длина смены (всего или к оплате), а не перерыв.
                    if value * 2 <= span(from, to) { pause = value }
                } else {
                    pause = value
                }
            }
            result.append(ImportedShift(date: date, start: start.text, end: end.text, breakMinutes: pause))
        }
        return result
    }

    /// Месяц первым? Первое число даты больше 12 хоть в одной строке — день первым; второе — месяц первым;
    /// иначе — как принято в стране (`byDefault`).
    static func monthFirstOrder(_ lines: [String], byDefault: Bool) -> Bool {
        var secondIsDay = false
        for line in lines where isoDate(in: line) == nil {
            guard let parts = localDate(in: line) else { continue }
            if parts.0 > 12 { return false }
            if parts.1 > 12 { secondIsDay = true }
        }
        return secondIsDay || byDefault
    }

    /// Дата строки в виде YYYY-MM-DD. Если в выбранном порядке дата невозможна, а в другом возможна — берётся другой.
    static func date(in line: String, monthFirst: Bool = false) -> String? {
        if let iso = isoDate(in: line) { return iso }
        guard let parts = localDate(in: line) else { return nil }
        let year = parts.2 < 100 ? parts.2 + 2000 : parts.2
        let dayFirst = format(year, parts.1, parts.0)
        let monthFirstDate = format(year, parts.0, parts.1)
        return monthFirst ? (monthFirstDate ?? dayFirst) : (dayFirst ?? monthFirstDate)
    }

    /// 2026-11-12 (и 2026-11-12T08:00).
    private static func isoDate(in line: String) -> String? {
        guard let iso = matches(#"\b(\d{4})-(\d{1,2})-(\d{1,2})(?!\d)"#, in: line, groups: true).first else { return nil }
        let parts = iso.split(separator: "|").compactMap { Int($0) }
        return parts.count == 3 ? format(parts[0], parts[1], parts[2]) : nil
    }

    /// Три числа даты «12.11.2026» или «11/12/26» по порядку — без решения, где день, а где месяц.
    private static func localDate(in line: String) -> (Int, Int, Int)? {
        guard let local = matches(#"\b(\d{1,2})[./](\d{1,2})[./](\d{2,4})\b"#, in: line, groups: true).first else {
            return nil
        }
        let parts = local.split(separator: "|").compactMap { Int($0) }
        return parts.count == 3 ? (parts[0], parts[1], parts[2]) : nil
    }

    private static func format(_ year: Int, _ month: Int, _ day: Int) -> String? {
        guard (2000...2100).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Время в строке: как записать («8:05» как есть; с AM/PM или секундами — «HH:MM») и минуты суток.
    struct ClockTime {
        let text: String
        let minutes: Int?
    }

    private static let timePattern =
        #"(?<![\d:])(\d{1,2}):(\d{2})(?::(\d{2})(?:\.\d+)?)?(?![\d:])(?:\s?([AaPp])\.?\s?[Mm]\.?(?![A-Za-z]))?"#
    /// Пояс после ISO-времени («T08:00:00+02:00», «…Z») — не третье время.
    private static let isoZone = #"(T\d{1,2}:\d{2}(?::\d{2}(?:\.\d+)?)?)(?:Z|[+\-]\d{2}:?\d{2})"#

    static func clockTimes(in line: String) -> [ClockTime] {
        let text = line.replacingOccurrences(of: isoZone, with: "$1", options: .regularExpression)
        guard let regex = try? NSRegularExpression(pattern: timePattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { (match: NSTextCheckingResult) -> ClockTime? in
            func group(_ index: Int) -> String? {
                Range(match.range(at: index), in: text).map { String(text[$0]) }
            }
            guard let whole = group(0), let hourText = group(1), let minuteText = group(2),
                  var hour = Int(hourText), let minute = Int(minuteText) else { return nil }
            let meridiem = group(4)?.uppercased()
            if meridiem == nil && group(3) == nil {
                return ClockTime(text: whole, minutes: ImportedShift.minutes(whole))
            }
            if let meridiem, (1...12).contains(hour) {
                if meridiem == "A" && hour == 12 { hour = 0 }
                if meridiem == "P" && hour != 12 { hour += 12 }
            }
            let normalized = String(format: "%02d:%02d", hour, minute)
            return ClockTime(text: normalized, minutes: ImportedShift.minutes(normalized))
        }
    }

    /// Длина смены в минутах: конец раньше начала — на следующий день.
    private static func span(_ from: Int, _ to: Int) -> Int {
        let length = to - from
        return length > 0 ? length : length + 24 * 60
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
