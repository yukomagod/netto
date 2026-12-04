import XCTest
@testable import NettoCore

/// Автокопия в папку iCloud Drive: имя файла, какие старые копии удалить, пора ли копировать.
final class AutoBackupTests: XCTestCase {
    private let c = IsraelCalendar.shared

    func testFileNameIsDated() {
        XCTAssertEqual(AutoBackup.fileName(for: c.date(2026, 12, 4, 18, 50), calendar: c), "Netto-auto-2026-12-04.json")
    }

    /// Удаляются только свои старые автокопии — и незагруженные из iCloud тоже; ручные копии и чужие файлы — нет.
    func testRemovesOnlyOldestOwnCopies() throws {
        var names = try (0..<32).map { offset -> String in
            let day = try XCTUnwrap(c.calendar.date(byAdding: .day, value: offset, to: c.date(2026, 11, 1)))
            return AutoBackup.fileName(for: day, calendar: c)
        }
        names[1] = "." + names[1] + ".icloud"
        names += ["Netto-копия-2026-11-01.json", "notes.txt"]
        XCTAssertEqual(AutoBackup.filesToRemove(names.shuffled(), keep: 30),
                       ["Netto-auto-2026-11-01.json", ".Netto-auto-2026-11-02.json.icloud"])
    }

    /// Копия нужна, если её ещё не было или данные менялись после неё.
    func testDue() {
        let ten = c.date(2026, 12, 4, 10, 0)
        XCTAssertTrue(AutoBackup.isDue(lastBackup: nil, lastChange: nil))
        XCTAssertFalse(AutoBackup.isDue(lastBackup: ten, lastChange: nil))
        XCTAssertFalse(AutoBackup.isDue(lastBackup: ten, lastChange: c.date(2026, 12, 4, 9, 0)))
        XCTAssertTrue(AutoBackup.isDue(lastBackup: ten, lastChange: c.date(2026, 12, 4, 11, 0)))
    }
}
