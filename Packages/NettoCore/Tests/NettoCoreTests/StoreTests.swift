import XCTest
@testable import NettoCore

final class StoreTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func sample(_ n: Int) -> AppData {
        let c = IsraelCalendar.shared
        var data = AppData(job: JobRules(hourlyRate: Decimal(40 + n)))
        data.shifts = [Shift.manual(start: c.date(2026, 11, n, 8, 0), end: c.date(2026, 11, n, 16, 0), breakMinutes: 0)]
        return data
    }

    func testRoundTrip() throws {
        let store = JSONFileStore(directory: dir)
        let data = sample(1)
        try store.save(data)
        XCTAssertEqual(store.load(), data)
    }

    func testCorruptMainFallsBackToBackup() throws {
        let store = JSONFileStore(directory: dir)
        let first = sample(1)
        let second = sample(2)
        try store.save(first)
        try store.save(second)
        try "{oops".write(to: dir.appendingPathComponent("data.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual(store.load(), first)
    }

    func testKeepsThreeBackups() throws {
        let store = JSONFileStore(directory: dir)
        for n in 1...5 {
            try store.save(sample(n))
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasSuffix(".json") }
            .sorted()
        XCTAssertEqual(files, ["data.1.json", "data.2.json", "data.3.json", "data.json"])
    }

    func testUnreadableFilesAreNotAFirstLaunch() throws {
        let store = JSONFileStore(directory: dir)
        XCTAssertEqual(store.read(), .empty)
        try "{oops".write(to: dir.appendingPathComponent("data.json"), atomically: true, encoding: .utf8)
        XCTAssertEqual(store.read(), .unreadable)
    }

    func testQuarantineKeepsUnreadableFiles() throws {
        let store = JSONFileStore(directory: dir)
        try "{oops".write(to: dir.appendingPathComponent("data.json"), atomically: true, encoding: .utf8)
        let folder = try store.quarantine(now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(store.read(), .empty)
        for n in 1...5 {
            try store.save(sample(n))
        }
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("data.json"), encoding: .utf8), "{oops")
    }

    /// Файл версии 0.1 должен читаться и дальше: новые поля — только с значениями по умолчанию.
    func testVersion01FileStillLoads() throws {
        try Self.version01.write(to: dir.appendingPathComponent("data.json"), atomically: true, encoding: .utf8)
        guard case let .loaded(data) = JSONFileStore(directory: dir).read() else {
            return XCTFail("файл версии 0.1 не прочитался")
        }
        XCTAssertEqual(data.job.name, "Склад")
        XCTAssertEqual(data.job.hourlyRate, 45)
        XCTAssertEqual(data.job.overtimeTiers, OvertimeTier.law)
        XCTAssertEqual(data.shifts.count, 1)
        XCTAssertEqual(data.shifts[0].closedBreakMinutes, 30)
        XCTAssertTrue(data.settings.onboardingDone)
        XCTAssertEqual(data.settings.earningsDisplay, .perSecond)
    }

    static let version01 = """
    {
      "schemaVersion": 1,
      "job": {
        "name": "Склад",
        "hourlyRate": 45,
        "restWindow": {"fixed": {"fridayFromMinute": 960, "saturdayToMinute": 1140}},
        "holidaysAsRest": true,
        "nightRule": true,
        "weeklyOvertime": true,
        "hashlamaMinMinutes": 0,
        "travel": {"perWorkDay": {"_0": 22.6}},
        "overtimeTiers": [{"afterMinutes": 516, "percent": 125}, {"afterMinutes": 636, "percent": 150}],
        "percents": {"base": 100, "rest": 150, "restOt1": 175, "restOt2": 200},
        "hadPensionFundBefore": false,
        "dailyGoal": {"hours": {"minutes": 516}}
      },
      "tax": {"creditPoints": 2.25, "pensionEmployeePercent": 6, "kerenEmployeePercent": 0, "applyIsraeliTax": true},
      "shifts": [{
        "id": "7C0E8C52-4F1D-4F43-9A51-2B9E1D1A0C11",
        "start": 816238800,
        "end": 816271200,
        "breaks": [{"start": 816253200, "end": 816255000}],
        "note": "",
        "source": "manual",
        "updatedAt": 816271200
      }],
      "extras": [],
      "settings": {"currencyCode": "ILS", "onboardingDone": true}
    }
    """

    /// Файл есть, но сейчас не открывается (телефон ещё не разблокирован после включения): это не «первый запуск»
    /// и не «повреждён» — Netto его не трогает и не затирает.
    func testFileThatCannotBeOpenedIsLocked() throws {
        let store = JSONFileStore(directory: dir)
        try store.save(sample(1))
        let file = dir.appendingPathComponent("data.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        XCTAssertEqual(store.read(), .locked)
    }
}
