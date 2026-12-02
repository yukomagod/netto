import Foundation
import Observation
import NettoCore

/// Срок бесплатной подписи (7 дней) из embedded.mobileprovision: плашка за 2 дня, уведомление за сутки.
@Observable
@MainActor
final class SigningMonitor {
    static var shared: SigningMonitor!

    let expiresAt: Date?
    @ObservationIgnored private let clock: Clock

    init(profileData: Data?, clock: Clock) {
        expiresAt = profileData.flatMap { ProvisioningProfile.expirationDate(fromMobileProvision: $0) }
        self.clock = clock
    }

    var daysLeft: Int? {
        guard let expiresAt else { return nil }
        return max(0, Int((expiresAt.timeIntervalSince(clock.now) / 86_400).rounded(.down)))
    }

    var showBanner: Bool {
        guard let daysLeft else { return false }
        return daysLeft <= 2
    }

    func scheduleReminder(using scheduler: NotificationScheduler) {
        guard let expiresAt else { return }
        scheduler.scheduleSigningReminder(expiry: expiresAt)
    }
}
