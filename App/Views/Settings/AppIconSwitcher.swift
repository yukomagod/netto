import UIKit
import NettoCore

/// Меняет значок Netto на экране «Домой» под выбранный цвет. iOS сама покажет короткое уведомление.
@MainActor
enum AppIconSwitcher {
    static func apply(_ accent: AccentChoice) {
        let app = UIApplication.shared
        guard app.supportsAlternateIcons, app.alternateIconName != accent.iconName else { return }
        Task {
            try? await app.setAlternateIconName(accent.iconName)
        }
    }
}
