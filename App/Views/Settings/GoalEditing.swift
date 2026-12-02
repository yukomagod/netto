import Foundation
import NettoCore

/// Цель дня в настройках: свои значения для часов и для суммы. Переключение «часы ↔ ₪» возвращает
/// последнюю свою цель, а не значение по закону; «По закону» — только отдельной кнопкой.
enum GoalEditing {
    /// Норма Израиля — 8:36 (кнопка «Как по закону — 8:36»).
    static let lawMinutes = 516
    static let defaultMoney: Decimal = 400

    static func useMoney(_ money: Bool, job: inout JobRules, settings: inout AppSettings) {
        remember(job.dailyGoal, in: &settings)
        job.dailyGoal = money
            ? .money(settings.lastGoalMoney ?? defaultMoney)
            : .hours(minutes: settings.lastGoalMinutes ?? job.jurisdiction.lawDayMinutes)
    }

    static func set(minutes: Int, job: inout JobRules, settings: inout AppSettings) {
        job.dailyGoal = .hours(minutes: minutes)
        settings.lastGoalMinutes = minutes
    }

    static func set(money: Decimal, job: inout JobRules, settings: inout AppSettings) {
        job.dailyGoal = .money(money)
        settings.lastGoalMoney = money
    }

    private static func remember(_ goal: DailyGoal, in settings: inout AppSettings) {
        switch goal {
        case let .hours(minutes): settings.lastGoalMinutes = minutes
        case let .money(value): settings.lastGoalMoney = value
        }
    }
}
