import AppIntents
import Foundation

/// Кнопки на экране блокировки. iOS выполняет их в процессе приложения, не открывая его.

struct ToggleBreakIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Перерыв"

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await MainActor.run {
            AppModel.bootstrap()
            AppModel.shared.toggleBreak()
            AppModel.shared.flush()
            LiveActivityController.shared.sync(model: AppModel.shared)
        }
        #endif
        return .result()
    }
}

struct EndShiftIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Закончить смену"

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await MainActor.run {
            AppModel.bootstrap()
            AppModel.shared.endShift()
            AppModel.shared.flush()
            LiveActivityController.shared.sync(model: AppModel.shared)
        }
        #endif
        return .result()
    }
}

struct ExtendActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Продлить таймер"

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await MainActor.run {
            AppModel.bootstrap()
            LiveActivityController.shared.restart(model: AppModel.shared)
        }
        #endif
        return .result()
    }
}
