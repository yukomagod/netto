import Foundation
import Observation
import NettoCore

enum ShiftError: Error, Equatable {
    case overlaps(UUID)
    case endBeforeStart
    /// Записанная смена начинается совсем скоро: скорее всего, это та же смена — часы посчитались бы дважды.
    case startsSoon(UUID)
}

/// Состояние приложения: смены, правила, налоги, настройки. Любое изменение сохраняется (с задержкой 0,5 с).
@Observable
@MainActor
final class AppModel {
    static var shared: AppModel!

    private(set) var data: AppData
    /// Проблема с файлами данных, которую надо показать пользователю.
    var storageProblem: String? = nil
    /// Можно ли делать автокопию: нет, если данные не прочитались (в памяти чистый лист) или сейчас заперты, —
    /// иначе копия пустых данных легла бы поверх настоящих. Снова можно после восстановления из копии.
    private(set) var autoBackupAllowed = true
    /// Файл данных есть, но не открылся (iPhone ещё не разблокировали после включения): в памяти чистый лист,
    /// на диск ничего не пишется, пока файл не откроется.
    @ObservationIgnored private var dataLocked = false

    @ObservationIgnored private let store: JSONFileStore
    @ObservationIgnored let clock: Clock
    /// Календарь страны из настроек (часовой пояс и начало недели).
    var calendar: IsraelCalendar { IsraelCalendar.shared }
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// Номер изменения данных: растёт при каждой правке. Расчёты «вживую» по нему видят, что данные
    /// поменялись, не сравнивая их целиком каждую секунду.
    @ObservationIgnored private(set) var revision = 0
    /// Номер изменения, уже сохранённого на диск: автокопии нужны только после настоящих правок.
    @ObservationIgnored private var savedRevision = 0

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
        case .locked:
            data = fresh
            dataLocked = true
        }
        applyCountry()
        // После applyCountry: сообщения — уже на языке приложения.
        if lostData {
            storageProblem = lostDataMessage
            autoBackupAllowed = false
        }
        if dataLocked {
            storageProblem = L("Данные Netto сейчас не открываются — так бывает, пока iPhone не разблокировали после включения. Ничего не потеряно и ничего не перезаписано: закрой Netto и открой снова.")
            autoBackupAllowed = false
        }
    }

    private var lostDataMessage: String {
        L("Сохранённые данные не прочитались, поэтому Netto начинает с чистого листа. Старые файлы не удалены: они отложены в отдельную папку.")
    }

    /// Данные были заперты (iPhone не разблокировали после включения) — попробовать открыть снова, когда
    /// приложение на экране.
    func retryLockedData() {
        guard dataLocked else { return }
        switch store.read() {
        case .locked:
            return
        case let .loaded(saved):
            saveTask?.cancel()
            saveTask = nil
            data = saved
            dataLocked = false
            autoBackupAllowed = true
            storageProblem = nil
            revision &+= 1
            savedRevision = revision
            applyCountry()
        case .unreadable:
            // Открылись, но повреждены — как при запуске: отложить и дальше сохранять заново.
            _ = try? store.quarantine()
            dataLocked = false
            storageProblem = lostDataMessage
        case .empty:
            dataLocked = false
            autoBackupAllowed = true
            storageProblem = nil
        }
    }

    /// Часовой пояс, начало недели и валюта — по стране из настроек.
    private func applyCountry() {
        IsraelCalendar.use(data.job.jurisdiction, state: data.job.usState)
        Fmt.refreshTimeZone()
        Fmt.currencyCode = data.settings.currencyCode
        L10n.language = data.settings.language
        Fmt.apply(language: data.settings.language)
        L10n.applyDirectionToUIKit()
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

    /// Начать смену сейчас. Нельзя, если это время уже занято записанной сменой или записанная смена начинается
    /// в ближайший час — скорее всего, это та же смена, и часы посчитались бы дважды.
    func startShift() throws {
        guard activeShift == nil else { return }
        let start = clock.now.flooredToMinute
        if let conflict = StartConflict.find(at: start, among: data.shifts) {
            switch conflict {
            case .inside(let other): throw ShiftError.overlaps(other.id)
            case .startsSoon(let other): throw ShiftError.startsSoon(other.id)
            }
        }
        data.shifts.append(Shift(start: start, end: nil, source: .timer, updatedAt: clock.now))
        scheduleSave()
    }

    /// Почему смена не началась — для «Сегодня» и «Команд».
    func startRefusal(_ error: Error) -> String {
        if case let ShiftError.startsSoon(id) = error, let other = data.shifts.first(where: { $0.id == id }) {
            return L("Скоро начинается уже записанная смена %@–%@: с таймером её часы посчитались бы дважды. Если это та же смена, поправь или удали её во вкладке «Смены».", Fmt.time(other.start), other.end.map(Fmt.time) ?? "")
        }
        return L("Сейчас уже идёт смена, записанная вручную. Поправь её во вкладке «Смены».")
    }

    /// Закончить идущую смену сейчас — но не позже начала записанной смены, которая началась после неё
    /// (её время уже посчитано там).
    func endShift() {
        guard let index = activeIndex else { return }
        let shift = data.shifts[index]
        let end = shift.clippedEnd(max(clock.now.flooredToMinute, shift.start), among: data.shifts)
        guard end > shift.start else {
            // «Начал и сразу закончил» в ту же минуту — смены не было, пустой строки в списке не нужно.
            data.shifts.remove(at: index)
            scheduleSave()
            return
        }
        data.shifts[index] = shift.ended(at: end)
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
        // Перерывы до нового начала — уже не этой смены; шедший через начало начинается с него.
        data.shifts[index].breaks = data.shifts[index].breaksClipped(toStart: start)
        data.shifts[index].updatedAt = clock.now
        scheduleSave()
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

    // MARK: - Отпуск и больничные

    /// Дни, которые отметятся отпуском или больничным: рабочие дни промежутка без уже отмеченных и без дней со сменой
    /// (они оплачены работой).
    func absenceDaysToMark(from: Date, to: Date) -> [Date] {
        let taken = Set(data.absences.map { calendar.workDay(of: $0.day) })
            .union(data.shifts.map { calendar.workDay(of: $0.start) })
        return LeaveCalculator.markableDays(from: from, to: to, calendar: calendar).filter { !taken.contains($0) }
    }

    /// Отметить отпуск или больничный на рабочие дни промежутка (без пятниц, суббот и праздников), кроме уже
    /// отмеченных и дней со сменой. Возвращает, сколько дней отмечено.
    @discardableResult
    func addAbsences(_ kind: AbsenceKind, from: Date, to: Date, note: String) -> Int {
        let days = absenceDaysToMark(from: from, to: to)
        guard !days.isEmpty else { return 0 }
        data.absences += days.map { Absence(day: $0, kind: kind, note: note) }
        data.absences.sort { $0.day < $1.day }
        scheduleSave()
        return days.count
    }

    func deleteAbsence(_ id: UUID) {
        data.absences.removeAll { $0.id == id }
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
        L10n.applyDirectionToUIKit()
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

    // MARK: - Доплаты (бонусы, чаевые, разовые)

    /// Новая доплата добавляется, прежняя (по `id`) — заменяется.
    func saveExtra(_ extra: MonthExtra) {
        if let index = data.extras.firstIndex(where: { $0.id == extra.id }) {
            data.extras[index] = extra
        } else {
            data.extras.append(extra)
        }
        scheduleSave()
    }

    func deleteExtra(_ id: UUID) {
        data.extras.removeAll { $0.id == id }
        scheduleSave()
    }

    // MARK: - Резервная копия

    /// Сколько копий «до восстановления» хранится в папке приложения.
    static let safetyCopiesKept = 5

    /// Копия всех данных на сейчас. Ключа Claude в ней нет: он в связке ключей, не в данных.
    func makeBackup() -> BackupFile {
        BackupFile(data: data, createdAt: clock.now)
    }

    /// Заменить данные копией. Сначала текущие данные сохраняются отдельным файлом
    /// `before-restore-<время>.json` в папке приложения; не получилось — данные не трогаются.
    /// Вход по Face ID остаётся как на этом iPhone: копия с другого телефона не должна закрыть или открыть Netto.
    @discardableResult
    func restore(_ backup: BackupFile) throws -> URL {
        // Данные ещё числятся запертыми — сначала открыть: копия «до восстановления» должна получить настоящие.
        retryLockedData()
        let fm = FileManager.default
        try fm.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let safety = store.directory
            .appendingPathComponent("before-restore-\(Int(clock.now.timeIntervalSince1970)).json")
        try store.export(data, to: safety)
        for name in safetyCopyNames().dropLast(Self.safetyCopiesKept) {
            try? fm.removeItem(at: store.directory.appendingPathComponent(name))
        }

        var restored = backup.data
        restored.settings.appLock = data.settings.appLock
        restored.settings.appLockDelaySeconds = data.settings.appLockDelaySeconds
        saveTask?.cancel()
        saveTask = nil
        data = restored
        revision &+= 1
        // Восстановили сами — данные снова настоящие: их можно сохранять и копировать.
        dataLocked = false
        autoBackupAllowed = true
        applyCountry()
        flush()
        return safety
    }

    /// Файлы копий «до восстановления», от старых к новым (в имени — время в секундах).
    private func safetyCopyNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.directory.path)) ?? [])
            .filter { $0.hasPrefix("before-restore-") && $0.hasSuffix(".json") }
            .sorted { $0.count != $1.count ? $0.count < $1.count : $0 < $1 }
    }

    /// Последняя копия «до восстановления»: файл и когда он сделан. nil — восстановлений ещё не было.
    func latestSafetyCopy() -> (url: URL, date: Date)? {
        guard let name = safetyCopyNames().last,
              let seconds = TimeInterval(name.dropFirst("before-restore-".count).dropLast(".json".count)) else { return nil }
        return (store.directory.appendingPathComponent(name), Date(timeIntervalSince1970: seconds))
    }

    /// Прочитать последнюю копию «до восстановления» — чтобы показать, что в ней, и вернуть данные.
    func readLatestSafetyCopy() throws -> BackupFile {
        guard let copy = latestSafetyCopy() else { throw BackupError.notBackup }
        var backup = try BackupFile.decode(try Data(contentsOf: copy.url))
        backup.createdAt = backup.createdAt ?? copy.date
        return backup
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
        // Файл заперт: чистый лист из памяти не должен лечь поверх настоящих данных.
        guard !dataLocked else { return }
        do {
            try store.save(data)
            if savedRevision != revision {
                savedRevision = revision
                AutoBackupService.shared.markChanged(at: clock.now)
            }
        } catch {
            storageProblem = L("Не получилось сохранить изменения: %@", error.localizedDescription)
        }
    }

    private func scheduleSave() {
        revision &+= 1
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }
}
