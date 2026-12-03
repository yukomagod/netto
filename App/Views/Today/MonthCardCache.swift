import Foundation
import NettoCore

/// Месяц «вживую» для «Сегодня» и «Зарплаты»: полный расчёт месяца тяжёлый, поэтому он делается раз в минуту
/// (и сразу, если поменялись данные); каждую секунду к нему добавляется только доля идущей минуты смены.
/// Иначе пересчёт всего месяца каждую секунду занимал бы главный поток.
@MainActor
final class MonthCardCache {
    struct Live {
        /// Месяц с долей идущей минуты: в строке её ставки, в брутто и в «на руки».
        let result: MonthResult
        /// Оплачиваемые минуты с долей идущей минуты.
        let minutes: Decimal
    }

    private var minute: Int?
    private var revision: Int?
    private var month: YearMonth?
    private var result: MonthResult?
    /// Сколько стоит целая идущая минута смены и её ставка; перерыв, «по минутам» или другой месяц — 0.
    private var minuteMoney: Decimal = 0
    private var category: PayCategory?

    func live(model: AppModel, month: YearMonth, now: Date) -> Live {
        let position = now.timeIntervalSinceReferenceDate / 60
        let minute = Int(position.rounded(.down))
        let result: MonthResult
        if let cached = self.result, minute == self.minute, month == self.month, model.revision == revision {
            result = cached
        } else {
            result = model.month(month)
            let start = Date(timeIntervalSinceReferenceDate: Double(minute) * 60)
            (minuteMoney, category) = Self.runningMinute(model: model, month: month, minuteStart: start)
            self.result = result
            self.minute = minute
            self.month = month
            revision = model.revision
        }
        guard minuteMoney > 0, category != nil else { return Live(result: result, minutes: Decimal(result.paidMinutes)) }
        let share = Decimal(position - Double(minute))
        return Live(result: result.living(minuteMoney: minuteMoney * share, category: category, rules: model.data.job),
                    minutes: Decimal(result.paidMinutes) + share)
    }

    /// Месяц, в который расчёт кладёт идущую смену: месяц её рабочего дня (дня начала). Ночная смена через
    /// конец месяца остаётся в месяце начала — как в `MonthCalculator`.
    static func shiftMonth(model: AppModel) -> YearMonth? {
        guard let shift = model.activeShift else { return nil }
        return model.calendar.yearMonth(model.calendar.workDay(of: shift.start))
    }

    /// Цифры месяца `month` растут каждую секунду: «каждую секунду» в настройках, идёт смена этого месяца, не перерыв.
    static func ticks(model: AppModel, month: YearMonth) -> Bool {
        model.data.settings.earningsDisplay == .perSecond && !model.isOnBreak && shiftMonth(model: model) == month
    }

    private static func runningMinute(model: AppModel, month: YearMonth,
                                      minuteStart: Date) -> (money: Decimal, category: PayCategory?) {
        guard ticks(model: model, month: month), let shift = model.activeShift,
              minuteStart >= shift.start else { return (0, nil) }
        let status = ShiftProjection.status(shift, among: model.data.shifts, rules: model.data.job,
                                            now: minuteStart.addingTimeInterval(30), calendar: model.calendar,
                                            display: .perSecond)
        return (max(0, status.live - status.earned) * 2, status.current)
    }
}
