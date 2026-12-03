import ActivityKit
import AppIntents
import SwiftUI

/// Плашка поездки на экране блокировки и в Dynamic Island. Время тикает силами iOS;
/// км и деньги приложение обновляет само, пока идёт поездка (раз в 20 секунд).
struct TripActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// «19 км».
        var kmText: String
        /// Деньги по км сейчас: «0,00 ₪».
        var moneyText: String
        /// Почему столько: сколько до порога или формула.
        var hint: String
    }

    var start: Date
    /// Язык приложения (`AppLanguage.rawValue`): расширение плашки не видит настройки приложения.
    var language: String?
}

/// «Закончить поездку» с экрана блокировки. iOS выполняет её в процессе приложения, не открывая его.
struct FinishTripIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Закончить поездку"

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await TripActions.finish()
        #endif
        return .result()
    }
}

/// Вид плашки поездки — для расширения и превью в приложении. Фон тёмный, текст белый.
struct TripLockScreenView: View {
    let attributes: TripActivityAttributes
    let state: TripActivityAttributes.ContentState

    var body: some View {
        let _ = L10n.apply(code: attributes.language)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "car.fill")
                    .foregroundStyle(.blue)
                Text(L("Поездка"))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(timerInterval: attributes.start...Date.distantFuture, countsDown: false)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 96, alignment: .trailing)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(state.kmText)
                    .font(.system(size: 34, weight: .bold).monospacedDigit())
                Spacer()
                Text(state.moneyText)
                    .font(.title3.weight(.semibold).monospacedDigit())
            }
            Text(state.hint)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(2)
            Button(intent: FinishTripIntent()) {
                Label(L("Закончить поездку"), systemImage: "flag.checkered")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
        }
        .padding(16)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .languageEnvironment()
    }
}

#if !WIDGET_EXTENSION
/// Кнопка плашки: закончить поездку, сразу сохранить и убрать плашку.
@MainActor
enum TripActions {
    static func finish() async {
        AppModel.bootstrap()
        // Приложение могли запустить ради кнопки: сначала вернуть идущую поездку.
        TripTracker.shared.resumeIfNeeded()
        TripTracker.shared.finish()
        AppModel.shared.flush()
        await TripActivityController.end()
    }
}
#endif
