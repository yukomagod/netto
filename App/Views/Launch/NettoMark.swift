import SwiftUI

/// Знак Netto: кольцо из сегментов категорий (синий → янтарный → оранжевый) и знак валюты страны в центре
/// (₪ ₴ £ $ — как на значке). `drawn` запускает прорисовку сегментов по очереди, `showMark` — появление знака с пружиной.
struct NettoMark: View {
    var drawn: Bool
    var showMark: Bool
    var symbol: String = "₪"
    var lineWidth: CGFloat = 14

    private let segments: [(from: CGFloat, to: CGFloat, color: Color, delay: Double, duration: Double)] = [
        (0, 0.6, Palette.base, 0, 0.45),
        (0.6, 0.85, Palette.ot1, 0.38, 0.25),
        (0.85, 1, Palette.ot2, 0.58, 0.2)
    ]

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color(.systemGray5), lineWidth: lineWidth)
            ForEach(0..<segments.count, id: \.self) { index in
                let segment = segments[index]
                Circle()
                    .trim(from: segment.from, to: drawn ? segment.to : segment.from)
                    .stroke(segment.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: segment.duration).delay(segment.delay), value: drawn)
            }
            Text(symbol)
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .scaleEffect(showMark ? 1 : 0.6)
                .opacity(showMark ? 1 : 0)
        }
    }
}
