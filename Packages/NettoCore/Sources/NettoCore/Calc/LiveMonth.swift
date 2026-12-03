import Foundation

/// Итоги месяца «вживую» — для карточки месяца во время смены.
public struct LiveMonthTotals: Equatable, Sendable {
    /// Оплачиваемые минуты с долей идущей минуты.
    public var minutes: Decimal
    public var gross: Decimal
    public var net: Decimal
}

extension MonthResult {
    /// К расчёту по полным минутам — идущая минута смены: прошла её доля `minuteShare` (0…1), заработано за неё
    /// `minuteMoney` (как в «Заработано»). «На руки» растёт в той же доле от брутто, что и весь месяц.
    /// На границе минуты совпадает с расчётом месяца.
    public func live(minuteMoney: Decimal, minuteShare: Decimal) -> LiveMonthTotals {
        let ratio = gross > 0 ? net / gross : 1
        return LiveMonthTotals(minutes: Decimal(paidMinutes) + minuteShare,
                               gross: gross + minuteMoney,
                               net: net + Money.round2(minuteMoney * ratio))
    }

    /// Месяц «вживую» целиком — для экрана «Зарплата»: деньги прошедшей доли идущей минуты (`minuteMoney`) —
    /// в строку её ставки (`category`) и в брутто, «на руки» — в той же доле от брутто, что и весь месяц;
    /// удержания по строкам — по полным минутам. Строки по-прежнему складываются в брутто.
    /// Строки этой ставки ещё нет (первая минута месяца или переработки) — она добавляется с нулём минут,
    /// по правилам работы `rules`: месяц не стоит на месте, пока идёт первая минута.
    /// Минута не идёт (перерыв) — месяц как есть.
    public func living(minuteMoney: Decimal, category: PayCategory?, rules: JobRules) -> MonthResult {
        guard minuteMoney > 0, let category else { return self }
        let ratio = gross > 0 ? net / gross : 1
        var copy = self
        if let index = lines.firstIndex(where: { $0.category == category && $0.minutes != nil }) {
            copy.lines[index].amount += minuteMoney
        } else {
            guard let percent = DaySplitter.percent(category, rules: rules) else { return self }
            let weekend = rules.restWindow == .weekend
            let line = PayLine(
                id: category.rawValue, category: category, minutes: 0, rate: rules.hourlyRate, percent: percent,
                amount: minuteMoney,
                title: MonthCalculator.title(category, percent: percent, weekend: weekend),
                formula: "\(Format.hours(0)) ч × \(Format.number(rules.hourlyRate)) × \(Format.number(percent))%",
                shiftIDs: [],
                factID: MonthCalculator.factID(category),
                restIsWeekend: weekend)
            // Порядок строк — как в расчёте месяца: по ставкам, потом проезд и доплаты.
            let order = PayCategory.allCases
            let position = order.firstIndex(of: category) ?? order.count
            let before = copy.lines.firstIndex { (order.firstIndex(of: $0.category) ?? order.count) > position }
            copy.lines.insert(line, at: before ?? copy.lines.count)
        }
        copy.gross += minuteMoney
        copy.net += minuteMoney * ratio
        return copy
    }
}
