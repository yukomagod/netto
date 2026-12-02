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

    /// Первая читаемая версия: основная, затем копии по порядку.
    public func load() -> AppData? {
        for index in 0...backups {
            if let bytes = try? Data(contentsOf: file(index)),
               let data = try? decoder.decode(AppData.self, from: bytes) {
                return data
            }
        }
        return nil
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
