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
}
