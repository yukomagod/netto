import Foundation

/// Одно место работы в списке.
public struct JobEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String

    public init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

/// Список мест работы. У каждой работы свои данные в своей папке.
/// Самая первая работа живёт прямо в `base` (там, где данные лежали до появления списка), остальные —
/// в `base/jobs/<id>`. Пока работа одна, `jobs.json` не создаётся.
public final class JobCatalog {
    /// Постоянный id первой работы: ею становится существующая папка данных.
    public static let firstID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    private struct Index: Codable {
        var jobs: [JobEntry]
        var active: UUID
    }

    private let base: URL
    public private(set) var jobs: [JobEntry]
    public private(set) var activeID: UUID

    private var indexURL: URL { base.appendingPathComponent("jobs.json") }

    public init(base: URL) {
        self.base = base
        if let bytes = try? Data(contentsOf: base.appendingPathComponent("jobs.json")),
           let index = try? JSONDecoder().decode(Index.self, from: bytes),
           !index.jobs.isEmpty {
            jobs = index.jobs
            activeID = index.jobs.contains { $0.id == index.active } ? index.active : index.jobs[0].id
        } else {
            jobs = [JobEntry(id: Self.firstID, name: "")]
            activeID = Self.firstID
        }
    }

    public func store(for id: UUID) -> JSONFileStore {
        if id == Self.firstID { return JSONFileStore(directory: base) }
        return JSONFileStore(directory: base.appendingPathComponent("jobs", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true))
    }

    @discardableResult
    public func add(name: String) -> JobEntry {
        let entry = JobEntry(id: UUID(), name: name)
        jobs.append(entry)
        persist()
        return entry
    }

    public func rename(_ id: UUID, to name: String) {
        guard let index = jobs.firstIndex(where: { $0.id == id }), jobs[index].name != name else { return }
        jobs[index].name = name
        // Единственная работа без файла-списка: имя хранится в её данных, список не нужен.
        if jobs.count > 1 || FileManager.default.fileExists(atPath: indexURL.path) { persist() }
    }

    public func setActive(_ id: UUID) {
        guard jobs.contains(where: { $0.id == id }), id != activeID else { return }
        activeID = id
        persist()
    }

    /// Удаляет работу вместе с её данными. Последнюю удалить нельзя.
    @discardableResult
    public func remove(_ id: UUID) -> Bool {
        guard jobs.count > 1, let index = jobs.firstIndex(where: { $0.id == id }) else { return false }
        let fm = FileManager.default
        if id == Self.firstID {
            for name in ["data.json", "data.1.json", "data.2.json", "data.3.json"] {
                try? fm.removeItem(at: base.appendingPathComponent(name))
            }
        } else {
            try? fm.removeItem(at: store(for: id).directory)
        }
        jobs.remove(at: index)
        if activeID == id { activeID = jobs[0].id }
        persist()
        return true
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        guard let bytes = try? JSONEncoder().encode(Index(jobs: jobs, active: activeID)) else { return }
        try? bytes.write(to: indexURL, options: .atomic)
    }
}
