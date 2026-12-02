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

    @ObservationIgnored private let store: JSONFileStore
    @ObservationIgnored let clock: Clock
    @ObservationIgnored let calendar = IsraelCalendar.shared
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    init(store: JSONFileStore, clock: Clock) {
        self.store = store
        self.clock = clock
        data = store.load() ?? AppData(job: JobRules(hourlyRate: Decimal(string: "35.40")!))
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

    func startShift() {
        guard activeShift == nil else { return }
        let start = clock.now.flooredToMinute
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

    /// «Начал в 8:00, забыл отметиться».
    func setActiveStart(_ date: Date) {
        guard let index = activeIndex else { return }
        data.shifts[index].start = min(date.flooredToMinute, clock.now)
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
        let end = shift.end ?? .distantFuture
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
        data.job = job
        scheduleSave()
    }

    func update(tax: TaxProfile) {
        data.tax = tax
        scheduleSave()
    }

    func update(settings: AppSettings) {
        data.settings = settings
        scheduleSave()
    }

    /// Приветственный экран пройден: запомнить ставку и больше его не показывать.
    func completeOnboarding(hourlyRate: Decimal) {
        data.job.hourlyRate = hourlyRate
        data.settings.onboardingDone = true
        flush()
    }

    // MARK: - Сохранение

    /// Немедленно записать на диск (при уходе в фон и в тестах).
    func flush() {
        saveTask?.cancel()
        saveTask = nil
        try? store.save(data)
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
