import Foundation

/// Шаги степперов по сетке (каждые 15 или 30 минут) плюс особые значения, например 8:36 по закону.
/// С любого значения кнопки ведут на ближайший узел сетки, поэтому 8:00 и 0 мин всегда достижимы.
enum StepGrid {
    static func up(_ value: Int, step: Int, stops: [Int] = [], range: ClosedRange<Int>) -> Int {
        let next = (value / step + 1) * step
        let candidates = ([next] + stops.filter { $0 > value }).filter { range.contains($0) }
        return candidates.min() ?? value
    }

    static func down(_ value: Int, step: Int, stops: [Int] = [], range: ClosedRange<Int>) -> Int {
        let previous = value % step == 0 ? value - step : value / step * step
        let candidates = ([previous] + stops.filter { $0 < value }).filter { range.contains($0) }
        return candidates.max() ?? value
    }
}
