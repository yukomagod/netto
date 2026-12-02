import UIKit
import NettoCore

/// Значок Netto на экране «Домой»: цвет оформления и валюта страны (₪ ₴ £ $). iOS сама покажет короткое уведомление.
@MainActor
enum AppIconSwitcher {
    /// В демо (UI-тесты, скриншоты) значок не меняется: уведомление iOS закрыло бы экран теста.
    static var enabled = !ProcessInfo.processInfo.arguments.contains("-demoScenario")

    /// Значок, который нужен сейчас. iOS меняет значок по одному запросу за раз: второй, пока идёт первый,
    /// может не пройти или закончиться раньше — тогда остался бы не тот цвет.
    private static var wanted: String?
    private static var busy = false

    static func apply(_ accent: AccentChoice, country: Country) {
        wanted = accent.iconName(for: country)
        applyWanted()
    }

    private static func applyWanted() {
        let app = UIApplication.shared
        let name = wanted
        guard enabled, app.supportsAlternateIcons, !busy, app.alternateIconName != name else { return }
        busy = true
        Task {
            try? await app.setAlternateIconName(name)
            busy = false
            // Пока iOS меняла значок, выбрали другой цвет или страну — поставить и его.
            if wanted != name { applyWanted() }
        }
    }

    /// Значок под текущие настройки: после приветствия, смены страны и при каждом открытии (если отстал).
    static func sync(_ model: AppModel) {
        apply(model.data.settings.accent, country: model.data.job.jurisdiction)
    }
}
