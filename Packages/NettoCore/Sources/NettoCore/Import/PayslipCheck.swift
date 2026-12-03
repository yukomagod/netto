import Foundation

/// Цифры тлуша за месяц — как в нём напечатано; nil — такой строки нет. Ключи — как в JSON-схеме запроса к Claude;
/// без ключа те же цифры вписывают руками.
public struct PayslipFigures: Codable, Equatable, Sendable {
    /// "payslip" или "other" (не тлуш) — из ответа Claude.
    public var documentKind: String
    /// Месяц тлуша «2026-11».
    public var month: String?
    public var hourlyRate: Decimal?
    /// Часы по 100% — с доплатой до минимальной смены (השלמה), если она есть.
    public var hours100: Decimal?
    public var hours125: Decimal?
    public var hours150: Decimal?
    /// Часы в шабат и праздники — все вместе: 150%, 175% и 200%.
    public var hoursRest: Decimal?
    public var travel: Decimal?
    public var vacationPay: Decimal?
    public var sickPay: Decimal?
    public var holidayPay: Decimal?
    public var gross: Decimal?
    public var incomeTax: Decimal?
    public var bituachLeumi: Decimal?
    public var health: Decimal?
    /// Пенсия работника (תגמולי עובד).
    public var pension: Decimal?
    public var net: Decimal?
    public var notes: [String]

    public init(documentKind: String = "payslip", month: String? = nil, hourlyRate: Decimal? = nil,
                hours100: Decimal? = nil, hours125: Decimal? = nil, hours150: Decimal? = nil, hoursRest: Decimal? = nil,
                travel: Decimal? = nil, vacationPay: Decimal? = nil, sickPay: Decimal? = nil, holidayPay: Decimal? = nil,
                gross: Decimal? = nil, incomeTax: Decimal? = nil, bituachLeumi: Decimal? = nil, health: Decimal? = nil,
                pension: Decimal? = nil, net: Decimal? = nil, notes: [String] = []) {
        self.documentKind = documentKind
        self.month = month
        self.hourlyRate = hourlyRate
        self.hours100 = hours100
        self.hours125 = hours125
        self.hours150 = hours150
        self.hoursRest = hoursRest
        self.travel = travel
        self.vacationPay = vacationPay
        self.sickPay = sickPay
        self.holidayPay = holidayPay
        self.gross = gross
        self.incomeTax = incomeTax
        self.bituachLeumi = bituachLeumi
        self.health = health
        self.pension = pension
        self.net = net
        self.notes = notes
    }

    enum CodingKeys: String, CodingKey {
        case documentKind = "document_kind"
        case month
        case hourlyRate = "hourly_rate"
        case hours100 = "hours_100"
        case hours125 = "hours_125"
        case hours150 = "hours_150"
        case hoursRest = "hours_rest"
        case travel
        case vacationPay = "vacation_pay"
        case sickPay = "sick_pay"
        case holidayPay = "holiday_pay"
        case gross
        case incomeTax = "income_tax"
        case bituachLeumi = "bituach_leumi"
        case health, pension, net, notes
    }

    /// Те же цифры до сотых: из JSON число может прийти как 8,6000000000000001.
    public func rounded() -> PayslipFigures {
        var copy = self
        for field in PayslipDifference.Field.allCases {
            copy[keyPath: field.figure] = self[keyPath: field.figure].map(Money.round2)
        }
        return copy
    }

    /// Месяц тлуша, если он читается («2026-11»).
    public var yearMonth: YearMonth? {
        guard let month else { return nil }
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count >= 2, (1...12).contains(parts[1]) else { return nil }
        return YearMonth(year: parts[0], month: parts[1])
    }
}

/// Строка сверки тлуша: что в тлуше и что насчитал Netto.
public struct PayslipDifference: Equatable, Identifiable, Sendable {
    /// Строка тлуша, в порядке показа.
    public enum Field: String, CaseIterable, Sendable {
        case hourlyRate, hours100, hours125, hours150, hoursRest, travel, vacationPay, sickPay, holidayPay
        case gross, incomeTax, bituachLeumi, health, pension, net

        public var isHours: Bool { [.hours100, .hours125, .hours150, .hoursRest].contains(self) }
        public var isDeduction: Bool { [.incomeTax, .bituachLeumi, .health, .pension].contains(self) }

        /// Где это число в цифрах тлуша.
        public var figure: WritableKeyPath<PayslipFigures, Decimal?> {
            switch self {
            case .hourlyRate: return \.hourlyRate
            case .hours100: return \.hours100
            case .hours125: return \.hours125
            case .hours150: return \.hours150
            case .hoursRest: return \.hoursRest
            case .travel: return \.travel
            case .vacationPay: return \.vacationPay
            case .sickPay: return \.sickPay
            case .holidayPay: return \.holidayPay
            case .gross: return \.gross
            case .incomeTax: return \.incomeTax
            case .bituachLeumi: return \.bituachLeumi
            case .health: return \.health
            case .pension: return \.pension
            case .net: return \.net
            }
        }
    }

    public var field: Field
    public var payslip: Decimal
    public var netto: Decimal
    /// Совпадает: ставка — до агоры, часы — до 0,1 ч, деньги — до 1 (округления).
    public var matches: Bool
    /// Похоже на недоплату: начисление в тлуше меньше, чем у Netto, или удержание (кроме пенсии) больше.
    public var againstWorker: Bool

    public var id: Field { field }
    public var delta: Decimal { payslip - netto }

    /// Разница часов в деньгах — по ставке и проценту строки (переработка — по уровням работы); у денежных строк nil.
    public func money(rules: JobRules) -> Decimal? {
        let percent: Decimal
        switch field {
        case .hours100: percent = 100
        case .hours125: percent = rules.overtimeTiers.first?.percent ?? 125
        case .hours150: percent = rules.overtimeTiers.dropFirst().first?.percent ?? 150
        case .hoursRest: percent = rules.percents.rest
        default: return nil
        }
        return Money.round2(delta * rules.hourlyRate * percent / 100)
    }
}

public enum PayslipCheck {
    public static let hoursTolerance = Decimal(string: "0.1")!
    public static let moneyTolerance: Decimal = 1
    /// Ставка в час — до агоры: 34,50 вместо 35,40 — это уже ≈ 160 ₪ за месяц.
    public static let rateTolerance = Decimal(string: "0.01")!

    /// Строки, которые есть в тлуше, — против расчёта Netto того же месяца, в порядке полей.
    public static func compare(_ figures: PayslipFigures, with month: MonthResult, rules: JobRules) -> [PayslipDifference] {
        PayslipDifference.Field.allCases.compactMap { field in
            guard let payslip = figures[keyPath: field.figure] else { return nil }
            let netto = value(of: field, in: month, rules: rules)
            let difference = payslip - netto
            let tolerance = field == .hourlyRate ? rateTolerance : field.isHours ? hoursTolerance : moneyTolerance
            let matches = abs(difference) <= tolerance
            let against = !matches && (field.isDeduction ? field != .pension && difference > 0 : difference < 0)
            return PayslipDifference(field: field, payslip: payslip, netto: netto, matches: matches, againstWorker: against)
        }
    }

    /// Число Netto для строки тлуша. Часы по 100% — с доплатой до минимальной смены; шабат — все проценты вместе.
    public static func value(of field: PayslipDifference.Field, in month: MonthResult, rules: JobRules) -> Decimal {
        func hours(_ categories: [PayCategory]) -> Decimal {
            Money.round2(Decimal(month.lines.filter { categories.contains($0.category) }
                .reduce(0) { $0 + ($1.minutes ?? 0) }) / 60)
        }
        func amount(_ category: PayCategory) -> Decimal {
            month.lines.filter { $0.category == category }.reduce(Decimal(0)) { $0 + $1.amount }
        }
        switch field {
        case .hourlyRate: return rules.hourlyRate
        case .hours100: return hours([.base, .hashlama])
        case .hours125: return hours([.ot125])
        case .hours150: return hours([.ot150])
        case .hoursRest: return hours([.rest150, .rest175, .rest200])
        case .travel: return amount(.travel)
        case .vacationPay: return amount(.vacation)
        case .sickPay: return amount(.sick)
        case .holidayPay: return amount(.holidayPay)
        case .gross: return month.gross
        case .incomeTax: return month.deductions.incomeTax
        case .bituachLeumi: return month.deductions.bituachLeumi
        case .health: return month.deductions.health
        case .pension: return month.deductions.pensionEmployee
        case .net: return month.net
        }
    }
}
