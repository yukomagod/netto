import Foundation
import NettoCore

/// Демо-данные для скриншотов и UI-тестов (`-demoScenario active|idle|liveActivity`).
enum DemoScenario: String {
    case active
    case idle
    case liveActivity
    /// Первое открытие: пустые данные, приветственный экран.
    case fresh
    /// Как active, плюс поездки: свои места, ставка 0,34 от 75 км, три поездки сегодня.
    case trips
}

enum DemoData {
    static func make(_ scenario: DemoScenario, now: Date, calendar: IsraelCalendar = .shared) -> AppData {
        if scenario == .fresh {
            return AppData(job: JobRules(hourlyRate: Decimal(string: "35.40")!))
        }
        var job = JobRules(name: "Склад", hourlyRate: 45)
        job.travel = .perWorkDay(20)
        var data = AppData(job: job)
        data.settings.onboardingDone = true

        let today = calendar.workDay(of: now)
        var shifts: [Shift] = []
        for back in 1...12 {
            guard let day = calendar.calendar.date(byAdding: .day, value: -back, to: today) else { continue }
            let weekday = calendar.weekday(day)
            if weekday == 6 { continue }
            var startHour = weekday == 7 ? 10 : 8
            var length = weekday == 7 ? 480 : (back % 3 == 0 ? 690 : 570)
            if back == 4 && weekday != 7 {
                // Ночная смена с переработкой — для строки с бейджами «ночь» и «переработка».
                startHour = 20
                length = 600
            }
            guard let start = calendar.calendar.date(byAdding: .hour, value: startHour, to: day) else { continue }
            shifts.append(Shift.manual(start: start, end: start.addingTimeInterval(Double(length) * 60), breakMinutes: 30))
        }
        if scenario != .idle {
            let start = now.addingTimeInterval(-(5 * 3600 + 12 * 60 + 40)).flooredToMinute
            shifts.removeAll { ($0.end ?? now) > start }
            shifts.append(Shift(start: start, end: nil, source: .timer, updatedAt: now))
        }
        data.shifts = shifts.sorted { $0.start < $1.start }
        // Доплата этого месяца — для раздела «Доплаты» и графика года. Без своего названия: показывается вид
        // доплаты («Бонус») на языке приложения.
        data.extras = [MonthExtra(month: calendar.yearMonth(now), title: "", amount: 500, kind: .bonus)]
        // Работает третий год, а пять-шесть недель назад — отпуск и больничный: для экрана «Отпуск и больничные».
        data.job.employmentStart = calendar.calendar.date(byAdding: .month, value: -26, to: today)
        // Смены в демо — только за последние дни, поэтому остатки — из «тлуша» трёхмесячной давности.
        let opening = calendar.yearMonth(today).adding(months: -3)
        data.job.leaveOpening = LeaveOpening(date: calendar.date(opening.year, opening.month, 1), vacationDays: 9,
                                             sickDays: 24)
        func days(_ from: Int, _ to: Int) -> [Date] {
            LeaveCalculator.markableDays(from: today.addingTimeInterval(-Double(from) * 86_400),
                                         to: today.addingTimeInterval(-Double(to) * 86_400), calendar: calendar)
        }
        data.absences = days(44, 42).map { Absence(day: $0, kind: .vacation) }
            + days(36, 35).map { Absence(day: $0, kind: .sick) }
        if scenario == .trips {
            addTrips(to: &data, today: today, calendar: calendar)
        }
        return data
    }

    /// Демо-поездки: дом — центр Беэр-Шевы (не настоящий адрес), места с ценами, поездка по км и дорога домой.
    private static func addTrips(to data: inout AppData, today: Date, calendar: IsraelCalendar) {
        let home = GeoPoint(latitude: 31.2518, longitude: 34.7913)
        let telAviv = TripPlace(name: "Тель-Авив", address: "Тель-Авив", area: .city,
                                point: GeoPoint(latitude: 32.0853, longitude: 34.7818), radiusMeters: 8000, price: 70)
        let jerusalem = TripPlace(name: "Иерусалим", address: "Иерусалим", area: .city,
                                  point: GeoPoint(latitude: 31.7683, longitude: 35.2137), radiusMeters: 9000, price: 90)
        let dimona = TripPlace(name: "Димона", address: "Димона", area: .city,
                               point: GeoPoint(latitude: 31.0700, longitude: 35.0333), radiusMeters: 4000, price: 200)
        data.job.travel = .trips
        data.tripSettings = TripSettings(homeAddress: "Беэр-Шева", home: home, places: [telAviv, jerusalem, dimona],
                                         ratePerKm: Decimal(string: "0.34")!, thresholdKm: 75,
                                         thresholdMode: .aboveOnly, paidLegs: .roundTrip)
        func at(_ hour: Int, _ minute: Int) -> Date {
            today.addingTimeInterval(Double(hour * 3600 + minute * 60))
        }
        data.trips = [
            Trip(start: at(6, 0), end: at(7, 25), meters: 104_300, placeID: telAviv.id, placeName: telAviv.name,
                 endPoint: telAviv.point),
            Trip(start: at(12, 10), end: at(13, 5), meters: 60_400, placeName: "Ашдод, склад",
                 endPoint: GeoPoint(latitude: 31.8044, longitude: 34.6553)),
            Trip(start: at(17, 40), end: at(18, 45), meters: 61_000, toHome: true, endPoint: home)
        ]
    }

    /// Язык и страна демо-данных (`-demoLanguage`, `-demoCountry`, `-demoState`); без аргументов данные не меняются.
    static func customized(_ source: AppData, language: AppLanguage?, country: Country?, state: USState?) -> AppData {
        var data = source
        if let language {
            data.settings.language = language
            // Название работы вписывает человек — в демо оно на языке скриншота, а не кириллицей на иврите.
            switch language {
            case .en: data.job.name = "Warehouse"
            case .he: data.job.name = "מחסן"
            case .ru, .ruIsrael, .uk: data.job.name = "Склад"
            }
        }
        if let country {
            data.job = data.job.adopting(country, state: country == .usa ? state : nil)
            data.settings.currencyCode = country.currencyCode
            switch country {
            case .israel: break
            case .ukraine: data.job.hourlyRate = 120
            case .uk: data.job.hourlyRate = 14
            case .usa: data.job.hourlyRate = 25
            }
        }
        return data
    }
}
