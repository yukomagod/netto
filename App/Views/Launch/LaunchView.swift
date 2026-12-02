import SwiftUI

/// Анимация запуска (~1,2 с): кольцо рисуется по категориям, ₪ пружинит, «Netto» проявляется,
/// логотип улетает в заголовок. Касание пропускает. «Уменьшение движения» — простое появление.
struct LaunchView: View {
    var symbol: String
    var onFinish: () -> Void

    /// `symbol` — знак валюты страны в кольце (₪ ₴ £ $).
    init(symbol: String = "₪", onFinish: @escaping () -> Void) {
        self.symbol = symbol
        self.onFinish = onFinish
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    @State private var showMark = false
    @State private var showWord = false
    @State private var lift = false
    @State private var closed = 0
    @State private var finished = false

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 18) {
                NettoMark(drawn: drawn, showMark: showMark, symbol: symbol)
                    .frame(width: 150, height: 150)
                VStack(spacing: 2) {
                    Text("Netto")
                        .font(.system(size: 34, weight: .bold))
                    Text(L("сколько на руки — и честно ли"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .opacity(showWord ? 1 : 0)
                .offset(y: showWord ? 0 : 14)
            }
            .scaleEffect(lift ? 0.3 : 1)
            .offset(x: lift ? -150 : 0, y: lift ? -330 : 0)
            VStack {
                Spacer()
                Text("Netto by yukoma")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 28)
            }
            .opacity(showWord && !lift ? 1 : 0)
            .accessibilityIdentifier("launchSignature")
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
