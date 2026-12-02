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
}
