import Foundation

/// Месяц года.
public struct YearMonth: Codable, Hashable, Comparable, Sendable {
    public var year: Int
    public var month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public static func < (lhs: YearMonth, rhs: YearMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    public func adding(months: Int) -> YearMonth {
        let index = year * 12 + (month - 1) + months
        return YearMonth(year: index / 12, month: index % 12 + 1)
    }
}

/// Статус для удержания федерального налога США (форма W-4).
public enum USFilingStatus: String, Codable, CaseIterable, Sendable {
    case single
    case marriedJointly
    case headOfHousehold
}

/// План студенческого займа в Великобритании.
public enum UKStudentLoan: String, Codable, CaseIterable, Sendable {
    case plan1
    case plan2
    case plan4
    case plan5
    case postgraduate
}

/// Пол — от него зависит, с какого возраста положены пенсионные отчисления.
public enum Sex: String, Codable, CaseIterable, Sendable {
    case male
    case female

    public var pensionAge: Int { self == .male ? 21 : 20 }
}

/// Налоговые параметры работника. Поля для других стран необязательные — файлы v0.1 читаются без них.
public struct TaxProfile: Codable, Equatable, Sendable {
    public var creditPoints: Decimal
    public var pensionEmployeePercent: Decimal
    public var kerenEmployeePercent: Decimal
    public var applyIsraeliTax: Bool
    /// Украина: податкова соціальна пільга (по заявлению работника).
    public var uaTaxBenefit: Bool?
    /// Великобритания: налоговый код (по умолчанию 1257L), Шотландия, студенческий заём, пенсия (auto-enrolment).
    public var ukTaxCode: String?
    public var ukScotland: Bool?
    public var ukStudentLoan: UKStudentLoan?
    public var ukPensionPercent: Decimal?
    /// США: статус в W-4 и взнос в 401(k) до налогов.
    public var usFilingStatus: USFilingStatus?
    public var usRetirementPercent: Decimal?
    /// США: живу в Нью-Йорке (городской налог NYC).
    public var usNewYorkCity: Bool?
    /// Дата рождения и пол: до пенсионного возраста пенсия не удерживается. Без даты возраст не проверяется.
    public var birthDate: Date?
    public var sex: Sex?

    public init(creditPoints: Decimal = Decimal(string: "2.25")!, pensionEmployeePercent: Decimal = 6,
                kerenEmployeePercent: Decimal = 0, applyIsraeliTax: Bool = true) {
        self.creditPoints = creditPoints
        self.pensionEmployeePercent = pensionEmployeePercent
        self.kerenEmployeePercent = kerenEmployeePercent
        self.applyIsraeliTax = applyIsraeliTax
    }
}

/// Вид доплаты: бонус, чаевые или разовая доплата («день выборов» и т. п.).
public enum ExtraKind: String, Codable, CaseIterable, Sendable {
    case bonus
    case tips
    case oneTime

    /// Название строки, если своё не введено.
    public var defaultTitle: String {
        switch self {
        case .bonus: return "Бонус"
        case .tips: return "Чаевые"
        case .oneTime: return "Разовая доплата"
        }
    }

    /// Подпись под строкой начисления.
    public var formula: String {
        switch self {
        case .bonus: return "бонус"
        case .tips: return "чаевые"
        case .oneTime: return "разовая доплата"
        }
    }
}

/// Доплата месяца: бонус, чаевые или разовая доплата. В брутто — всегда; в налоговую базу — если `taxable`,
/// в базу пенсии — если `pensionable`.
public struct MonthExtra: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var month: YearMonth
    public var title: String
    public var amount: Decimal
    public var taxable: Bool
    public var pensionable: Bool
    /// Вид доплаты. В файлах до экрана доплат его нет — тогда это разовая доплата.
    public var kind: ExtraKind?

    public init(id: UUID = UUID(), month: YearMonth, title: String, amount: Decimal,
                taxable: Bool = true, pensionable: Bool = false, kind: ExtraKind? = nil) {
        self.id = id
        self.month = month
        self.title = title
        self.amount = amount
        self.taxable = taxable
        self.pensionable = pensionable
        self.kind = kind
    }

    /// Вид доплаты; у старых записей без вида — разовая.
    public var resolvedKind: ExtraKind { kind ?? .oneTime }

    /// Название для строки начислений: своё, а если пусто — по виду.
    public var lineTitle: String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? resolvedKind.defaultTitle : name
    }
}

/// Как показывать «Заработано» во время смены.
public enum EarningsDisplay: String, Codable, CaseIterable, Sendable {
    /// Каждую секунду: к полным минутам добавляется доля идущей минуты.
    case perSecond
    /// Только полные минуты — как считает зарплата.
    case perMinute
}

/// Язык интерфейса. «Израильский русский» — русский со словами, как говорят в Израиле: тлуш, битуах леуми,
/// некудот зикуй, хуфша…
public enum AppLanguage: String, Codable, CaseIterable, Sendable {
    case ru
    case ruIsrael
    case en
    case uk
    /// Иврит: единственный язык с письмом справа налево.
    case he
}

extension AppLanguage {
    /// Язык первого запуска: первый из языков телефона (`Locale.preferredLanguages`), который есть в Netto;
    /// иначе русский. «Израильский русский» выбирают только сами.
    public static func preferred(_ identifiers: [String]) -> AppLanguage {
        for identifier in identifiers {
            guard let code = identifier.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first else { continue }
            switch String(code) {
            case "ru": return .ru
            case "uk": return .uk
            case "en": return .en
            // «iw» — старый код иврита, его до сих пор отдают некоторые системы.
            case "he", "iw": return .he
            default: continue
            }
        }
        return .ru
    }
}

/// Тема оформления.
public enum Appearance: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark
}

/// Цвет акцента интерфейса (кнопки, переключатели, ссылки).
public enum AccentChoice: String, Codable, CaseIterable, Sendable {
    case blue
    case green
    case purple
    case orange
    case pink
    case teal
    case red
    case graphite
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var currencyCode: String
    public var onboardingDone: Bool
    /// Напоминание «Ты ещё на смене?» через N часов; nil — выключено.
    public var longShiftReminderHours: Int?
    /// Счётчик «Заработано» на экране «Сегодня».
    public var earningsDisplay: EarningsDisplay
    public var appearance: Appearance
    public var accent: AccentChoice
    /// Последние цели в часах и в деньгах: при переключении «часы ↔ сумма» возвращается своя, а не по закону.
    public var lastGoalMinutes: Int?
    public var lastGoalMoney: Decimal?
    /// Пользователь прочитал, куда уходит документ при чтении через Claude.
    public var aiPrivacyAccepted: Bool = false
    /// Язык интерфейса; по умолчанию русский.
    public var language: AppLanguage = .ru
    /// Вход по Face ID (Touch ID или код-паролю iPhone).
    public var appLock: Bool = false
    /// Через сколько секунд в фоне снова спрашивать Face ID; 0 — сразу.
    public var appLockDelaySeconds: Int = 0
    /// Округление начала и конца смены вниз до N минут; 0 — с точностью до секунды нажатия.
    public var shiftRoundingMinutes: Int = 0

    public init(currencyCode: String = "ILS", onboardingDone: Bool = false, longShiftReminderHours: Int? = nil,
                earningsDisplay: EarningsDisplay = .perSecond, appearance: Appearance = .system,
                accent: AccentChoice = .blue, lastGoalMinutes: Int? = nil, lastGoalMoney: Decimal? = nil) {
        self.currencyCode = currencyCode
        self.onboardingDone = onboardingDone
        self.longShiftReminderHours = longShiftReminderHours
        self.earningsDisplay = earningsDisplay
        self.appearance = appearance
        self.accent = accent
        self.lastGoalMinutes = lastGoalMinutes
        self.lastGoalMoney = lastGoalMoney
    }

    private enum CodingKeys: String, CodingKey {
        case currencyCode, onboardingDone, longShiftReminderHours, earningsDisplay, appearance, accent
        case lastGoalMinutes, lastGoalMoney, aiPrivacyAccepted, language, appLock, appLockDelaySeconds, shiftRoundingMinutes
    }

    /// Файлы прошлых версий без новых полей читаются со значениями по умолчанию.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currencyCode = try container.decodeIfPresent(String.self, forKey: .currencyCode) ?? "ILS"
        onboardingDone = try container.decodeIfPresent(Bool.self, forKey: .onboardingDone) ?? false
        longShiftReminderHours = try container.decodeIfPresent(Int.self, forKey: .longShiftReminderHours)
        earningsDisplay = (try? container.decodeIfPresent(EarningsDisplay.self, forKey: .earningsDisplay)) ?? .perSecond
        appearance = (try? container.decodeIfPresent(Appearance.self, forKey: .appearance)) ?? .system
        accent = (try? container.decodeIfPresent(AccentChoice.self, forKey: .accent)) ?? .blue
        lastGoalMinutes = try? container.decodeIfPresent(Int.self, forKey: .lastGoalMinutes)
        lastGoalMoney = try? container.decodeIfPresent(Decimal.self, forKey: .lastGoalMoney)
        aiPrivacyAccepted = (try? container.decodeIfPresent(Bool.self, forKey: .aiPrivacyAccepted)) ?? false
        language = (try? container.decodeIfPresent(AppLanguage.self, forKey: .language)) ?? .ru
        appLock = (try? container.decodeIfPresent(Bool.self, forKey: .appLock)) ?? false
        appLockDelaySeconds = (try? container.decodeIfPresent(Int.self, forKey: .appLockDelaySeconds)) ?? 0
        shiftRoundingMinutes = max(0, (try? container.decodeIfPresent(Int.self, forKey: .shiftRoundingMinutes)) ?? 0)
    }
}

/// Все данные приложения: один JSON-документ.
public struct AppData: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var job: JobRules
    public var tax: TaxProfile
    public var shifts: [Shift]
    public var extras: [MonthExtra]
    public var settings: AppSettings
    /// Дом, свои места и правило по км.
    public var tripSettings: TripSettings
    public var trips: [Trip]
    /// Отмеченные дни отпуска и болезни.
    public var absences: [Absence]
    /// Дни, в которые я заранее знаю, что не работаю (начало дня). Нужны прогнозу месяца.
    public var plannedOff: [Date]

    public init(schemaVersion: Int = 1, job: JobRules, tax: TaxProfile = TaxProfile(), shifts: [Shift] = [],
                extras: [MonthExtra] = [], settings: AppSettings = AppSettings(),
                tripSettings: TripSettings = TripSettings(), trips: [Trip] = [], absences: [Absence] = [], plannedOff: [Date] = []) {
        self.schemaVersion = schemaVersion
        self.job = job
        self.tax = tax
        self.shifts = shifts
        self.extras = extras
        self.settings = settings
        self.tripSettings = tripSettings
        self.trips = trips
        self.absences = absences
        self.plannedOff = plannedOff
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, job, tax, shifts, extras, settings, tripSettings, trips, absences, plannedOff
    }

    /// Файлы до поездок читаются без них: поездок нет, настройки поездок пустые.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        job = try c.decode(JobRules.self, forKey: .job)
        tax = try c.decode(TaxProfile.self, forKey: .tax)
        shifts = try c.decode([Shift].self, forKey: .shifts)
        extras = try c.decode([MonthExtra].self, forKey: .extras)
        settings = try c.decode(AppSettings.self, forKey: .settings)
        tripSettings = (try? c.decodeIfPresent(TripSettings.self, forKey: .tripSettings)) ?? TripSettings()
        trips = c.lossyArray(Trip.self, forKey: .trips)
        absences = c.lossyArray(Absence.self, forKey: .absences)
        plannedOff = (try? c.decodeIfPresent([Date].self, forKey: .plannedOff)) ?? []
    }
}
