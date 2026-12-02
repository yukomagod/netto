import Observation
import SwiftUI

/// Подтверждение на той же кнопке: первое нажатие — кнопка спрашивает «Точно …?» и ждёт 4 секунды,
/// второе — действие. Случайное касание ничего не делает. На экране ждёт подтверждения одна кнопка.
@MainActor
@Observable
final class ConfirmState {
    /// Сколько кнопка ждёт второго нажатия. В демо (UI-тесты, скриншоты) — дольше: робот нажимает медленнее человека.
    static let window: Duration = ProcessInfo.processInfo.arguments.contains("-demoScenario") ? .seconds(30) : .seconds(4)

    /// Какая кнопка ждёт второго нажатия.
    private(set) var armed: String?
    @ObservationIgnored private var disarm: Task<Void, Never>?

    /// Нажали кнопку `key`: true — это второе нажатие, выполнять; false — первое, кнопка ждёт подтверждения.
    func confirm(_ key: String) -> Bool {
        disarm?.cancel()
        if armed == key {
            armed = nil
            return true
        }
        withAnimation(.snappy(duration: 0.2)) { armed = key }
        disarm = Task { [weak self] in
            try? await Task.sleep(for: Self.window)
            guard !Task.isCancelled else { return }
            withAnimation(.snappy(duration: 0.2)) { self?.armed = nil }
        }
        return false
    }

    func isArmed(_ key: String) -> Bool {
        armed == key
    }
}
