import ActivityKit
import Foundation

/// Данные плашки активной смены на экране блокировки и в Dynamic Island.
/// Время и прогресс рисует сама iOS (без задержек); сумма — на момент `earnedAt`.
struct ShiftActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Начало смены, сдвинутое на закрытые перерывы: таймер от него показывает оплачиваемое время.
        var displayStart: Date
        /// Начало текущего перерыва (таймер замирает).
        var pausedAt: Date?
        /// Когда будет достигнута цель дня.
        var goalAt: Date?
        /// Когда начнётся первый уровень переработки.
        var overtimeAt: Date
        var earnedAt: Date
        var earned: Decimal
        var rateLabel: String
    }

    var jobName: String
    var currencyCode: String
}
