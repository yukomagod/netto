import UIKit
import NettoCore

/// Значок Netto на экране «Домой»: цвет оформления и валюта страны (₪ ₴ £ $). iOS сама покажет короткое уведомление.
@MainActor
enum AppIconSwitcher {
    /// В демо (UI-тесты, скриншоты) значок не меняется: уведомление iOS закрыло бы экран теста.
    static var enabled = !ProcessInfo.processInfo.arguments.contains("-demoScenario")

    static func apply(_ accent: AccentChoice, country: Country) {
        let app = UIApplication.shared
        let name = accent.iconName(for: country)
        guard enabled, app.supportsAlternateIcons, app.alternateIconName != name else { return }
        Task {
            try? await app.setAlternateIconName(name)
        }
    }

    /// Значок под текущие настройки: после приветствия, смены страны и при каждом открытии (если отстал).
    static func sync(_ model: AppModel) {
        apply(model.data.settings.accent, country: model.data.job.jurisdiction)
    }
}
