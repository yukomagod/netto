import Foundation

/// Быстрая проверка «шабат/праздник или нет». Окно начинается и кончается на краю блока
/// (НОД минут начала, конца окна и 60), поэтому внутри блока ответ один — считаем его раз на блок.
struct RestLookup {
    private let windows: RestWindows
    private let blockSeconds: Double
    private var lastBlock = Int.min
    private var lastValue = false

    init(rules: JobRules, calendar: IsraelCalendar) {
        windows = RestWindows(rule: rules.restWindow, holidaysAsRest: rules.holidaysAsRest, calendar: calendar)
        switch rules.restWindow {
        case let .fixed(from, to):
            blockSeconds = Double(Self.gcd(Self.gcd(from, to), 60)) * 60
        case .weekend, .none:
            blockSeconds = 3600
        }
    }

    mutating func isRest(_ minute: Date) -> Bool {
        let block = Int((minute.timeIntervalSinceReferenceDate / blockSeconds).rounded(.down))
        if block != lastBlock {
            lastBlock = block
            lastValue = windows.isRest(minute)
        }
        return lastValue
    }

    static func gcd(_ a: Int, _ b: Int) -> Int {
        var (x, y) = (abs(a), abs(b))
        while y != 0 {
            (x, y) = (y, x % y)
        }
        return max(x, 1)
    }
}
