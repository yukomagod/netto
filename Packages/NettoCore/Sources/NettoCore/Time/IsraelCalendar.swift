import Foundation

/// Григорианский календарь расчёта: часовой пояс и начало недели страны из настроек.
/// По умолчанию — Израиль (Asia/Jerusalem, неделя с воскресенья); имя осталось с первой версии.
public struct IsraelCalendar: @unchecked Sendable {
    /// Календарь страны из настроек. Меняется только через `use(_:state:)`.
    public private(set) static var shared = IsraelCalendar()

    public let calendar: Calendar

    public init(timeZone: TimeZone = TimeZone(identifier: "Asia/Jerusalem")!, firstWeekday: Int = 1) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.firstWeekday = firstWeekday
        calendar = cal
    }

    /// Календарь страны: её часовой пояс (для США — пояс штата, иначе пояс устройства) и начало недели.
    public init(country: Country, state: USState?) {
        let zone = country.timeZoneIdentifier(state: state).flatMap { TimeZone(identifier: $0) }
            ?? (country == .ukraine ? TimeZone(identifier: "Europe/Kiev") : nil)
            ?? .current
        self.init(timeZone: zone, firstWeekday: country.firstWeekday)
    }

    /// Считать по календарю страны из настроек.
    public static func use(_ country: Country, state: USState?) {
        shared = IsraelCalendar(country: country, state: state)
    }

    /// Локальная дата и время Израиля.
    public func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Начало местных суток.
    public func workDay(of date: Date) -> Date {
        calendar.startOfDay(for: date)
    }

    /// Начало недели (воскресенье в Израиле и США, понедельник в Украине и Великобритании), 00:00.
    public func weekStart(of date: Date) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let back = (weekday - calendar.firstWeekday + 7) % 7
        return calendar.date(byAdding: .day, value: -back, to: day)!
    }

    public func minuteOfDay(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return parts.hour! * 60 + parts.minute!
    }

    /// 1 — воскресенье … 7 — суббота.
    public func weekday(_ date: Date) -> Int {
        calendar.component(.weekday, from: date)
    }

    public func yearMonth(_ date: Date) -> YearMonth {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return YearMonth(year: parts.year!, month: parts.month!)
    }

    public func monthRange(_ month: YearMonth) -> Range<Date> {
        let start = date(month.year, month.month, 1)
        let end = calendar.date(byAdding: .month, value: 1, to: start)!
        return start..<end
    }

    /// Ключ дня вида 20261121 — для быстрых сравнений.
    func dayKey(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return parts.year! * 10_000 + parts.month! * 100 + parts.day!
    }
}
