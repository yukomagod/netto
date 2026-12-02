import SwiftUI

/// Анимация запуска (~1,2 с): кольцо рисуется по категориям, ₪ пружинит, «Netto» проявляется,
/// логотип улетает в заголовок. Касание пропускает. «Уменьшение движения» — простое появление.
struct LaunchView: View {
    var onFinish: () -> Void

    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    @State private var showMark = false
    @State private var showWord = false
    @State private var lift = false
    @State private var closed = 0
    @State private var finished = false

    private let segments: [(from: CGFloat, to: CGFloat, color: Color, delay: Double, duration: Double)] = [
        (0, 0.6, Palette.base, 0, 0.45),
        (0.6, 0.85, Palette.ot1, 0.38, 0.25),
        (0.85, 1, Palette.ot2, 0.58, 0.2)
    ]

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .stroke(Color(.systemGray5), lineWidth: 14)
                    ForEach(0..<segments.count, id: \.self) { index in
                        let segment = segments[index]
                        Circle()
                            .trim(from: segment.from, to: drawn ? segment.to : segment.from)
                            .stroke(segment.color, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeOut(duration: segment.duration).delay(segment.delay), value: drawn)
                    }
                    Text("₪")
                        .font(.system(size: 56, weight: .bold, design: .rounded))
                        .scaleEffect(showMark ? 1 : 0.6)
                        .opacity(showMark ? 1 : 0)
                }
                .frame(width: 150, height: 150)
                VStack(spacing: 2) {
                    Text("Netto")
                        .font(.system(size: 34, weight: .bold))
                    Text("сколько на руки — и честно ли")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .opacity(showWord ? 1 : 0)
                .offset(y: showWord ? 0 : 14)
            }
            .scaleEffect(lift ? 0.3 : 1)
            .offset(x: lift ? -150 : 0, y: lift ? -330 : 0)
            .opacity(lift ? 0 : 1)
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .sensoryFeedback(.impact(weight: .light), trigger: closed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Netto")
        .accessibilityIdentifier("launchAnimation")
        .task { await play() }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinish()
    }

    @MainActor
    private func play() async {
        if reduceMotion {
            withAnimation(.easeIn(duration: 0.25)) {
                drawn = true
                showMark = true
                showWord = true
            }
            try? await Task.sleep(for: .milliseconds(600))
            finish()
            return
        }
        drawn = true
        try? await Task.sleep(for: .milliseconds(350))
        withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) { showMark = true }
        try? await Task.sleep(for: .milliseconds(200))
        withAnimation(.easeOut(duration: 0.3)) { showWord = true }
        try? await Task.sleep(for: .milliseconds(250))
        closed += 1
        try? await Task.sleep(for: .milliseconds(250))
        withAnimation(.easeIn(duration: 0.35)) { lift = true }
        try? await Task.sleep(for: .milliseconds(300))
        finish()
    }
}
