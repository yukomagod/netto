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
    @ObservationIgnored private let clock: Clock
    @ObservationIgnored private let calendar: Calendar

    init(profileData: Data?, clock: Clock, calendar: Calendar = .current) {
        expiresAt = profileData.flatMap { ProvisioningProfile.expirationDate(fromMobileProvision: $0) }
        self.clock = clock
        self.calendar = calendar
        checkedAt = clock.now
    }

    /// Сколько календарных дней до конца подписи: 0 — сегодня, 1 — завтра (даже если до конца меньше суток).
    var daysLeft: Int? {
        guard let expiresAt else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: checkedAt),
                                           to: calendar.startOfDay(for: expiresAt)).day ?? 0
        return max(0, days)
    }

    var showBanner: Bool {
        guard let daysLeft else { return false }
        return daysLeft <= 2
    }

    /// При каждом открытии: свериться с часами (плашка) и переставить напоминания на срок этой подписи.
    func scheduleReminder(using scheduler: NotificationScheduler) {
        checkedAt = clock.now
        guard let expiresAt else { return }
        Task {
            // Напоминание нужно и тем, кто ещё не запускал смену с таймером (там спрашивается разрешение).
            await scheduler.requestPermission()
            scheduler.scheduleSigningReminder(expiry: expiresAt)
        }
    }
}
