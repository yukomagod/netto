import Foundation
import Observation
import NettoCore

enum ShiftError: Error, Equatable {
    case overlaps(UUID)
    case endBeforeStart
    /// Записанная смена начинается совсем скоро: скорее всего, это та же смена — часы посчитались бы дважды.
    case startsSoon(UUID)
    /// Перерывы идущей смены: вне смены, в будущем, пересекаются или открыт не последний.
    case badBreaks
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

    /// Хранилище активной работы.
    @ObservationIgnored private var store: JSONFileStore
    @ObservationIgnored private let catalog: JobCatalog
    /// Меняется при переключении работ, чтобы экраны перечитали список.
    private(set) var jobsRevision = 0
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
        let catalog = JobCatalog(base: store.directory)
        self.catalog = catalog
        let store = catalog.store(for: catalog.activeID)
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
        // С секунды нажатия: оплачиваются полные минуты от начала, не от начала минуты.
        let start = clock.now.floored(toMinutes: data.settings.shiftRoundingMinutes)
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
        let end = shift.clippedEnd(max(clock.now.floored(toMinutes: data.settings.shiftRoundingMinutes), shift.start), among: data.shifts)
        guard end.timeIntervalSince(shift.start) >= 60 else {
            // «Начал и сразу закончил» меньше чем за минуту — смены не было, пустой строки в списке не нужно.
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
        // Перерыв — с той секунды, когда нажали (как начало и конец смены): таймер на плашке не прыгает на минуту.
        let now = clock.now.floored(toMinutes: data.settings.shiftRoundingMinutes)
        if let open = data.shifts[index].breaks.lastIndex(where: { $0.end == nil }) {
            data.shifts[index].breaks[open].end = now
        } else {
            data.shifts[index].breaks.append(BreakPeriod(start: now))
        }
        data.shifts[index].updatedAt = clock.now
        scheduleSave()
    }

    /// Правка перерывов идущей смены прямо на ней: время и удаление. Перерыв — внутри смены и до «сейчас», без
    /// пересечений; открытым (без конца) может быть только последний.
    func setActiveBreaks(_ breaks: [BreakPeriod]) throws {
        guard let index = activeIndex else { return }
        let now = clock.now
        let sorted = breaks.sorted { $0.start < $1.start }
        var previousEnd = data.shifts[index].start
        for (position, period) in sorted.enumerated() {
            let closedOK = period.end.map { $0 >= period.start && $0 <= now } ?? (position == sorted.count - 1)
            guard period.start >= previousEnd, period.start <= now, closedOK else { throw ShiftError.badBreaks }
            previousEnd = period.end ?? period.start
        }
        data.shifts[index].breaks = sorted
        data.shifts[index].updatedAt = clock.now
        scheduleSave()
    }

    /// Начало и перерывы идущей смены разом: либо применились оба, либо ничего (ошибка второго откатывает первое).
    func updateActive(start: Date?, breaks: [BreakPeriod]?) throws {
        let snapshot = data.shifts
        do {
            if let start { try setActiveStart(start) }
            if let breaks { try setActiveBreaks(breaks) }
        } catch {
            data.shifts = snapshot
            throw error
        }
    }

    /// Перерыв нажали случайно: идущий перерыв убирается совсем, это время считается рабочим.
    func cancelBreak() {
        guard let index = activeIndex,
              let open = data.shifts[index].breaks.lastIndex(where: { $0.end == nil }) else { return }
        data.shifts[index].breaks.remove(at: open)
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

    /// Отметить или снять выходной (день, когда я точно не работаю). Только сегодня и дальше.
    func togglePlannedOff(_ day: Date) {
        let start = calendar.workDay(of: day)
        if let index = data.plannedOff.firstIndex(where: { calendar.workDay(of: $0) == start }) {
            data.plannedOff.remove(at: index)
        } else {
            data.plannedOff.append(start)
            data.plannedOff.sort()
        }
        scheduleSave()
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

    // MARK: - Места работы

    /// Список работ; имя активной берётся из её данных.
    var jobs: [JobEntry] {
        _ = jobsRevision
        return catalog.jobs.map { entry in
            entry.id == catalog.activeID ? JobEntry(id: entry.id, name: data.job.name) : entry
        }
    }

    var activeJobID: UUID {
        _ = jobsRevision
        return catalog.activeID
    }

    /// Новая работа: ставка, налоги и страна как у текущей, без смен. Не переключает на неё.
    func addJob(name: String, hourlyRate: Decimal = 0) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !dataLocked else { return nil }
        catalog.rename(catalog.activeID, to: data.job.name)
        var fresh = data
        fresh.shifts = []
        fresh.extras = []
        fresh.absences = []
        fresh.plannedOff = []
        fresh.trips = []
        fresh.job.name = trimmed
        fresh.job.hourlyRate = max(0, hourlyRate)
        let entry = catalog.add(name: trimmed)
        do {
            try catalog.store(for: entry.id).save(fresh)
        } catch {
            catalog.remove(entry.id)
            storageProblem = L("Не получилось сохранить изменения: %@", error.localizedDescription)
            return nil
        }
        flush()
        jobsRevision &+= 1
        return entry.id
    }

    /// Переключиться на другую работу. Нельзя, пока идёт смена.
    @discardableResult
    func switchJob(to id: UUID) -> Bool {
        guard id != catalog.activeID, catalog.jobs.contains(where: { $0.id == id }),
              activeShift == nil, !dataLocked else { return false }
        flush()
        let target = catalog.store(for: id)
        switch target.read() {
        case .loaded, .empty: break
        default: return false
        }
        catalog.rename(catalog.activeID, to: data.job.name)
        catalog.setActive(id)
        loadActiveJob()
        return true
    }

    func renameJob(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if id == catalog.activeID {
            var job = data.job
            job.name = trimmed
            update(job: job)
        }
        catalog.rename(id, to: trimmed)
        jobsRevision &+= 1
    }

    /// Удалить работу вместе с её данными. Последнюю удалить нельзя.
    @discardableResult
    func deleteJob(_ id: UUID) -> Bool {
        let wasActive = id == catalog.activeID
        if wasActive { catalog.rename(id, to: data.job.name) }
        guard catalog.remove(id) else { return false }
        if wasActive {
            saveTask?.cancel()
            saveTask = nil
            loadActiveJob()
        } else {
            jobsRevision &+= 1
        }
        return true
    }

    /// Прочитать данные активной работы из каталога; настройки приложения остаются общими.
    private func loadActiveJob() {
        let shared = data.settings
        store = catalog.store(for: catalog.activeID)
        var loaded = data
        switch store.read() {
        case let .loaded(saved): loaded = saved
        default:
            loaded = AppData(job: JobRules(hourlyRate: data.job.hourlyRate))
            loaded.job.name = catalog.jobs.first { $0.id == catalog.activeID }?.name ?? ""
        }
        loaded.settings = shared
        data = loaded
        applyCountry()
        jobsRevision &+= 1
        scheduleSave()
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
