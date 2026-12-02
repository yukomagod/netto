import Foundation

/// Еврейские праздники — дни отдыха в Израиле (research §9, hebcal + Kol-Zchut).
public enum Holidays {
    public static let coveredYears: ClosedRange<Int> = 2026...2027

    private static let table: [Int: [(month: Int, day: Int)]] = [
        // Песах I, Песах VII, Йом ха-Ацмаут, Шавуот, Рош ха-Шана I и II, Йом Кипур, Суккот I, Шмини Ацерет
        2026: [(4, 2), (4, 8), (4, 22), (5, 22), (9, 12), (9, 13), (9, 21), (9, 26), (10, 3)],
        2027: [(4, 22), (4, 28), (5, 12), (6, 11), (10, 2), (10, 3), (10, 11), (10, 16), (10, 23)]
    ]

    /// Дни отдыха года или nil, если год не покрыт таблицей.
    public static func restDays(year: Int) -> [DateComponents]? {
        table[year]?.map { DateComponents(year: year, month: $0.month, day: $0.day) }
    }

    /// Ключи дней вида 20260921 для всех покрытых лет.
    static let allKeys: Set<Int> = Set(table.flatMap { year, days in
        days.map { year * 10_000 + $0.month * 100 + $0.day }
    })
}
