import ActivityKit
import Foundation

/// Данные плашки активной смены на экране блокировки и в Dynamic Island.
/// Время и прогресс рисует сама iOS (без задержек). Сумма на плашке не тикает (iOS этого не умеет),
/// поэтому вместо «застывшей» суммы показываем, сколько будет к цели, и когда сменится ставка.
struct ShiftActivityAttributes: ActivityAttributes, Equatable {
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
        /// Цвет ставки идущей минуты, как на «Сегодня» (`PayColors`): синий — 100%, янтарный — 125%…
        /// nil — плашка из старой версии.
        var rateColor: UInt32?
        /// Когда на плашке первый раз нажали «Закончить»: кнопка спрашивает «Точно закончить?».
        var endArmedAt: Date?
        /// Позже записана другая смена: с этого времени идущая не считается, и таймер замирает на нём.
        var countedUntil: Date?

        /// Где замер таймер: на перерыве или там, где смена перестала считаться; nil — идёт.
        var timerPause: Date? {
            guard let countedUntil else { return pausedAt }
            return min(pausedAt ?? countedUntil, countedUntil)
        }
    }

    var jobName: String
    var currencyCode: String
    /// Язык приложения (`AppLanguage.rawValue`): расширение плашки не видит настройки приложения.
    var language: String?
    /// Часовой пояс страны из настроек («Europe/Kyiv»): время цели на плашке — по нему. nil — пояс телефона.
    var timeZone: String?
}
