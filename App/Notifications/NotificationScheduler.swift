import Foundation
import UserNotifications

/// Локальные уведомления (без сервера): продление плашки, «ты ещё на смене?», срок подписи.
final class NotificationScheduler {
    static let shared = NotificationScheduler()
    static let refreshID = "activity-refresh"
    static let longShiftID = "long-shift"
    static let signingID = "signing-expiry"
    static let signingDayID = "signing-expiry-day"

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

    /// Два напоминания о подписи: накануне в 10:00 и в сам день в 10:00 (кончается раньше — за 3 часа).
    func scheduleSigningReminder(expiry: Date, now: Date = Date()) {
        cancel(Self.signingID)
        cancel(Self.signingDayID)
        let times = SigningReminders.times(expiry: expiry, now: now, calendar: .current)
        if let eve = times.eve {
            schedule(id: Self.signingID, at: eve, title: L("Подпись Netto истекает завтра"),
                     body: L("Открой AltStore и нажми Refresh All, если ПК с AltServer давно не включался."))
        }
        if let day = times.day {
            schedule(id: Self.signingDayID, at: day, title: L("Подпись Netto истекает в %@", Self.time(expiry)),
                     body: L("Если ещё не продлевал: открой AltStore и нажми Refresh All — иначе Netto перестанет открываться до переустановки."))
        }
    }

    private static func time(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

/// Когда напомнить про подпись: накануне в 10:00 и в сам день в 10:00 по часам телефона.
/// Подпись кончается раньше 10:30 — второе напоминание за 3 часа до конца. Прошедшее время не ставится.
enum SigningReminders {
    static func times(expiry: Date, now: Date, calendar: Calendar) -> (eve: Date?, day: Date?) {
        let expiryDay = calendar.startOfDay(for: expiry)
        let morning = calendar.date(byAdding: .hour, value: 10, to: expiryDay) ?? expiry
        let dayBefore = calendar.date(byAdding: .day, value: -1, to: morning) ?? morning
        var day = morning
        if day >= expiry.addingTimeInterval(-1800) {
            day = expiry.addingTimeInterval(-3 * 3600)
        }
        let eve: Date? = dayBefore > now && dayBefore < day ? dayBefore : nil
        return (eve, day > now ? day : nil)
    }
}
