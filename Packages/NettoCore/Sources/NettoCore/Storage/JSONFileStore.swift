import Foundation

/// Хранение данных в одном JSON-файле с тремя резервными копиями.
/// `data.json` — текущая версия, `data.1.json` … `data.3.json` — предыдущие.
public final class JSONFileStore: @unchecked Sendable {
    public let directory: URL
    private let encoder: JSONEncoder
    private let decoder = JSONDecoder()
    private let backups = 3

    public init(directory: URL) {
        self.directory = directory
        encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
    }

    private func file(_ index: Int) -> URL {
        directory.appendingPathComponent(index == 0 ? "data.json" : "data.\(index).json")
    }

    /// Что лежит на диске.
    public enum Contents: Equatable {
        /// Файлов нет — первый запуск.
        case empty
        case loaded(AppData)
        /// Файлы есть, но ни один не читается (повреждены или от несовместимой версии).
        case unreadable
    }

    /// Первая читаемая версия: основная, затем копии по порядку.
    public func read() -> Contents {
        var anyFile = false
        for index in 0...backups {
            guard let bytes = try? Data(contentsOf: file(index)) else { continue }
            anyFile = true
            if let data = try? decoder.decode(AppData.self, from: bytes) {
                return .loaded(data)
            }
        }
        return anyFile ? .unreadable : .empty
    }

    public func load() -> AppData? {
        if case let .loaded(data) = read() { return data }
        return nil
    }

    /// Убирает нечитаемые файлы в папку `unreadable-<время>`, чтобы новые сохранения их не затёрли.
    @discardableResult
    public func quarantine(now: Date = Date()) throws -> URL {
        let fm = FileManager.default
        let folder = directory.appendingPathComponent("unreadable-\(Int(now.timeIntervalSince1970))", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for index in 0...backups where fm.fileExists(atPath: file(index).path) {
            try fm.moveItem(at: file(index), to: folder.appendingPathComponent(file(index).lastPathComponent))
        }
        return folder
    }

    public func save(_ data: AppData) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let bytes = try encoder.encode(data)
        for index in stride(from: backups - 1, through: 0, by: -1) {
            let source = file(index)
            guard fm.fileExists(atPath: source.path) else { continue }
            let target = file(index + 1)
            if fm.fileExists(atPath: target.path) {
                try fm.removeItem(at: target)
            }
            try fm.copyItem(at: source, to: target)
        }
        try bytes.write(to: file(0), options: .atomic)
    }

    /// Резервная копия в выбранное место.
    public func export(_ data: AppData, to destination: URL) throws {
        try encoder.encode(data).write(to: destination, options: .atomic)
    }
}
