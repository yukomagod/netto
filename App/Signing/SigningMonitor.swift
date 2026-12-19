import Foundation
import Observation
import NettoCore

/// Срок бесплатной подписи (7 дней) из embedded.mobileprovision: плашка за 2 дня, напоминания накануне и в день.
@Observable
@MainActor
final class SigningMonitor {
    static var shared: SigningMonitor!

    let expiresAt: Date?
    /// Когда сверялись с часами: обновляется при каждом открытии приложения, от него считаются дни плашки.
    private(set) var checkedAt: Date
    /// Срок подписи, про который нажали «Обновил в AltStore»: для него плашки и напоминаний больше нет.
    /// Настоящее обновление меняет срок — тогда отметка перестаёт действовать сама.
    private(set) var acknowledgedExpiry: Date?
    @ObservationIgnored private let clock: Clock
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let defaults: UserDefaults
    private(set) var acknowledgedAt: Date?
    private static let acknowledgedKey = "signingAcknowledgedExpiry"
    private static let acknowledgedAtKey = "signingAcknowledgedAt"
    /// Отметка живёт сутки: если подпись на деле не обновили (срок прежний), плашка и напоминания вернутся сами.
    static let acknowledgementLifetime: TimeInterval = 24 * 3600

    init(profileData: Data?, clock: Clock, calendar: Calendar = .current, defaults: UserDefaults = .standard) {
        expiresAt = profileData.flatMap { ProvisioningProfile.expirationDate(fromMobileProvision: $0) }
        self.clock = clock
        self.calendar = calendar
        self.defaults = defaults
        checkedAt = clock.now
        acknowledgedExpiry = defaults.object(forKey: Self.acknowledgedKey) as? Date
        acknowledgedAt = defaults.object(forKey: Self.acknowledgedAtKey) as? Date
    }

    var isAcknowledged: Bool {
        guard let expiresAt, let acknowledgedExpiry, let acknowledgedAt else { return false }
        return abs(acknowledgedExpiry.timeIntervalSince(expiresAt)) < 1
            && clock.now.timeIntervalSince(acknowledgedAt) < Self.acknowledgementLifetime
    }

    /// Сколько календарных дней до конца подписи: 0 — сегодня, 1 — завтра (даже если до конца меньше суток).
    var daysLeft: Int? {
        guard let expiresAt else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: checkedAt),
                                           to: calendar.startOfDay(for: expiresAt)).day ?? 0
        return max(0, days)
    }

    var showBanner: Bool {
        guard let daysLeft, !isAcknowledged else { return false }
        return daysLeft <= 2
    }

    /// «Обновил в AltStore»: плашка уходит, пока срок подписи прежний.
    func acknowledge() {
        guard let expiresAt else { return }
        acknowledgedExpiry = expiresAt
        acknowledgedAt = clock.now
        defaults.set(expiresAt, forKey: Self.acknowledgedKey)
        defaults.set(clock.now, forKey: Self.acknowledgedAtKey)
    }

    /// То же и с напоминанием: старые отменяются, новое — накануне конца новой подписи (7 дней от нажатия).
    /// Как только приложение откроют с настоящим новым сроком, напоминания встанут по нему.
    func markUpdated(using scheduler: NotificationScheduler) {
        acknowledge()
        scheduler.scheduleSigningReminder(expiry: clock.now.addingTimeInterval(7 * 24 * 3600))
    }

    /// При каждом открытии: свериться с часами (плашка) и переставить напоминания на срок этой подписи.
    func scheduleReminder(using scheduler: NotificationScheduler) {
        checkedAt = clock.now
        guard let expiresAt, !isAcknowledged else { return }
        Task {
            // Напоминание нужно и тем, кто ещё не запускал смену с таймером (там спрашивается разрешение).
            await scheduler.requestPermission()
            scheduler.scheduleSigningReminder(expiry: expiresAt)
        }
    }
}
