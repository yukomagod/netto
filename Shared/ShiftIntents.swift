import AppIntents
import Foundation

/// Кнопки на экране блокировки. iOS выполняет их в процессе приложения, не открывая его.
/// `perform` ждёт, пока плашка обновится: иначе iOS может усыпить приложение раньше.

/// «Начать смену» без открытия приложения: в «Командах» (например, автоматизация «открыл приложение,
/// где отмечаешься на работе»), у Siri и на кнопке действия. Смена уже идёт — ничего не делает.
struct StartShiftIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Начать смену"

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        try await ShiftActions.startShift()
        #endif
        return .result()
    }
}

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

/// «Закончить» на плашке: первое нажатие спрашивает «Точно закончить?», второе в течение 30 с заканчивает смену —
/// как кнопка в приложении. В «Командах» — `EndShiftIntent`, без вопроса.
struct EndShiftOnPlateIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Закончить смену с плашки"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await ShiftActions.endShiftAsking()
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
    /// «Начать смену» из «Команд» и Siri — как кнопка на экране «Сегодня», и сразу плашка.
    static func startShift() async throws {
        AppModel.bootstrap()
        try start(in: AppModel.shared)
        await LiveActivityController.shared.sync(model: AppModel.shared)
    }

    /// Начать и сразу сохранить (приложение могут усыпить сразу после действия). Смена уже идёт — ничего;
    /// время занято записанной сменой — ошибка с понятным текстом: её покажут «Команды».
    static func start(in model: AppModel) throws {
        do {
            try model.startShift()
        } catch {
            throw ShiftIntentError(errorDescription: model.startRefusal(error))
        }
        model.flush()
    }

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

    /// С плашки: первое нажатие — вопрос на кнопке, второе (в течение `LiveActivityPlan.endConfirmWindow`) — конец смены.
    static func endShiftAsking() async {
        AppModel.bootstrap()
        let now = Date()
        guard LiveActivityPlan.endConfirmed(armedAt: LiveActivityController.shared.endArmedAt, now: now) else {
            await LiveActivityController.shared.armEnd(at: now)
            return
        }
        await endShift()
    }

    static func extend() async {
        AppModel.bootstrap()
        await LiveActivityController.shared.restart(model: AppModel.shared)
    }
}

/// Ошибка действия для «Команд» и Siri — текстом на языке приложения.
struct ShiftIntentError: LocalizedError {
    let errorDescription: String?
}
#endif
