import SwiftUI
import NettoCore

/// Настройки → «Защита»: вход по Face ID и когда спрашивать снова.
/// Включить можно только пройдя Face ID (или код-пароль) — чтобы не закрыть Netto от самого себя.
struct AppLockSection: View {
    @Binding var settings: AppSettings
    @State private var method: LockMethod = .faceID
    @State private var checking = false

    var body: some View {
        Section {
            Toggle(method.settingTitle, isOn: Binding(get: { settings.appLock }, set: { toggle($0) }))
                .disabled(checking || (method == .unavailable && !settings.appLock))
                .accessibilityIdentifier("appLockToggle")
            if settings.appLock {
                Picker(L("Спрашивать снова"), selection: $settings.appLockDelaySeconds) {
                    Text(L("сразу")).tag(0)
                    Text(L("через 1 минуту")).tag(60)
                    Text(L("через 5 минут")).tag(300)
                    Text(L("через 15 минут")).tag(900)
                    Text(L("через час")).tag(3600)
                }
                .accessibilityIdentifier("appLockDelayPicker")
            }
        } header: {
            Text(L("Защита"))
        } footer: {
            Text(footer)
        }
        .onAppear {
            method = AppLockController.shared?.currentMethod() ?? DeviceAuthenticator().method()
        }
    }

    private var footer: String {
        switch method {
        case .unavailable where !settings.appLock:
            return L("На iPhone не включён код-пароль. Включи его в настройках iPhone (Face ID и код-пароль) — тогда здесь можно будет закрыть Netto.")
        case .faceID, .touchID:
            return L("Netto спросит %@ при открытии. Не вышло — подойдёт код-пароль iPhone. Таймер смены на экране блокировки остаётся виден.",
                     method == .faceID ? "Face ID" : "Touch ID")
        default:
            return L("Netto спросит код-пароль iPhone при открытии. Таймер смены на экране блокировки остаётся виден.")
        }
    }

    @MainActor
    private func toggle(_ on: Bool) {
        guard on else {
            settings.appLock = false
            return
        }
        guard let lock = AppLockController.shared else { return }
        checking = true
        Task {
            let confirmed = await lock.confirmEnable()
            checking = false
            method = lock.method
            if confirmed { settings.appLock = true }
        }
    }
}
