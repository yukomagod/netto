import XCTest
@testable import NettoCore

final class JobCatalogTests: XCTestCase {
    private var base: URL!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: base)
    }

    func testFreshCatalogHasOneJobInBase() {
        let catalog = JobCatalog(base: base)
        XCTAssertEqual(catalog.jobs.count, 1)
        XCTAssertEqual(catalog.store(for: catalog.activeID).directory, base)
        XCTAssertFalse(FileManager.default.fileExists(atPath: base.appendingPathComponent("jobs.json").path))
    }

    func testAddedJobGetsOwnFolderAndSurvivesReload() {
        let catalog = JobCatalog(base: base)
        let added = catalog.add(name: "Второе")
        XCTAssertEqual(catalog.store(for: added.id).directory,
                       base.appendingPathComponent("jobs").appendingPathComponent(added.id.uuidString))
        let again = JobCatalog(base: base)
        XCTAssertEqual(again.jobs.count, 2)
        XCTAssertEqual(again.jobs.last?.name, "Второе")
    }

    func testActiveAndRenameArePersisted() {
        let catalog = JobCatalog(base: base)
        let added = catalog.add(name: "Второе")
        catalog.setActive(added.id)
        catalog.rename(added.id, to: "Новое")
        let again = JobCatalog(base: base)
        XCTAssertEqual(again.activeID, added.id)
        XCTAssertEqual(again.jobs.last?.name, "Новое")
    }

    func testLastJobCannotBeRemoved() {
        let catalog = JobCatalog(base: base)
        XCTAssertFalse(catalog.remove(catalog.activeID))
        XCTAssertEqual(catalog.jobs.count, 1)
    }

    func testRemovingActiveJobDeletesFolderAndPicksAnother() throws {
        let catalog = JobCatalog(base: base)
        let first = catalog.activeID
        let added = catalog.add(name: "Второе")
        catalog.setActive(added.id)
        let folder = catalog.store(for: added.id).directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertTrue(catalog.remove(added.id))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(catalog.activeID, first)
        XCTAssertEqual(catalog.jobs.count, 1)
    }

    func testRemovingFirstJobDeletesItsDataFilesOnly() throws {
        let catalog = JobCatalog(base: base)
        let first = catalog.activeID
        let added = catalog.add(name: "Второе")
        try catalog.store(for: first).save(AppData(job: JobRules(hourlyRate: 35.40)))
        try catalog.store(for: added.id).save(AppData(job: JobRules(hourlyRate: 40)))
        XCTAssertTrue(catalog.remove(first))
        XCTAssertFalse(FileManager.default.fileExists(atPath: base.appendingPathComponent("data.json").path))
        XCTAssertNotNil(catalog.store(for: added.id).load())
        XCTAssertEqual(JobCatalog(base: base).jobs, [added])
    }

    func testBrokenIndexFallsBackToOneJob() throws {
        try Data("не json".utf8).write(to: base.appendingPathComponent("jobs.json"))
        let catalog = JobCatalog(base: base)
        XCTAssertEqual(catalog.jobs.count, 1)
        XCTAssertEqual(catalog.store(for: catalog.activeID).directory, base)
    }
}
