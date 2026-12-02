import Foundation

public enum Money {
    /// Округление до агорот, половина — вверх.
    public static func round2(_ value: Decimal) -> Decimal {
        var input = value
        var result = Decimal()
        NSDecimalRound(&result, &input, 2, .plain)
        return result
    }

    /// Минуты × ставка в час × процент, округлено до агорот.
    public static func amount(minutes: Int, rate: Decimal, percent: Decimal) -> Decimal {
        round2(Decimal(minutes) * rate * percent / 6000)
    }

    /// То же без округления — для сравнения с целью.
    static func rawPerMinute(rate: Decimal, percent: Decimal) -> Decimal {
        rate * percent / 6000
    }
}
