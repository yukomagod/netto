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

/// Остатки отпуска и больничных из тлуша (יתרת חופשה, יתרת מחלה) на дату. От неё Netto досчитывает сам: смен
/// до неё в Netto может и не быть.
public struct LeaveOpening: Codable, Equatable, Sendable {
    /// Начало дня, на который остатки, — обычно 1-е число месяца после тлуша.
    public var date: Date
    public var vacationDays: Decimal
    public var sickDays: Decimal

    public init(date: Date, vacationDays: Decimal, sickDays: Decimal) {
        self.date = date
        self.vacationDays = vacationDays
        self.sickDays = sickDays
    }
}
