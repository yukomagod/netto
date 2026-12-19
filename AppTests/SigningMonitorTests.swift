import XCTest
@testable import Netto

final class SigningMonitorTests: XCTestCase {
    private func iso(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    private func profile(expiring date: String) -> Data {
        var data = Data([0x30, 0x82, 0x01])
        data.append(Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>ExpirationDate</key><date>\(date)</date></dict></plist>
        """.utf8))
        data.append(Data([0x00]))
        return data
    }

    @MainActor
    func testBanner() {
        let monitor = SigningMonitor(profileData: profile(expiring: "2026-12-09T10:00:00Z"),
                                     clock: FixedClock(iso("2026-12-07T10:00:00Z")))
        XCTAssertEqual(monitor.expiresAt, iso("2026-12-09T10:00:00Z"))
        XCTAssertEqual(monitor.daysLeft, 2)
        XCTAssertTrue(monitor.showBanner)
    }

    @MainActor
    func testNoProfile() {
        let monitor = SigningMonitor(profileData: nil, clock: FixedClock(iso("2026-12-07T10:00:00Z")))
        XCTAssertNil(monitor.expiresAt)
        XCTAssertNil(monitor.daysLeft)
        XCTAssertFalse(monitor.showBanner)
    }

    /// Напоминания о подписи: накануне в 10:00 и в день в 10:00; подпись ночью — второе за 3 часа до конца.
    func testSigningRemindersAtTenInTheMorning() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Jerusalem"))
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        let afternoon = SigningReminders.times(expiry: at(9, 16, 13), now: at(2, 16, 13), calendar: calendar)
        XCTAssertEqual(afternoon.eve, at(8, 10))
        XCTAssertEqual(afternoon.day, at(9, 10))
        let night = SigningReminders.times(expiry: at(9, 2), now: at(2, 2), calendar: calendar)
        XCTAssertEqual(night.eve, at(8, 10))
        XCTAssertEqual(night.day, at(8, 23), "подпись в 02:00 — второе напоминание в 23:00 накануне")
        let late = SigningReminders.times(expiry: at(9, 16), now: at(9, 12), calendar: calendar)
        XCTAssertNil(late.eve)
        XCTAssertNil(late.day, "10:00 уже прошло — не напоминать задним числом")
    }

    /// Плашка считает календарные дни: подпись кончается завтра — «завтра», хотя до конца меньше суток.
    @MainActor
    func testBannerCountsCalendarDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Jerusalem"))
        let data = profile(expiring: "2026-12-09T14:13:00Z")
        let evening = SigningMonitor(profileData: data, clock: FixedClock(iso("2026-12-08T15:00:00Z")), calendar: calendar)
        XCTAssertEqual(evening.daysLeft, 1)
        XCTAssertTrue(evening.showBanner)
        let early = SigningMonitor(profileData: data, clock: FixedClock(iso("2026-12-06T20:00:00Z")), calendar: calendar)
        XCTAssertEqual(early.daysLeft, 3)
        XCTAssertFalse(early.showBanner, "за 3 календарных дня — ещё без плашки")
    }

    /// «Обновил в AltStore» прячет плашку для этого срока подписи; новый срок (настоящее обновление) — снова чисто.
    @MainActor
    func testAcknowledgeHidesBannerUntilExpiryChanges() throws {
        let suite = "signing-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let clock = FixedClock(iso("2026-12-07T10:00:00Z"))
        let old = profile(expiring: "2026-12-09T10:00:00Z")
        let monitor = SigningMonitor(profileData: old, clock: clock, defaults: defaults)
        XCTAssertTrue(monitor.showBanner)
        monitor.acknowledge()
        XCTAssertFalse(monitor.showBanner)
        let reopened = SigningMonitor(profileData: old, clock: clock, defaults: defaults)
        XCTAssertTrue(reopened.isAcknowledged, "отметка переживает перезапуск")
        XCTAssertFalse(reopened.showBanner)
        clock.now = iso("2026-12-08T11:00:00Z")
        XCTAssertFalse(monitor.isAcknowledged, "через сутки отметка гаснет: подпись на деле могли не обновить")
        XCTAssertTrue(monitor.showBanner)
        clock.now = iso("2026-12-07T10:00:00Z")
        let renewed = SigningMonitor(profileData: profile(expiring: "2026-12-16T10:00:00Z"), clock: clock, defaults: defaults)
        XCTAssertFalse(renewed.isAcknowledged, "срок другой — отметка не действует")
    }
}
