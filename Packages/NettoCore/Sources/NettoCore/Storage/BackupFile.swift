import Foundation

/// Почему файл не подошёл как резервная копия.
public enum BackupError: Error, Equatable, Sendable {
    /// Не JSON, не копия Netto или данные внутри не читаются.
    case notBackup
    /// Копия из более новой версии Netto: формат с таким номером здесь ещё не знают.
    case newerVersion(Int)
}

/// Резервная копия: все данные приложения (`AppData`) и версия формата — один JSON-файл.
/// Ключ Claude сюда не попадает: он лежит в связке ключей, а не в `AppData`.
public struct BackupFile: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let marker = "netto-backup"

    public var format: String
    public var formatVersion: Int
    /// Когда сделана копия; у файла данных без обёртки даты нет.
    public var createdAt: Date?
    public var appVersion: String?
    public var data: AppData

    public init(data: AppData, createdAt: Date?) {
        format = Self.marker
        formatVersion = Self.currentVersion
        self.createdAt = createdAt
        appVersion = NettoCore.version
        self.data = data
    }

    /// JSON копии: с отступами и постоянным порядком ключей — файл можно открыть и прочитать глазами.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(self)
    }

    private struct Header: Decodable {
        var format: String?
        var formatVersion: Int?
    }

    /// Проверить и прочитать файл копии. Подходит и «голый» файл данных Netto (без обёртки копии).
    public static func decode(_ bytes: Data) throws -> BackupFile {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: bytes) else { throw BackupError.notBackup }
        guard let format = header.format else {
            guard let data = try? decoder.decode(AppData.self, from: bytes) else { throw BackupError.notBackup }
            return BackupFile(data: data, createdAt: nil)
        }
        guard format == marker, let version = header.formatVersion, version >= 1 else { throw BackupError.notBackup }
        guard version <= currentVersion else { throw BackupError.newerVersion(version) }
        guard let backup = try? decoder.decode(BackupFile.self, from: bytes) else { throw BackupError.notBackup }
        return backup
    }

    /// Имя файла копии: `Netto-копия-ГГГГ-ММ-ДД` (`word` — слово «копия» на языке приложения), без расширения.
    public static func fileName(word: String = "копия", date: Date, calendar: IsraelCalendar = .shared) -> String {
        let parts = calendar.calendar.dateComponents([.year, .month, .day], from: date)
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return "Netto-\(word)-\(parts.year ?? 0)-\(two(parts.month ?? 0))-\(two(parts.day ?? 0))"
    }
}
