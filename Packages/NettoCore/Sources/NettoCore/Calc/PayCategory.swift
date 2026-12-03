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
    /// Отпускные за отмеченные дни отпуска.
    case vacation
    /// Больничные: 1-й день — без оплаты, 2–3-й — 50%, дальше — полностью.
    case sick
    /// Праздничные почасовому (после 3 месяцев работы).
    case holidayPay
    case travel
    case extra
}
