import SwiftUI
import NettoCore

/// Полоска «из чего брутто»: начисления месяца долями суммы, цветами своих строк (синий — обычные часы, янтарный —
/// переработка, бирюзовый — проезд…). Одна и та же на «Сегодня» и на «Зарплате». Начислений нет — пустая серая дорожка.
struct GrossStripe: View {
    let lines: [PayLine]
    var height: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            let parts = Self.parts(lines)
            let total = max(parts.reduce(0) { $0 + NSDecimalNumber(decimal: $1.amount).doubleValue }, 1)
            ZStack(alignment: .leading) {
                Color(.tertiarySystemFill)
                HStack(spacing: 2) {
                    ForEach(parts) { line in
                        Palette.color(line.category)
                            .frame(width: max(2, geo.size.width * NSDecimalNumber(decimal: line.amount).doubleValue / total))
                    }
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }

    /// Строки с суммой больше нуля, в порядке показа.
    static func parts(_ lines: [PayLine]) -> [PayLine] {
        lines.filter { $0.amount > 0 }
    }
}
