import Foundation

/// Отпуск, больничные, хавраа и праздничные по законам Израиля (почасовой работник, частный сектор, пятидневка).
/// Источники — факты `vacation`, `sick`, `havraa`, `holidays` в «Законах и ставках».
public enum LeaveRules {
    /// Дни отпуска за календарный год работы — чистые рабочие дни при пятидневке (закон с поправкой 2016 года).
    /// Приказ 1990 года о пятидневке (часть отраслей, от 4 работников) даёт 17 дней в годы 6–8 и 23 с 9-го —
    /// берётся большее.
    public static func vacationDays(seniority: Int, order1990: Bool) -> Int {
        let law: Int
        switch seniority {
        case ...5: law = 12
        case 6: law = 14
        case 7: law = 15
        case 8: law = 16
        case 9: law = 17
        case 10: law = 18
        case 11: law = 19
        default: law = 20
        }
        guard order1990 else { return law }
        let order = seniority >= 9 ? 23 : seniority >= 6 ? 17 : 0
        return max(law, order)
    }

    /// Сколько надо отработать дней за год для полного отпуска: весь год в работе — 200, часть года — 240.
    /// Меньше — отпуск пропорционально.
    public static func vacationFullYearDays(wholeYear: Bool) -> Int {
        wholeYear ? 200 : 240
    }

    /// Больничные: 1,5 дня за полный месяц (21,67 рабочих дня при пятидневке), копятся до 90.
    public static let sickDaysPerFullMonth = Decimal(string: "1.5")!
    public static let workDaysPerFullMonth = Decimal(string: "21.67")!
    public static let sickMaxBalance: Decimal = 90

    /// Оплата дня болезни по его счёту в болезни: 1-й — 0, 2-й и 3-й — 50%, с 4-го — 100%.
    public static func sickPayPercent(dayOfIllness: Int) -> Decimal {
        dayOfIllness <= 1 ? 0 : dayOfIllness <= 3 ? 50 : 100
    }

    /// Дни хавраа за год стажа.
    public static func havraaDays(seniority: Int) -> Int {
        switch seniority {
        case ...1: return 5
        case 2...3: return 6
        case 4...10: return 7
        case 11...15: return 8
        case 16...19: return 9
        default: return 10
        }
    }

    /// Полная ставка для хавраа почасового — 182 часа в месяц.
    public static let havraaFullMonthHours: Decimal = 182

    /// Праздничные почасовому — после 3 месяцев работы.
    public static let holidayPayAfterMonths = 3

    /// Норма дня при пятидневке (8:36) — дневная ставка, когда смен ещё нет.
    public static let defaultDayMinutes = 516
}
