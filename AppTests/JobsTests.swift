import XCTest
import NettoCore
@testable import Netto

final class JobsTests: XCTestCase {
    private var dir: URL!
    private let c = IsraelCalendar.shared

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        IsraelCalendar.use(.israel, state: nil)
        Fmt.refreshTimeZone()
        L10n.language = .ru
        Fmt.apply(language: .ru)
        Fmt.currencyCode = "ILS"
    }

    @MainActor
    private func model(_ clock: FixedClock) -> AppModel {
        AppModel(store: JSONFileStore(directory: dir), clock: clock, preferredLanguages: ["ru-RU"])
    }

    /// Смена с 8:00 до 9:00.
    @MainActor
    private func workHour(_ m: AppModel, _ clock: FixedClock, day: Int = 2) throws {
        clock.now = c.date(2026, 12, day, 8, 0)
        try m.startShift()
        clock.now = c.date(2026, 12, day, 9, 0)
        m.endShift()
    }

    @MainActor
    func testOneJobAtStart() {
        let m = model(FixedClock(c.date(2026, 12, 2, 8, 0)))
        XCTAssertEqual(m.jobs.count, 1)
        XCTAssertEqual(m.jobs[0].id, m.activeJobID)
    }

    @MainActor
    func testEachJobKeepsItsOwnShifts() throws {
        let clock = FixedClock(c.date(2026, 12, 2, 8, 0))
        let m = model(clock)
        try workHour(m, clock)
        XCTAssertEqual(m.data.shifts.count, 1)
        let first = m.activeJobID
        let second = try XCTUnwrap(m.addJob(name: "Вторая"))
        XCTAssertTrue(m.switchJob(to: second))
        XCTAssertEqual(m.data.shifts.count, 0)
        try workHour(m, clock)
        try workHour(m, clock, day: 3)
        XCTAssertEqual(m.data.shifts.count, 2)
        XCTAssertTrue(m.switchJob(to: first))
        XCTAssertEqual(m.data.shifts.count, 1)
    }

    @MainActor
    func testNewJobCopiesRateButNotShifts() throws {
        let clock = FixedClock(c.date(2026, 12, 2, 8, 0))
        let m = model(clock)
        try workHour(m, clock)
        let rate = m.data.job.hourlyRate
        let id = try XCTUnwrap(m.addJob(name: "Вторая"))
        XCTAssertTrue(m.switchJob(to: id))
        XCTAssertEqual(m.data.job.hourlyRate, rate)
        XCTAssertEqual(m.data.job.name, "Вторая")
        XCTAssertTrue(m.data.shifts.isEmpty)
    }

    @MainActor
    func testSettingsAreSharedBetweenJobs() throws {
        let m = model(FixedClock(c.date(2026, 12, 2, 8, 0)))
        var settings = m.data.settings
        settings.language = .en
        m.update(settings: settings)
        let id = try XCTUnwrap(m.addJob(name: "Вторая"))
        XCTAssertTrue(m.switchJob(to: id))
        XCTAssertEqual(m.data.settings.language, .en)
    }

    @MainActor
    func testCannotSwitchDuringOpenShift() throws {
        let clock = FixedClock(c.date(2026, 12, 2, 8, 0))
        let m = model(clock)
        let id = try XCTUnwrap(m.addJob(name: "Вторая"))
        try m.startShift()
        XCTAssertFalse(m.switchJob(to: id))
        XCTAssertNotEqual(m.activeJobID, id)
    }

    @MainActor
    func testJobsSurviveRestart() throws {
        let clock = FixedClock(c.date(2026, 12, 2, 8, 0))
        let m = model(clock)
        try workHour(m, clock)
        let id = try XCTUnwrap(m.addJob(name: "Вторая"))
        XCTAssertTrue(m.switchJob(to: id))
        m.flush()
        let again = model(clock)
        XCTAssertEqual(again.jobs.count, 2)
        XCTAssertEqual(again.activeJobID, id)
        XCTAssertTrue(again.data.shifts.isEmpty)
    }

    @MainActor
    func testRenameActiveChangesDataAndList() {
        let m = model(FixedClock(c.date(2026, 12, 2, 8, 0)))
        m.renameJob(m.activeJobID, to: "Маскорет")
        XCTAssertEqual(m.data.job.name, "Маскорет")
        XCTAssertEqual(m.jobs[0].name, "Маскорет")
    }

    @MainActor
    func testRenameInactiveKeepsActiveData() throws {
        let m = model(FixedClock(c.date(2026, 12, 2, 8, 0)))
        let name = m.data.job.name
        let id = try XCTUnwrap(m.addJob(name: "Вторая"))
        m.renameJob(id, to: "Третья")
        XCTAssertEqual(m.data.job.name, name)
        XCTAssertEqual(m.jobs.last?.name, "Третья")
    }

    @MainActor
    func testDeleteJob() throws {
        let m = model(FixedClock(c.date(2026, 12, 2, 8, 0)))
        XCTAssertFalse(m.deleteJob(m.activeJobID))
        let first = m.activeJobID
        let id = try XCTUnwrap(m.addJob(name: "Вторая"))
        XCTAssertTrue(m.switchJob(to: id))
        XCTAssertTrue(m.deleteJob(id))
        XCTAssertEqual(m.activeJobID, first)
        XCTAssertEqual(m.jobs.count, 1)
    }

    @MainActor
    func testEmptyNameIsRejected() {
        let m = model(FixedClock(c.date(2026, 12, 2, 8, 0)))
        XCTAssertNil(m.addJob(name: "   "))
        XCTAssertEqual(m.jobs.count, 1)
    }
}
