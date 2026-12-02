import Foundation

/// Категории строк начислений, в порядке показа.
public enum PayCategory: String, Codable, CaseIterable, Sendable {
    case base
    case ot125
    case ot150
    case rest150
    case rest175
    case rest200
    /// Надбавка за ночные часы сверх обычной оплаты (Украина: +20%).
    case nightBonus
    case hashlama
    case travel
    case extra
}
