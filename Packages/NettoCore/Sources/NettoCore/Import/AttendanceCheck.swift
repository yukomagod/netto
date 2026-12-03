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
    /// Минуты, которые Netto насчитал сверх отчёта: их нет в отчёте работодателя — и в зарплате, скорее всего, тоже.
    public var missingFromReport: Int { days.reduce(0) { $0 + max(0, $1.difference) } }
    /// Дни, где что-то не так.
    public var problems: Int { days.filter { $0.status != .same }.count }
}

public enum AttendanceCheck {
    /// Разница в минутах, которая ещё «совпадает» (отметился на пару минут раньше или позже).
    public static let tolerance = 5

    /// Отчёт против закрытых смен Netto по дням — от первого до последнего дня отчёта. Строки отчёта с нечитаемой
    /// датой или годом далеко от `now` не участвуют.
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
            guard let end = shift.end else { continue }
            let day = calendar.workDay(of: shift.start)
            var value = byDay[day] ?? ([], 0, 0)
            value.netto += PaidMinutes.minuteStarts(of: shift, now: end).count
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

extension ImportedShift {
    /// Таблица на иврите, прочитанная слева направо, даёт «выход» раньше «входа»: смена длиннее `maxHours`, которая
    /// в обратную сторону короче, — переставить. Только для разбора на телефоне: Claude читает колонки сам.
    public func likelyOrder(maxHours: Int = 14) -> ImportedShift {
        guard let from = Self.minutes(start), let to = Self.minutes(end) else { return self }
        let forward = (to - from + 1440) % 1440
        let backward = (from - to + 1440) % 1440
        guard forward > maxHours * 60, backward <= maxHours * 60 else { return self }
        var swapped = self
        swapped.start = end
        swapped.end = start
        return swapped
    }
}
