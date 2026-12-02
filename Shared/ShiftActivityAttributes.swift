import ActivityKit
import Foundation

/// Данные плашки активной смены на экране блокировки и в Dynamic Island.
/// Время и прогресс рисует сама iOS (без задержек). Сумма на плашке не тикает (iOS этого не умеет),
/// поэтому вместо «застывшей» суммы показываем, сколько будет к цели, и когда сменится ставка.
struct ShiftActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Начало смены, сдвинутое на закрытые перерывы: таймер от него показывает оплачиваемое время.
        var displayStart: Date
        /// Начало текущего перерыва (таймер замирает).
        var pausedAt: Date?
        /// Когда будет достигнута цель дня.
        var goalAt: Date?
        /// Сколько будет заработано к цели, если работать без перерыва.
        var goalEarned: Decimal?
        /// Ставка идущей минуты: «100% · 45 ₪/ч».
        var rateLabel: String
        /// Следующая ставка: «125% с 16:36».
        var nextRateText: String?
        /// Деньги iOS на плашке сама не считает (только время): заработано за смену и «на руки» за месяц
        /// на момент `countedAt` — Netto пересчитывает их при каждом обновлении плашки.
        var earned: Decimal? = nil
        var monthNet: Decimal? = nil
        var countedAt: Date? = nil
    }

    var jobName: String
    var currencyCode: String
    /// Язык приложения (`AppLanguage.rawValue`): расширение плашки не видит настройки приложения.
    var language: String?
    /// Часовой пояс страны из настроек («Europe/Kyiv»): время цели на плашке — по нему. nil — пояс телефона.
    var timeZone: String?
}
