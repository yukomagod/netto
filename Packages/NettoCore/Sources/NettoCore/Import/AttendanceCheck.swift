import Foundation

/// День сверки с отчётом часов работодателя (דוח נוכחות).
public struct AttendanceDay: Equatable, Identifiable, Sendable {
    public enum Status: String, Equatable, Sendable {
        /// Минуты совпадают (разница не больше `AttendanceCheck.tolerance`).
        case same
        /// В отчёте есть, в Netto нет — смену можно добавить.
        case onlyInReport
        /// В Netto есть, в отчёте нет — работодатель не записал день.
        case onlyInNetto
        /// Минуты расходятся.
        case different
    }

    /// Начало дня.
    public var day: Date
    /// Смены дня из отчёта.
    public var report: [ImportedShift]
    public var reportMinutes: Int
    public var nettoMinutes: Int
    public var status: Status

    public var id: Date { day }
    /// На сколько минут в Netto больше, чем в отчёте (отрицательное — в отчёте больше).
    public var difference: Int { nettoMinutes - reportMinutes }
}

public struct AttendanceComparison: Equatable, Sendable {
    public var days: [AttendanceDay]

    public var reportMinutes: Int { days.reduce(0) { $0 + $1.reportMinutes } }
    public var nettoMinutes: Int { days.reduce(0) { $0 + $1.nettoMinutes } }
    /// Минуты, которые Netto насчитал сверх отчёта в днях с расхождением: их нет в отчёте работодателя — и в зарплате,
    /// скорее всего, тоже. Пара минут в совпадающие дни не в счёт.
    public var missingFromReport: Int {
        days.filter { $0.status != .same }.reduce(0) { $0 + max(0, $1.difference) }
    }
    /// Дни, где что-то не так.
    public var problems: Int { days.filter { $0.status != .same }.count }
}

public enum AttendanceCheck {
    /// Разница в минутах, которая ещё «совпадает» (отметился на пару минут раньше или позже).
    public static let tolerance = 5

    /// Отчёт против смен Netto по дням — от первого до последнего дня отчёта. Идущая смена — минуты до `now`; смена
    /// без оплаченных минут — не работа. Строки отчёта с нечитаемой датой или годом далеко от `now` не участвуют.
    public static func compare(report: [ImportedShift], shifts: [Shift], now: Date,
                               calendar: IsraelCalendar = .shared) -> AttendanceComparison {
        let rows = report.compactMap { row in row.shift(calendar: calendar, now: now).map { (row: row, shift: $0) } }
        let reportDays = rows.map { calendar.workDay(of: $0.shift.start) }
        guard let first = reportDays.min(), let last = reportDays.max(),
              let upper = calendar.calendar.date(byAdding: .day, value: 1, to: last) else {
            return AttendanceComparison(days: [])
        }
        var byDay: [Date: (rows: [ImportedShift], report: Int, netto: Int)] = [:]
        for (row, shift) in rows {
            let day = calendar.workDay(of: shift.start)
            var value = byDay[day] ?? ([], 0, 0)
            value.rows.append(row)
            value.report += PaidMinutes.minuteStarts(of: shift, now: shift.end ?? shift.start).count
            byDay[day] = value
        }
        for shift in shifts where shift.start >= first && shift.start < upper {
            let minutes = PaidMinutes.minuteStarts(of: shift, now: shift.end ?? now).count
            guard minutes > 0 else { continue }
            let day = calendar.workDay(of: shift.start)
            var value = byDay[day] ?? ([], 0, 0)
            value.netto += minutes
            byDay[day] = value
        }
        let days = byDay.map { day, value -> AttendanceDay in
            let status: AttendanceDay.Status
            if value.netto == 0 {
                status = .onlyInReport
            } else if value.rows.isEmpty {
                status = .onlyInNetto
            } else if abs(value.netto - value.report) <= tolerance {
                status = .same
            } else {
                status = .different
            }
            return AttendanceDay(day: day, report: value.rows, reportMinutes: value.report, nettoMinutes: value.netto,
                                 status: status)
        }
        return AttendanceComparison(days: days.sorted { $0.day < $1.day })
    }
}

extension AttendanceCheck {
    /// Строки отчёта из текста PDF или распознанного фото. Таблица на иврите, прочитанная слева направо, идёт задом
    /// наперёд: «всего, выход, вход, дата». Строка, где дата после времени, переворачивается — и «всего» не становится
    /// сменой; потом весь отчёт ставится в ту сторону, где смены короче (`likelyOrdered`).
    public static func rows(fromText text: String, monthFirst: Bool) -> [ImportedShift] {
        let lines = text.components(separatedBy: .newlines).map { line -> String in
            let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
            let times = tokens.indices.filter { !ShiftTableParser.clockTimes(in: tokens[$0]).isEmpty }
            guard let lastTime = times.last,
                  let date = tokens.indices.first(where: { ShiftTableParser.date(in: tokens[$0], monthFirst: monthFirst) != nil }),
                  date > lastTime else { return line }
            return tokens.reversed().joined(separator: " ")
        }
        return ShiftTableParser.parse(lines.joined(separator: "\n"), monthFirst: monthFirst).likelyOrdered()
    }
}

extension Array where Element == ImportedShift {
    /// Весь отчёт — в ту сторону, где смены в сумме короче: дневная смена «выходом» вперёд выглядит ночной на 13–16 ч,
    /// а ночная в правильную сторону — короче, чем наоборот. Поровну (смены по 12 ч) — как прочитано. Только для
    /// разбора на телефоне: Claude читает колонки сам.
    public func likelyOrdered() -> [ImportedShift] {
        var forward = 0
        var backward = 0
        for row in self {
            guard let from = ImportedShift.minutes(row.start), let to = ImportedShift.minutes(row.end) else { continue }
            forward += (to - from + 1440) % 1440
            backward += (from - to + 1440) % 1440
        }
        guard backward < forward else { return self }
        return map { row in
            var swapped = row
            swapped.start = row.end
            swapped.end = row.start
            return swapped
        }
    }
}
