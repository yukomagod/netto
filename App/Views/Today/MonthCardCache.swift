import Foundation
import NettoCore

/// Карточка месяца во время смены: полный расчёт месяца тяжёлый, поэтому он делается раз в минуту
/// (и сразу, если поменялись данные); каждую секунду к нему добавляется только доля идущей минуты.
/// Иначе пересчёт всего месяца каждую секунду занимал бы главный поток.
@MainActor
final class MonthCardCache {
    private var minute: Int?
    private var data: AppData?
    private var month: YearMonth?
    private var result: MonthResult?
    /// Сколько стоит целая идущая минута смены (как «Заработано» каждую секунду); перерыв или «по минутам» — 0.
    private var minuteMoney: Decimal = 0

    func live(model: AppModel, month: YearMonth, now: Date) -> (result: MonthResult, live: LiveMonthTotals) {
        let position = now.timeIntervalSinceReferenceDate / 60
        let minute = Int(position.rounded(.down))
        let result: MonthResult
        if let cached = self.result, minute == self.minute, month == self.month, model.data == data {
            result = cached
        } else {
            result = model.month(month)
            minuteMoney = Self.minuteMoney(model: model, minuteStart: Date(timeIntervalSinceReferenceDate: Double(minute) * 60))
            self.result = result
            self.minute = minute
            self.month = month
            data = model.data
        }
        guard minuteMoney > 0 else { return (result, result.live(minuteMoney: 0, minuteShare: 0)) }
        let share = Decimal(position - Double(minute))
        return (result, result.live(minuteMoney: minuteMoney * share, minuteShare: share))
    }

    private static func minuteMoney(model: AppModel, minuteStart: Date) -> Decimal {
        guard model.data.settings.earningsDisplay == .perSecond, let shift = model.activeShift, !model.isOnBreak,
              minuteStart >= shift.start else { return 0 }
        let status = ShiftProjection.status(shift, among: model.data.shifts, rules: model.data.job,
                                            now: minuteStart.addingTimeInterval(30), calendar: model.calendar,
                                            display: .perSecond)
        return max(0, status.live - status.earned) * 2
    }
}
