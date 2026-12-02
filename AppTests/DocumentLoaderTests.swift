import XCTest
import NettoCore
@testable import Netto

/// Файлы из других приложений: кодировки таблиц (I6) и копии «Открыть в Netto» в Documents/Inbox (I7).
final class DocumentLoaderTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    /// Windows-1255 (иврит) не принимается за UTF-16 без метки.
    func testHebrewWindows1255() throws {
        let text = "משמרת 12.11.2026 08:00 17:00"
        let data = try XCTUnwrap(text.data(using: DocumentLoader.hebrew))
        XCTAssertEqual(DocumentLoader.text(data), text)
    }

    /// Windows-1251 (кириллица) — не иврит и не UTF-16.
    func testCyrillicWindows1251() throws {
        let text = "Смена 12.11.2026 08:00 17:00"
        let data = try XCTUnwrap(text.data(using: .windowsCP1251))
        XCTAssertEqual(DocumentLoader.text(data), text)
    }

    /// UTF-16 — только с меткой BOM.
    func testUTF16WithByteOrderMark() throws {
        let text = "12.11.2026;08:00;17:00"
        var data = Data([0xFF, 0xFE])
        data.append(try XCTUnwrap(text.data(using: .utf16LittleEndian)))
        XCTAssertEqual(DocumentLoader.text(data), text)
    }

    /// Копия в Inbox удаляется после чтения, а файл из другого места — нет.
    func testInboxCopyIsDeletedAfterReading() throws {
        let inbox = dir.appendingPathComponent("Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let copy = inbox.appendingPathComponent("shifts.csv")
        try "12.11.2026;08:00;17:00".write(to: copy, atomically: true, encoding: .utf8)
        XCTAssertEqual(try DocumentLoader.takeIncoming(copy, inbox: inbox), .text("12.11.2026;08:00;17:00"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))

        let outside = dir.appendingPathComponent("mine.csv")
        try "12.11.2026;08:00;17:00".write(to: outside, atomically: true, encoding: .utf8)
        _ = try DocumentLoader.takeIncoming(outside, inbox: inbox)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
    }

    /// Нечитаемая копия тоже удаляется, а ошибка — понятная.
    func testUnreadableInboxCopyIsDeletedToo() throws {
        let inbox = dir.appendingPathComponent("Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let copy = inbox.appendingPathComponent("empty.csv")
        try Data().write(to: copy)
        XCTAssertThrowsError(try DocumentLoader.takeIncoming(copy, inbox: inbox)) { error in
            XCTAssertEqual(error as? ClaudeError, .unsupportedFile)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
    }

    /// Оставшиеся копии убираются целиком.
    func testPurgeEmptiesInbox() throws {
        let inbox = dir.appendingPathComponent("Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        try "a".write(to: inbox.appendingPathComponent("a.csv"), atomically: true, encoding: .utf8)
        try "b".write(to: inbox.appendingPathComponent("b.pdf"), atomically: true, encoding: .utf8)
        DocumentLoader.purgeInbox(inbox)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: inbox.path), [])
    }

    /// Слишком большой файл — понятная ошибка до чтения в память.
    func testTooLargeFileIsRefused() throws {
        let file = dir.appendingPathComponent("big.csv")
        try String(repeating: "12.11.2026;08:00;17:00\n", count: 10).write(to: file, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try DocumentLoader.load(from: file, maxBytes: 50)) { error in
            XCTAssertEqual(error as? ClaudeError, .tooLarge)
        }
        XCTAssertNoThrow(try DocumentLoader.load(from: file))
    }
}
