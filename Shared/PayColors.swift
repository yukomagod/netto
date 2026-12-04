import SwiftUI
import NettoCore

/// Цвета начислений — одни для приложения и для плашки на экране блокировки (расширение не видит `Palette`):
/// синий — обычные часы, янтарный — первая переработка, оранжевый — вторая, фиолетовый — шабат и праздники…
enum PayColors {
    static let blue = color(hex(.base))
    /// Кнопка ждёт второго нажатия («Точно закончить?») — как в приложении.
    static let armed = color(hex(.ot125))

    static func hex(_ category: PayCategory) -> UInt32 {
        switch category {
        case .base, .hashlama: return 0x3B82F6
        case .ot125: return 0xF59E0B
        case .ot150: return 0xEA580C
        case .rest150, .rest175, .rest200: return 0xA855F7
        case .nightBonus: return 0x6366F1
        case .vacation, .holidayPay: return 0x16A34A
        case .sick: return 0xEC4899
        case .travel: return 0x14B8A6
        case .extra: return 0x64748B
        }
    }

    static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }
}
