import AppIntents
import Foundation

/// Кнопки на экране блокировки. iOS выполняет их в процессе приложения, не открывая его.
/// `perform` ждёт, пока плашка обновится: иначе iOS может усыпить приложение раньше.

struct ToggleBreakIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Перерыв"

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ShiftActions.toggleBreak()
        #endif
        return .result()
    }
}

struct EndShiftIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Закончить смену"

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ShiftActions.endShift()
        #endif
        return .result()
    }
}

struct ExtendActivityIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Продлить таймер"

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ShiftActions.extend()
        #endif
        return .result()
    }
}

#if !WIDGET_EXTENSION
/// Действия кнопок: сохранить сразу (без задержки) и дождаться обновления плашки.
@MainActor
enum ShiftActions {
    static func toggleBreak() async {
        AppModel.bootstrap()
        AppModel.shared.toggleBreak()
        AppModel.shared.flush()
        await LiveActivityController.shared.sync(model: AppModel.shared)
    }

    static func endShift() async {
        AppModel.bootstrap()
        AppModel.shared.endShift()
        AppModel.shared.flush()
        await LiveActivityController.shared.sync(model: AppModel.shared)
    }

    static func extend() async {
        AppModel.bootstrap()
        await LiveActivityController.shared.restart(model: AppModel.shared)
    }
}
#endif
