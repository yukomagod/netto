import Foundation
import UserNotifications

/// Локальные уведомления (без сервера): продление плашки, «ты ещё на смене?», срок подписи.
final class NotificationScheduler {
    static let shared = NotificationScheduler()
    static let refreshID = "activity-refresh"
    static let longShiftID = "long-shift"
    static let signingID = "signing-expiry"

    private let center = UNUserNotificationCenter.current()

    /// Спросить разрешение и дождаться ответа (если уже спрашивали, окно не появится).
    @discardableResult
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func schedule(id: String, at date: Date, title: String, body: String) {
        let interval = date.timeIntervalSinceNow
        guard interval > 1 else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    func cancel(_ id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
    }

    func scheduleRefreshReminder(at date: Date) {
        schedule(id: Self.refreshID, at: date, title: L("Открой Netto"),
                 body: L("Чтобы таймер смены остался на экране блокировки, открой приложение или нажми «Продлить»."))
    }

    func cancelRefreshReminder() {
        cancel(Self.refreshID)
    }

    func scheduleSigningReminder(expiry: Date) {
        schedule(id: Self.signingID, at: expiry.addingTimeInterval(-86_400), title: L("Подпись Netto истекает завтра"),
                 body: L("Открой AltStore и нажми Refresh All, если ПК с AltServer давно не включался."))
    }
}
