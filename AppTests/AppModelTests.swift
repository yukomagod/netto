import XCTest
import NettoCore
@testable import Netto

/// Тестовые часы: время двигает сам тест.
final class FixedClock: Clock {
    var now: Date
    init(_ now: Date) { self.now = now }
}

final class AppModelTests: XCTestCase {
    private var dir: URL!
    private let c = IsraelCalendar.shared

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        IsraelCalendar.use(.israel, state: nil)
        Fmt.refreshTimeZone()
        // Модель ставит язык и валюту на всё приложение — вернуть, как ждут другие тесты.
        L10n.language = .ru
        Fmt.apply(language: .ru)
        Fmt.currencyCode = "ILS"
    }

    /// Языки телефона заданы явно: первый запуск берёт язык из них.
    @MainActor
    private func model(_ clock: FixedClock, languages: [String] = ["ru-RU"]) -> AppModel {
        AppModel(store: JSONFileStore(directory: dir), clock: clock, preferredLanguages: languages)
    }

    /// Первый запуск — на языке телефона; сохранённые данные — на своём языке (I10).
    @MainActor
    func testFirstLaunchTakesPhoneLanguageOnly() {
        let clock = FixedClock(c.date(2026, 12, 2, 9, 0))
        let fresh = model(clock, languages: ["uk-UA", "en-US"])
        XCTAssertEqual(fresh.data.settings.language, .uk)
        XCTAssertEqual(L10n.language, .uk)
        var settings = fresh.data.settings
        settings.language = .en
        fresh.update(settings: settings)
        fresh.flush()
        let relaunched = model(clock, languages: ["uk-UA"])
        XCTAssertEqual(relaunched.data.settings.language, .en)
    }

    /// Новый пользователь не из Израиля: цель дня — 8 ч, а не израильские 8:36 (I9).
    @MainActor
    func testOnboardingTakesCountryWorkday() {
        let m = model(FixedClock(c.date(2026, 12, 2, 9, 0)))
        m.completeOnboarding(hourlyRate: 15, country: .uk)
        XCTAssertEqual(m.data.job.dailyGoal, .hours(minutes: 480))
        let israeli = AppModel(store: JSONFileStore(directory: dir.appendingPathComponent("il")),
                               clock: FixedClock(c.date(2026, 12, 2, 9, 0)), preferredLanguages: ["ru"])
        israeli.completeOnboarding(hourlyRate: 45)
        XCTAssertEqual(israeli.data.job.dailyGoal, .hours(minutes: 516))
    }

    @MainActor
    func testActiveShiftSurvivesRelaunch() throws {
        let clock = FixedClock(c.date(2026, 11, 12, 8, 0))
        let first = model(clock)
        try first.startShift()
        first.flush()
        let second = model(clock)
        XCTAssertEqual(second.activeShift?.start, c.date(2026, 11, 12, 8, 0))
    }

    /// Записанная смена начинается через 5 минут — «Начать смену» отказывает и называет её время.
    @MainActor
    func testStartRefusedRightBeforeRecordedShift() throws {
        let clock = FixedClock(c.date(2026, 12, 3, 7, 55))
        let m = model(clock)
        try m.save(Shift.manual(start: c.date(2026, 12, 3, 8, 0), end: c.date(2026, 12, 3, 17, 0), breakMinutes: 0))
        XCTAssertThrowsError(try m.startShift()) { error in
            XCTAssertTrue(m.startRefusal(error).contains(Fmt.time(c.date(2026, 12, 3, 8, 0))))
        }
        XCTAssertNil(m.activeShift)
    }

    /// Таймер забыли выключить, и он дошёл до заранее записанной вечерней смены — смена заканчивается на её начале.
    @MainActor
    func testEndStopsAtPlannedEveningShift() throws {
        let clock = FixedClock(c.date(2026, 12, 3, 7, 0))
        let m = model(clock)
        try m.save(Shift.manual(start: c.date(2026, 12, 3, 18, 0), end: c.date(2026, 12, 3, 22, 0), breakMinutes: 0))
        clock.now = c.date(2026, 12, 3, 8, 0)
        try m.startShift()
        clock.now = c.date(2026, 12, 3, 19, 0)
        m.endShift()
        XCTAssertEqual(m.data.shifts.first { $0.source == .timer }?.end, c.date(2026, 12, 3, 18, 0))
    }

    /// Демо на иврите или английском — и название работы на этом языке (скриншоты).
    func testDemoJobNameFollowsLanguage() {
        let data = DemoData.make(.active, now: c.date(2026, 12, 3, 12, 0))
        XCTAssertEqual(DemoData.customized(data, language: .he, country: nil, state: nil).job.name, "מחסן")
        XCTAssertEqual(DemoData.customized(data, language: .en, country: nil, state: nil).job.name, "Warehouse")
        XCTAssertEqual(DemoData.customized(data, language: .ru, country: nil, state: nil).job.name, "Склад")
    }

    @MainActor
    func testOverlappingShiftRejected() throws {
        let m = model(FixedClock(c.date(2026, 11, 20)))
        try m.save(Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 17, 0), breakMinutes: 0))
        XCTAssertThrowsError(try m.save(Shift.manual(start: c.date(2026, 11, 12, 16, 0),
                                                    end: c.date(2026, 11, 12, 20, 0), breakMinutes: 0))) { error in
            guard let shiftError = error as? ShiftError, case .overlaps = shiftError else {
                return XCTFail("expected overlaps, got \(error)")
            }
        }
    }

    @MainActor
    func testNoLengthLimit() {
        let m = model(FixedClock(c.date(2026, 11, 20)))
        XCTAssertNoThrow(try m.save(Shift.manual(start: c.date(2026, 11, 1, 6, 0),
                                                end: c.date(2026, 11, 2, 12, 0), breakMinutes: 0)))
    }

    @MainActor
    func testLongShiftReminderOptional() throws {
        let m = model(FixedClock(c.date(2026, 11, 12, 8, 0)))
        try m.startShift()
        XCTAssertNil(m.longShiftReminderDate)
        var settings = m.data.settings
        settings.longShiftReminderHours = 14
        m.update(settings: settings)
        XCTAssertEqual(m.longShiftReminderDate, c.date(2026, 11, 12, 22, 0))
    }

    @MainActor
    func testBreakToggle() throws {
        let clock = FixedClock(c.date(2026, 11, 12, 8, 0))
        let m = model(clock)
        try m.startShift()
        clock.now = c.date(2026, 11, 12, 12, 0)
        m.toggleBreak()
        clock.now = c.date(2026, 11, 12, 12, 30)
        m.toggleBreak()
        clock.now = c.date(2026, 11, 12, 17, 0)
        m.endShift()
        let shift = m.data.shifts[0]
        XCTAssertEqual(PaidMinutes.minuteStarts(of: shift, now: clock.now).count, 510)
    }

    @MainActor
    func testEditFreeAndUnlimited() throws {
        let m = model(FixedClock(c.date(2026, 11, 20)))
        try m.save(Shift.manual(start: c.date(2026, 8, 3, 8, 0), end: c.date(2026, 8, 3, 16, 0), breakMinutes: 0))
        var edited = m.data.shifts[0]
        edited.end = c.date(2026, 8, 3, 17, 0)
        try m.save(edited)
        XCTAssertEqual(m.data.shifts.count, 1)
        XCTAssertEqual(m.data.shifts[0].end, c.date(2026, 8, 3, 17, 0))
        XCTAssertEqual(m.data.shifts[0].updatedAt, c.date(2026, 11, 20))
    }

    @MainActor
    func testCompleteOnboardingIsRemembered() {
        let clock = FixedClock(c.date(2026, 12, 2, 9, 0))
        let first = model(clock)
        XCTAssertFalse(first.data.settings.onboardingDone)
        first.completeOnboarding(hourlyRate: 50)
        XCTAssertTrue(first.data.settings.onboardingDone)
        XCTAssertEqual(first.data.job.hourlyRate, 50)
        let relaunched = model(clock)
        XCTAssertTrue(relaunched.data.settings.onboardingDone)
        XCTAssertEqual(relaunched.data.job.hourlyRate, 50)
    }

    @MainActor
    func testOnboardingCurrencyPicksCountryLaws() {
        let m = model(FixedClock(c.date(2026, 12, 2, 9, 0)))
        m.completeOnboarding(hourlyRate: 120, country: .ukraine)
        XCTAssertEqual(m.data.job.jurisdiction, .ukraine)
        XCTAssertEqual(m.data.settings.currencyCode, "UAH")
        XCTAssertEqual(m.data.job.hourlyRate, 120)
        XCTAssertEqual(m.data.job.overtimeTiers, [OvertimeTier(afterMinutes: 480, percent: 200)])
        XCTAssertEqual(m.data.job.restWindow, .weekend)
    }

    @MainActor
    func testActiveStartCannotOverlapAnotherShift() throws {
        let m = model(FixedClock(c.date(2026, 11, 12, 12, 5)))
        try m.save(Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 12, 0), breakMinutes: 0))
        try m.startShift()
        XCTAssertThrowsError(try m.setActiveStart(c.date(2026, 11, 12, 8, 0)))
        XCTAssertEqual(m.activeShift?.start, c.date(2026, 11, 12, 12, 5))
        XCTAssertNoThrow(try m.setActiveStart(c.date(2026, 11, 12, 12, 0)))
    }

    /// «Начать смену» из «Команд» (например, когда открыл приложение, где отмечаешься на работе): смена
    /// начинается и сразу на диске; открыл приложение второй раз — та же смена.
    @MainActor
    func testStartShiftFromShortcuts() throws {
        let m = model(FixedClock(c.date(2026, 11, 12, 9, 0)))
        try ShiftActions.start(in: m)
        XCTAssertEqual(m.activeShift?.start, c.date(2026, 11, 12, 9, 0))
        try ShiftActions.start(in: m)
        XCTAssertEqual(m.data.shifts.count, 1)
        XCTAssertEqual(model(FixedClock(c.date(2026, 11, 12, 9, 1))).activeShift?.start, c.date(2026, 11, 12, 9, 0),
                       "смена уже на диске: приложение могли усыпить сразу после действия")
    }

    /// Время занято записанной сменой — «Команды» покажут понятный текст, смена не начинается.
    @MainActor
    func testStartShiftFromShortcutsInsideRecordedShift() throws {
        let m = model(FixedClock(c.date(2026, 11, 12, 9, 0)))
        try m.save(Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 17, 0), breakMinutes: 0))
        XCTAssertThrowsError(try ShiftActions.start(in: m)) { error in
            XCTAssertEqual(error.localizedDescription,
                           L("Сейчас уже идёт смена, записанная вручную. Поправь её во вкладке «Смены»."))
        }
        XCTAssertNil(m.activeShift)
    }

    /// Карточка месяца: полный расчёт раз в минуту, секунды — долей идущей минуты; новые данные — сразу.
    @MainActor
    func testMonthCardCacheTicksAndSeesNewData() throws {
        let clock = FixedClock(c.date(2026, 11, 12, 9, 0))
        let m = model(clock)
        try m.startShift()
        clock.now = c.date(2026, 11, 12, 11, 0)
        let month = YearMonth(year: 2026, month: 11)
        let cache = MonthCardCache()
        let atMinute = cache.live(model: m, month: month, now: clock.now)
        let halfway = cache.live(model: m, month: month, now: clock.now.addingTimeInterval(30))
        XCTAssertEqual(halfway.result.paidMinutes, atMinute.result.paidMinutes, "в пределах минуты — те же полные минуты")
        XCTAssertGreaterThan(halfway.result.gross, atMinute.result.gross, "но брутто растёт с долей минуты")
        XCTAssertGreaterThan(halfway.minutes, atMinute.minutes)
        let past = cache.live(model: m, month: YearMonth(year: 2026, month: 10), now: clock.now.addingTimeInterval(30))
        XCTAssertEqual(past.minutes, Decimal(past.result.paidMinutes), "прошлый месяц не тикает от сегодняшней смены")
        try m.save(Shift.manual(start: c.date(2026, 11, 10, 8, 0), end: c.date(2026, 11, 10, 16, 0), breakMinutes: 0))
        let withNew = cache.live(model: m, month: month, now: clock.now.addingTimeInterval(40))
        XCTAssertGreaterThan(withNew.result.gross, halfway.result.gross, "новая смена — сразу, не через минуту")
    }

    /// Ночная смена через конец месяца: расчёт кладёт её в месяц начала — там же тикают и секунды,
    /// а не в месяце, который идёт на часах.
    @MainActor
    func testNightShiftAcrossMonthEndTicksInItsStartMonth() throws {
        let clock = FixedClock(c.date(2026, 11, 30, 22, 0))
        let m = model(clock)
        try m.startShift()
        clock.now = c.date(2026, 12, 1, 1, 0)
        let november = YearMonth(year: 2026, month: 11)
        let december = YearMonth(year: 2026, month: 12)
        XCTAssertEqual(MonthCardCache.shiftMonth(model: m), november)
        XCTAssertTrue(MonthCardCache.ticks(model: m, month: november))
        XCTAssertFalse(MonthCardCache.ticks(model: m, month: december))
        let cache = MonthCardCache()
        let atMinute = cache.live(model: m, month: november, now: clock.now)
        let halfway = cache.live(model: m, month: november, now: clock.now.addingTimeInterval(30))
        XCTAssertGreaterThan(atMinute.result.gross, 0, "смена посчитана в ноябре")
        XCTAssertGreaterThan(halfway.result.gross, atMinute.result.gross, "и ноябрь растёт с долей минуты")
        let next = MonthCardCache().live(model: m, month: december, now: clock.now.addingTimeInterval(30))
        XCTAssertEqual(next.minutes, Decimal(next.result.paidMinutes), "декабрь от этой смены не тикает")
        XCTAssertEqual(next.result.gross, m.month(december).gross)

        // Перерыв и «по минутам» — секунды не тикают.
        m.toggleBreak()
        XCTAssertFalse(MonthCardCache.ticks(model: m, month: november))
        m.toggleBreak()
        var settings = m.data.settings
        settings.earningsDisplay = .perMinute
        m.update(settings: settings)
        XCTAssertFalse(MonthCardCache.ticks(model: m, month: november))
    }

    @MainActor
    func testStartRefusedInsideRecordedShift() throws {
        let m = model(FixedClock(c.date(2026, 11, 12, 9, 0)))
        try m.save(Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 17, 0), breakMinutes: 0))
        XCTAssertThrowsError(try m.startShift())
        XCTAssertNil(m.activeShift)
    }

    /// Отпуск на день со сменой не отмечается: этот день уже оплачен работой.
    @MainActor
    func testAbsenceSkipsDaysWithShifts() throws {
        let m = model(FixedClock(c.date(2026, 12, 20, 12, 0)))
        try m.save(Shift.manual(start: c.date(2026, 12, 7, 8, 0), end: c.date(2026, 12, 7, 16, 0), breakMinutes: 0))
        XCTAssertEqual(m.addAbsences(.vacation, from: c.date(2026, 12, 6), to: c.date(2026, 12, 8), note: ""), 2)
        XCTAssertEqual(m.data.absences.map(\.day), [c.date(2026, 12, 6), c.date(2026, 12, 8)])
    }

    @MainActor
    func testUnreadableDataIsKeptAside() throws {
        try "{oops".write(to: dir.appendingPathComponent("data.json"), atomically: true, encoding: .utf8)
        let m = model(FixedClock(c.date(2026, 12, 2, 9, 0)))
        XCTAssertNotNil(m.storageProblem)
        XCTAssertTrue(m.data.shifts.isEmpty)
        m.flush()
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(names.filter { $0.hasPrefix("unreadable-") }.count, 1)
    }

    /// Начало идущей смены поправили на позже: перерыв до нового начала пропадает, а шедший через него
    /// начинается с нового начала — иначе он вычитался бы из чужого времени.
    /// Перерыв — с секунды нажатия, а не с начала минуты; «Отменить перерыв» убирает идущий перерыв совсем.
    @MainActor
    func testBreakStartsAtTheSecondAndCanBeCancelled() throws {
        let clock = FixedClock(c.date(2026, 11, 12, 8, 0))
        let m = model(clock)
        try m.startShift()
        let pressed = c.date(2026, 11, 12, 9, 0).addingTimeInterval(37)
        clock.now = pressed
        m.toggleBreak()
        XCTAssertEqual(m.activeShift?.breaks.first?.start, pressed)
        XCTAssertTrue(m.isOnBreak)
        m.cancelBreak()
        XCTAssertFalse(m.isOnBreak)
        XCTAssertTrue(m.activeShift?.breaks.isEmpty ?? false)
        m.cancelBreak()
        XCTAssertTrue(m.activeShift?.breaks.isEmpty ?? false, "без перерыва — ничего не делает")
    }

    /// Перерывы идущей смены правятся прямо на ней: сдвиг, удаление; вне смены или внахлёст — ошибка, данные целы.
    @MainActor
    func testActiveBreaksCanBeEditedAndRejectedWhenInvalid() throws {
        let clock = FixedClock(c.date(2026, 11, 12, 8, 0))
        let m = model(clock)
        try m.startShift()
        clock.now = c.date(2026, 11, 12, 9, 0)
        m.toggleBreak()
        clock.now = c.date(2026, 11, 12, 9, 30)
        m.toggleBreak()
        clock.now = c.date(2026, 11, 12, 12, 0)
        let moved = BreakPeriod(start: c.date(2026, 11, 12, 10, 0), end: c.date(2026, 11, 12, 10, 20))
        try m.setActiveBreaks([moved])
        XCTAssertEqual(m.activeShift?.breaks, [moved])
        try m.setActiveBreaks([])
        XCTAssertTrue(m.activeShift?.breaks.isEmpty ?? false)
        try m.setActiveBreaks([moved])
        XCTAssertThrowsError(try m.setActiveBreaks([BreakPeriod(start: c.date(2026, 11, 12, 7, 0), end: c.date(2026, 11, 12, 7, 30))]),
                             "до начала смены")
        XCTAssertThrowsError(try m.setActiveBreaks([BreakPeriod(start: c.date(2026, 11, 12, 11, 0), end: c.date(2026, 11, 12, 13, 0))]),
                             "после «сейчас»")
        XCTAssertThrowsError(try m.setActiveBreaks([moved, BreakPeriod(start: c.date(2026, 11, 12, 10, 10), end: c.date(2026, 11, 12, 10, 30))]),
                             "внахлёст")
        XCTAssertThrowsError(try m.setActiveBreaks([BreakPeriod(start: c.date(2026, 11, 12, 9, 0), end: nil), moved]),
                             "открытым может быть только последний")
        XCTAssertEqual(m.activeShift?.breaks, [moved], "после ошибок перерывы прежние")
        // Начало и перерывы — разом: ошибка в перерывах откатывает и начало.
        let startBefore = try XCTUnwrap(m.activeShift?.start)
        XCTAssertThrowsError(try m.updateActive(start: startBefore.addingTimeInterval(600),
                                                breaks: [BreakPeriod(start: c.date(2026, 11, 12, 7, 0), end: nil)]))
        XCTAssertEqual(m.activeShift?.start, startBefore, "начало не сдвинулось")
        XCTAssertEqual(m.activeShift?.breaks, [moved])
    }

    @MainActor
    func testLaterActiveStartDropsEarlierBreaks() throws {
        let clock = FixedClock(c.date(2026, 11, 12, 8, 0))
        let m = model(clock)
        try m.startShift()
        clock.now = c.date(2026, 11, 12, 9, 0)
        m.toggleBreak()
        clock.now = c.date(2026, 11, 12, 9, 30)
        m.toggleBreak()
        clock.now = c.date(2026, 11, 12, 10, 0)
        m.toggleBreak()
        clock.now = c.date(2026, 11, 12, 11, 0)
        m.toggleBreak()
        clock.now = c.date(2026, 11, 12, 12, 0)
        try m.setActiveStart(c.date(2026, 11, 12, 10, 30))
        let breaks = m.activeShift?.breaks ?? []
        XCTAssertEqual(breaks.map(\.start), [c.date(2026, 11, 12, 10, 30)])
        XCTAssertEqual(breaks.map(\.end), [c.date(2026, 11, 12, 11, 0)])
    }

    /// Нажал «Начать» и сразу «Закончить» — пустая смена в 0 минут не остаётся в списке.
    @MainActor
    func testEndingRightAwayLeavesNoEmptyShift() throws {
        let clock = FixedClock(c.date(2026, 11, 12, 8, 0))
        let m = model(clock)
        try m.startShift()
        clock.now = c.date(2026, 11, 12, 8, 0).addingTimeInterval(40)
        m.endShift()
        XCTAssertNil(m.activeShift)
        XCTAssertTrue(m.data.shifts.isEmpty)
    }

    /// Файл данных есть, но не открывается (телефон ещё не разблокирован после включения): Netto не затирает
    /// его пустыми данными и не делает с пустых данных автокопию.
    @MainActor
    func testLockedDataIsNotOverwritten() throws {
        let first = model(FixedClock(c.date(2026, 12, 2, 9, 0)))
        try first.save(Shift.manual(start: c.date(2026, 12, 1, 8, 0), end: c.date(2026, 12, 1, 16, 0), breakMinutes: 0))
        first.flush()
        let file = dir.appendingPathComponent("data.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        let locked = model(FixedClock(c.date(2026, 12, 2, 9, 5)))
        XCTAssertNotNil(locked.storageProblem)
        XCTAssertFalse(locked.autoBackupAllowed)
        locked.flush()
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        XCTAssertEqual(model(FixedClock(c.date(2026, 12, 2, 9, 10))).data.shifts.count, 1)
        // iPhone разблокировали — те же данные открываются без перезапуска.
        locked.retryLockedData()
        XCTAssertEqual(locked.data.shifts.count, 1)
        XCTAssertTrue(locked.autoBackupAllowed)
        XCTAssertNil(locked.storageProblem)
    }

    /// Данные не прочитались и начались с чистого листа — автокопия не пишет пустые данные поверх сегодняшней
    /// копии, пока данные не восстановлены из копии.
    @MainActor
    func testNoAutoBackupOfLostData() throws {
        try "{oops".write(to: dir.appendingPathComponent("data.json"), atomically: true, encoding: .utf8)
        let m = model(FixedClock(c.date(2026, 12, 2, 9, 0)))
        XCTAssertFalse(m.autoBackupAllowed)
        try m.restore(BackupFile(data: AppData(job: JobRules(hourlyRate: 45)), createdAt: c.date(2026, 12, 1)))
        XCTAssertTrue(m.autoBackupAllowed)
        XCTAssertTrue(model(FixedClock(c.date(2026, 12, 2, 9, 10))).autoBackupAllowed)
    }

    /// Запертый файл, открывшись, оказался повреждён — Netto откладывает его, как при запуске, и снова сохраняет.
    @MainActor
    func testRetryOfDamagedLockedDataStartsSaving() throws {
        let file = dir.appendingPathComponent("data.json")
        try "{oops".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        let m = model(FixedClock(c.date(2026, 12, 2, 9, 0)))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        m.retryLockedData()
        try m.save(Shift.manual(start: c.date(2026, 12, 1, 8, 0), end: c.date(2026, 12, 1, 16, 0), breakMinutes: 0))
        m.flush()
        XCTAssertEqual(JSONFileStore(directory: dir).load()?.shifts.count, 1)
        XCTAssertFalse(m.autoBackupAllowed)
    }

    /// «Восстановить из копии», пока данные ещё числятся запертыми: сначала открыть их — копия «до восстановления»
    /// получает настоящие данные, а не чистый лист.
    @MainActor
    func testRestoreWhileLockedKeepsTheRealDataAside() throws {
        let first = model(FixedClock(c.date(2026, 12, 2, 9, 0)))
        try first.save(Shift.manual(start: c.date(2026, 12, 1, 8, 0), end: c.date(2026, 12, 1, 16, 0), breakMinutes: 0))
        first.flush()
        let file = dir.appendingPathComponent("data.json")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        let locked = model(FixedClock(c.date(2026, 12, 2, 9, 5)))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        let safety = try locked.restore(BackupFile(data: AppData(job: JobRules(hourlyRate: 45)),
                                                   createdAt: c.date(2026, 12, 1)))
        XCTAssertEqual(try JSONDecoder().decode(AppData.self, from: Data(contentsOf: safety)).shifts.count, 1)
    }
}
