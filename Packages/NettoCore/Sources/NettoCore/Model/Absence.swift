import Foundation

/// Что за день без работы.
public enum AbsenceKind: String, Codable, CaseIterable, Sendable {
    case vacation
    case sick
}

/// Отмеченный день отпуска или болезни. `day` — начало дня в календаре страны.
public struct Absence: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var day: Date
    public var kind: AbsenceKind
    public var note: String

    public init(id: UUID = UUID(), day: Date, kind: AbsenceKind, note: String = "") {
        self.id = id
        self.day = day
        self.kind = kind
        self.note = note
    }

    private enum CodingKeys: String, CodingKey {
        case id, day, kind, note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        day = try c.decode(Date.self, forKey: .day)
        kind = try c.decode(AbsenceKind.self, forKey: .kind)
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
    }
}
