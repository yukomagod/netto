import Foundation
import Observation
import NettoCore

enum ShiftError: Error, Equatable {
    case overlaps(UUID)
    case endBeforeStart
}

/// Состояние приложения: смены, правила, налоги, настройки. Любое изменение сохраняется (с задержкой 0,5 с).
@Observable
@MainActor
final class AppModel {
    static var shared: AppModel!

    private(set) var data: AppData
    /// Проблема с файлами данных, которую надо показать пользователю.
    var storageProblem: String? = nil

    @ObservationIgnored private let store: JSONFileStore
    @ObservationIgnored let clock: Clock
    /// Календарь страны из настроек (часовой пояс и начало недели).
    var calendar: IsraelCalendar { IsraelCalendar.shared }
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    /// `preferredLanguages` — языки телефона: первый запуск (данных нет) открывается на первом из них,
    /// который есть в Netto. Сохранённые данные остаются на своём языке.
    init(store: JSONFileStore, clock: Clock, preferredLanguages: [String] = Locale.preferredLanguages) {
        self.store = store
        self.clock = clock
        var fresh = AppData(job: JobRules(hourlyRate: Decimal(string: "35.40")!))
        fresh.settings.language = AppLanguage.preferred(preferredLanguages)
        var lostData = false
        switch store.read() {
        case let .loaded(saved):
            data = saved
        case .empty:
            data = fresh
        case .unreadable:
            // Не затираем: нечитаемые файлы уходят в отдельную папку, их можно будет восстановить.
            data = fresh
            _ = try? store.quarantine()
            lostData = true
        }
        applyCountry()
        if lostData {
            // После applyCountry: сообщение — уже на языке приложения.
            storageProblem = L("Сохранённые данные не прочитались, поэтому Netto начинает с чистого листа. Старые файлы не удалены: они отложены в отдельную папку.")
        }
    }

    /// Часовой пояс, начало недели и валюта — по стране из настроек.
    private func applyCountry() {
        IsraelCalendar.use(data.job.jurisdiction, state: data.job.usState)
        Fmt.refreshTimeZone()
        Fmt.currencyCode = data.settings.currencyCode
        L10n.language = data.settings.language
        Fmt.apply(language: data.settings.language)
    }

    // MARK: - Активная смена

    var activeShift: Shift? {
        data.shifts.last { $0.end == nil }
    }

    private var activeIndex: Int? {
        data.shifts.lastIndex { $0.end == nil }
    }

    var isOnBreak: Bool {
        activeShift?.breaks.contains { $0.end == nil } ?? false
    }

    /// Начать смену сейчас. Нельзя, если это время уже занято записанной сменой.
    func startShift() throws {
        guard activeShift == nil else { return }
        let start = clock.now.flooredToMinute
        if let other = data.shifts.first(where: { $0.start <= start && start < ($0.end ?? .distantFuture) }) {
            throw ShiftError.overlaps(other.id)
        }
        data.shifts.append(Shift(start: start, end: nil, source: .timer, updatedAt: clock.now))
        scheduleSave()
    }

    func endShift() {
        guard let index = activeIndex else { return }
        let now = max(clock.now.flooredToMinute, data.shifts[index].start)
        closeOpenBreak(index, at: now)
        data.shifts[index].end = now
        data.shifts[index].updatedAt = clock.now
        scheduleSave()
    }

    func toggleBreak() {
        guard let index = activeIndex else { return }
        let now = clock.now.flooredToMinute
        if let open = data.shifts[index].breaks.lastIndex(where: { $0.end == nil }) {
            data.shifts[index].breaks[open].end = now
        } else {
            data.shifts[index].breaks.append(BreakPeriod(start: now))
        }
        data.shifts[index].updatedAt = clock.now
        scheduleSave()
    }

    /// «Начал в 8:00, забыл отметиться». Нельзя залезть на другую смену — часы посчитались бы дважды.
    func setActiveStart(_ date: Date) throws {
        guard let index = activeIndex else { return }
        let start = min(date.flooredToMinute, clock.now)
        let id = data.shifts[index].id
        if let other = data.shifts.first(where: {
            $0.id != id && $0.start < clock.now && start < ($0.end ?? .distantFuture)
        }) {
            throw ShiftError.overlaps(other.id)
        }
        data.shifts[index].start = start
        data.shifts[index].updatedAt = clock.now
        scheduleSave()
    }

    private func closeOpenBreak(_ index: Int, at date: Date) {
        if let open = data.shifts[index].breaks.lastIndex(where: { $0.end == nil }) {
            data.shifts[index].breaks[open].end = date
        }
    }

    // MARK: - Правка смен (бесплатно, без ограничений по давности и длине)

    func save(_ shift: Shift) throws {
        if let end = shift.end, end <= shift.start {
            throw ShiftError.endBeforeStart
        }
        // Идущая смена пока занимает время до «сейчас».
        let end = shift.end ?? max(clock.now, shift.start.addingTimeInterval(60))
        for other in data.shifts where other.id != shift.id {
            let otherEnd = other.end ?? .distantFuture
            if shift.start < otherEnd && other.start < end {
                throw ShiftError.overlaps(other.id)
            }
        }
        var saved = shift
        saved.updatedAt = clock.now
        if let index = data.shifts.firstIndex(where: { $0.id == shift.id }) {
            data.shifts[index] = saved
        } else {
            data.shifts.append(saved)
        }
        data.shifts.sort { $0.start < $1.start }
        scheduleSave()
    }

    func delete(_ id: UUID) {
        data.shifts.removeAll { $0.id == id }
        scheduleSave()
    }

    // MARK: - Расчёты

    func month(_ month: YearMonth) -> MonthResult {
        MonthCalculator.calculate(month: month, data: data, now: clock.now, calendar: calendar)
    }

    /// Напоминание «Ты ещё на смене?», если пользователь его включил.
    var longShiftReminderDate: Date? {
        guard let hours = data.settings.longShiftReminderHours, let shift = activeShift else { return nil }
        return shift.start.addingTimeInterval(Double(hours) * 3600)
    }

    // MARK: - Настройки

    func update(job: JobRules) {
        let countryChanged = job.jurisdiction != data.job.jurisdiction || job.usState != data.job.usState
        data.job = job
        if countryChanged { applyCountry() }
        scheduleSave()
    }

    func update(tax: TaxProfile) {
        data.tax = tax
        scheduleSave()
    }

    func update(settings: AppSettings) {
        data.settings = settings
        Fmt.currencyCode = settings.currencyCode
        L10n.language = settings.language
        Fmt.apply(language: settings.language)
        scheduleSave()
    }

    // MARK: - Поездки

    /// Настройки поездок. Первый раз настроены (ставка или место) — проезд за день сменяется поездками:
    /// они платятся вместо него. Потом выбор проезда в «Работе» не трогается.
    func update(tripSettings: TripSettings) {
        let wasConfigured = data.tripSettings.isConfigured
        data.tripSettings = tripSettings
        if !wasConfigured, tripSettings.isConfigured, data.job.travel != .trips {
            data.job.travel = .trips
        }
        scheduleSave()
    }

    func addTrip(_ trip: Trip) {
        data.trips.append(trip)
        scheduleSave()
    }

    func updateTrip(_ trip: Trip) {
        guard let index = data.trips.firstIndex(where: { $0.id == trip.id }) else { return }
        data.trips[index] = trip
        scheduleSave()
    }

    func deleteTrip(_ id: UUID) {
        data.trips.removeAll { $0.id == id }
        scheduleSave()
    }

    /// Идущая поездка. `flush` — сразу на диск (старт и конец), иначе с обычной задержкой.
    func setActiveTrip(_ trip: ActiveTrip?, flush now: Bool = false) {
        data.activeTrip = trip
        if now {
            flush()
        } else {
            scheduleSave()
        }
    }

    /// Приветственный экран пройден: страна (по валюте) задаёт законы, ставка — своя. Больше экран не показывается.
    /// Цель дня — обычный день страны (Израиль 8:36, остальные 8 ч): своей цели у нового пользователя ещё нет.
    func completeOnboarding(hourlyRate: Decimal, country: Country = .israel, state: USState? = nil) {
        data.job = data.job.adopting(country, state: state)
        data.job.hourlyRate = hourlyRate
        data.job.dailyGoal = .hours(minutes: country.lawDayMinutes)
        data.settings.currencyCode = country.currencyCode
        data.settings.onboardingDone = true
        applyCountry()
        flush()
    }

    // MARK: - Сохранение

    /// Немедленно записать на диск (при уходе в фон и в тестах).
    func flush() {
        saveTask?.cancel()
        saveTask = nil
        do {
            try store.save(data)
        } catch {
            storageProblem = L("Не получилось сохранить изменения: %@", error.localizedDescription)
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }
}
