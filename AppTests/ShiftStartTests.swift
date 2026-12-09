import XCTest
import NettoCore
@testable import Netto

final class ShiftStartTests: XCTestCase {
    var dir: URL!
    let c = IsraelCalendar.shared

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    @MainActor
    func testShiftStartsAtTheSecondOfThePress() throws {
        let t = c.date(2026, 12, 2, 8, 0).addingTimeInterval(37)
        let clock = FixedClock(t)
        let m = AppModel(store: JSONFileStore(directory: dir), clock: clock, preferredLanguages: ["ru-RU"])
        try m.startShift()
        XCTAssertEqual(m.data.shifts.last?.start, t)
    }

    @MainActor
    func testShiftUnderAMinuteIsDropped() throws {
        let t = c.date(2026, 12, 2, 8, 0).addingTimeInterval(37)
        let clock = FixedClock(t)
        let m = AppModel(store: JSONFileStore(directory: dir), clock: clock, preferredLanguages: ["ru-RU"])
        try m.startShift()
        clock.now = t.addingTimeInterval(30)
        m.endShift()
        XCTAssertTrue(m.data.shifts.isEmpty)
    }
}

extension ShiftStartTests {
    @MainActor
    func testRoundingSettingFloorsTheStartToTheStep() throws {
        let t = c.date(2026, 12, 2, 8, 7).addingTimeInterval(37)
        let m = AppModel(store: JSONFileStore(directory: dir), clock: FixedClock(t), preferredLanguages: ["ru-RU"])
        var settings = m.data.settings
        settings.shiftRoundingMinutes = 5
        m.update(settings: settings)
        try m.startShift()
        XCTAssertEqual(m.data.shifts.last?.start, c.date(2026, 12, 2, 8, 5))
    }
}
