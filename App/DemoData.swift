import Foundation
import NettoCore

/// Демо-данные для скриншотов и UI-тестов (`-demoScenario active|idle|liveActivity`).
enum DemoScenario: String {
    case active
    case idle
    case liveActivity
    /// Первое открытие: пустые данные, приветственный экран.
    case fresh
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
        return data
    }

    /// Язык и страна демо-данных (`-demoLanguage`, `-demoCountry`, `-demoState`); без аргументов данные не меняются.
    static func customized(_ source: AppData, language: AppLanguage?, country: Country?, state: USState?) -> AppData {
        var data = source
        if let language {
            data.settings.language = language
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
