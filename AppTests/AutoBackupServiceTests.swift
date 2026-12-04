import XCTest
import NettoCore
@testable import Netto

/// Автокопия в папку: запись, 30 последних копий, «пора ли» — во временной папке вместо iCloud Drive.
final class AutoBackupServiceTests: XCTestCase {
    private let c = IsraelCalendar.shared
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("auto-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func backup() -> BackupFile {
        var data = AppData(job: JobRules(hourlyRate: 45))
        data.shifts = [Shift.manual(start: c.date(2026, 12, 1, 8, 0), end: c.date(2026, 12, 1, 16, 0), breakMinutes: 0)]
        return BackupFile(data: data, createdAt: c.date(2026, 12, 4, 18, 50))
    }

    /// Копия дня ложится в папку под своим именем и читается обычным «Восстановить из копии».
    func testWritesTodaysCopyThatRestores() throws {
        let url = try AutoBackupService.write(backup(), to: folder, now: c.date(2026, 12, 4, 18, 50), calendar: c)
        XCTAssertEqual(url.lastPathComponent, "Netto-auto-2026-12-04.json")
        let restored = try BackupFile.decode(Data(contentsOf: url))
        XCTAssertEqual(restored.data.shifts.count, 1)
    }

    /// В папке — 31 старая автокопия и ручная копия: после записи автокопий 30, ручная на месте.
    func testKeepsThirtyCopies() throws {
        for offset in 0..<31 {
            let day = try XCTUnwrap(c.calendar.date(byAdding: .day, value: offset, to: c.date(2026, 10, 1)))
            try Data("{}".utf8).write(to: folder.appendingPathComponent(AutoBackup.fileName(for: day, calendar: c)))
        }
        try Data("{}".utf8).write(to: folder.appendingPathComponent("Netto-копия-2026-11-01.json"))
        _ = try AutoBackupService.write(backup(), to: folder, now: c.date(2026, 12, 4, 18, 50), calendar: c)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(names.filter { $0.hasPrefix("Netto-auto-") }.count, 30)
        XCTAssertTrue(names.contains("Netto-копия-2026-11-01.json"))
        XCTAssertTrue(names.contains("Netto-auto-2026-12-04.json"))
    }

    /// Без папки копии нет; копии ещё не было — пора; после копии — только когда данные снова менялись.
    @MainActor
    func testDueAfterChangeOnly() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "auto-\(UUID().uuidString)"))
        let service = AutoBackupService(defaults: defaults)
        service.markChanged(at: c.date(2026, 12, 4, 9, 0))
        XCTAssertFalse(service.isDue, "без папки копии нет")
        try service.setFolder(folder)
        XCTAssertEqual(service.folderName, folder.lastPathComponent)
        XCTAssertTrue(service.isDue, "копии ещё не было")
        try service.backUpNow(backup(), now: c.date(2026, 12, 4, 10, 0))
        XCTAssertFalse(service.isDue, "после копии данные не менялись")
        service.markChanged(at: c.date(2026, 12, 4, 11, 0))
        XCTAssertTrue(service.isDue)
        XCTAssertEqual(AutoBackupService(defaults: defaults).lastBackupAt, c.date(2026, 12, 4, 10, 0),
                       "дата последней копии запоминается")
    }
}
