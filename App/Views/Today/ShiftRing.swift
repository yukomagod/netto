import SwiftUI

/// Кольцо дня: заполнение до цели, окрашенное по категориям отработанного времени.
struct ShiftRing<Center: View>: View {
    let arcs: [TodayStatus.Arc]
    /// 0…1 — множитель для анимации появления.
    let reveal: Double
    var lineWidth: CGFloat = 12
    /// Перерыв: кольцо серое — время не идёт.
    var paused = false
    @ViewBuilder var center: Center

    var body: some View {
        ZStack {
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.15), lineWidth: lineWidth)
                ForEach(arcs) { arc in
                    Circle()
                        .trim(from: arc.start * reveal, to: arc.end * reveal)
                        .stroke(arc.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                        .rotationEffect(.degrees(-90))
                }
            }
            .saturation(paused ? 0 : 1)
            .opacity(paused ? 0.6 : 1)
            // Кольцо — как часы: по часовой стрелке и в иврите.
            .environment(\.layoutDirection, .leftToRight)
            center
        }
    }
}
