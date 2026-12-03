import XCTest
import NettoCore
@testable import Netto

/// Резервная копия (сохранить → восстановить, плохой файл) и доплаты в модели и отчёте.
final class BackupExtrasTests: XCTestCase {
    private var dir: URL!
    private let c = IsraelCalendar.shared
    private let november = YearMonth(year: 2026, month: 11)

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        L10n.language = .ru
        Fmt.apply(language: .ru)
        Fmt.currencyCode = "ILS"
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
        IsraelCalendar.use(.israel, state: nil)
        Fmt.refreshTimeZone()
        L10n.language = .ru
        Fmt.apply(language: .ru)
        Fmt.currencyCode = "ILS"
    }

    @MainActor
    private func model(_ folder: String, _ clock: FixedClock) -> AppModel {
        AppModel(store: JSONFileStore(directory: dir.appendingPathComponent(folder)), clock: clock,
                 preferredLanguages: ["ru-RU"])
    }

    /// Модель с данными: смена, доплата, поездка.
    @MainActor
    private func filled(_ folder: String, _ clock: FixedClock) throws -> AppModel {
        let m = model(folder, clock)
        m.completeOnboarding(hourlyRate: 45)
        try m.save(Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 17, 0), breakMinutes: 30))
        m.saveExtra(MonthExtra(month: november, title: "Премия", amount: 500, kind: .bonus))
        m.addTrip(Trip(start: c.date(2026, 11, 12, 7, 0), end: c.date(2026, 11, 12, 8, 0), meters: 60_000))
        return m
    }

    private func safetyCopies(_ folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent(folder).path)) ?? [])
            .filter { $0.hasPrefix("before-restore-") }
    }

    // MARK: - Резервная копия

    @MainActor
    func testBackupExportImportRoundTrip() throws {
        let clock = FixedClock(c.date(2026, 12, 3, 10, 0))
        let source = try filled("source", clock)
        let bytes = try source.makeBackup().encoded()
        XCTAssertTrue(String(decoding: bytes, as: UTF8.self).contains("netto-backup"))

        let target = model("target", clock)
        target.completeOnboarding(hourlyRate: 30)
        try target.save(Shift.manual(start: c.date(2026, 10, 5, 9, 0), end: c.date(2026, 10, 5, 15, 0), breakMinutes: 0))
        let before = target.data
        XCTAssertNotEqual(before, source.data)

        let backup = try BackupFile.decode(bytes)
        XCTAssertEqual(backup.createdAt, c.date(2026, 12, 3, 10, 0))
        let safety = try target.restore(backup)

        XCTAssertEqual(target.data, source.data, "после восстановления данные — как в копии")
        XCTAssertEqual(target.data.shifts.count, 1)
        XCTAssertEqual(target.data.extras.first?.title, "Премия")
        XCTAssertEqual(target.data.trips.count, 1)
        XCTAssertEqual(target.data.job.hourlyRate, 45)

        let kept = try BackupFile.decode(Data(contentsOf: safety))
        XCTAssertEqual(kept.data, before, "прежние данные лежат отдельной копией")
        XCTAssertEqual(safetyCopies("target").count, 1)

        XCTAssertEqual(model("target", clock).data, source.data, "восстановленное уже на диске")
    }

    /// Плохой файл: понятная ошибка, данные не тронуты, копии «до восстановления» нет.
    @MainActor
    func testBadBackupFileLeavesDataAlone() throws {
        let m = try filled("main", FixedClock(c.date(2026, 12, 3, 10, 0)))
        let before = m.data
        for text in ["", "{oops", "{\"shifts\": []}", "не копия"] {
            XCTAssertThrowsError(try BackupFile.decode(Data(text.utf8)), text) { error in
                XCTAssertEqual(error as? BackupError, .notBackup)
                XCTAssertEqual(BackupText.message(error), "Это не копия Netto или файл повреждён. Данные не тронуты.")
            }
        }
        XCTAssertEqual(m.data, before)
        XCTAssertTrue(safetyCopies("main").isEmpty)
        XCTAssertTrue(BackupText.message(BackupError.newerVersion(7)).contains("формат 7"))
        XCTAssertTrue(BackupText.message(CocoaError(.fileReadNoPermission)).hasPrefix("Не получилось открыть файл"))
    }

    /// Прежние данные не удалось сохранить отдельной копией — восстановление не начинается.
    @MainActor
    func testRestoreStopsWhenSafetyCopyFails() throws {
        let blocked = dir.appendingPathComponent("blocked")
        try Data("x".utf8).write(to: blocked)
        let m = AppModel(store: JSONFileStore(directory: blocked), clock: FixedClock(c.date(2026, 12, 3, 10, 0)),
                         preferredLanguages: ["ru-RU"])
        let before = m.data
        let other = AppData(job: JobRules(name: "Другая", hourlyRate: 99))
        XCTAssertThrowsError(try m.restore(BackupFile(data: other, createdAt: nil)))
        XCTAssertEqual(m.data, before)
    }

    /// Вход по Face ID — настройка этого iPhone: копия её не меняет. Язык и страна — из копии.
    @MainActor
    func testRestoreKeepsAppLockAndAppliesLanguage() throws {
        let clock = FixedClock(c.date(2026, 12, 3, 10, 0))
        let m = try filled("main", clock)
        var locked = m.data.settings
        locked.appLock = true
        locked.appLockDelaySeconds = 300
        m.update(settings: locked)

        var data = AppData(job: JobRules(hourlyRate: 14).adopting(.uk, state: nil))
        data.settings.onboardingDone = true
        data.settings.language = .en
        data.settings.currencyCode = "GBP"
        try m.restore(BackupFile(data: data, createdAt: clock.now))

        XCTAssertTrue(m.data.settings.appLock)
        XCTAssertEqual(m.data.settings.appLockDelaySeconds, 300)
        XCTAssertEqual(m.data.job.jurisdiction, .uk)
        XCTAssertEqual(L10n.language, .en)
        XCTAssertEqual(Fmt.currencyCode, "GBP")
        XCTAssertTrue(m.data.shifts.isEmpty)
    }

    @MainActor
    func testOnlyLastSafetyCopiesAreKept() throws {
        let clock = FixedClock(c.date(2026, 12, 3, 10, 0))
        let m = try filled("main", clock)
        let backup = m.makeBackup()
        for step in 1...(AppModel.safetyCopiesKept + 3) {
            clock.now = c.date(2026, 12, 3, 10, step)
            try m.restore(backup)
        }
        XCTAssertEqual(safetyCopies("main").count, AppModel.safetyCopiesKept)
    }

    /// Копию «до восстановления» можно вернуть: данные — как до восстановления, а заменённые ею — новой копией.
    @MainActor
    func testLatestSafetyCopyBringsOldDataBack() throws {
        let clock = FixedClock(c.date(2026, 12, 3, 10, 0))
        let m = try filled("main", clock)
        XCTAssertNil(m.latestSafetyCopy(), "восстановлений ещё не было")
        XCTAssertThrowsError(try m.readLatestSafetyCopy())
        let before = m.data

        var other = AppData(job: JobRules(name: "Другая", hourlyRate: 99))
        other.settings.onboardingDone = true
        try m.restore(BackupFile(data: other, createdAt: nil))
        XCTAssertEqual(m.data.job.hourlyRate, 99)
        let replaced = m.data

        let copy = try XCTUnwrap(m.latestSafetyCopy())
        XCTAssertEqual(copy.date, clock.now)
        let kept = try m.readLatestSafetyCopy()
        XCTAssertEqual(kept.data, before)
        XCTAssertEqual(kept.createdAt, clock.now, "дата копии — из имени файла")

        clock.now = c.date(2026, 12, 3, 10, 5)
        try m.restore(kept)
        XCTAssertEqual(m.data, before, "прежние данные вернулись")
        XCTAssertEqual(try m.readLatestSafetyCopy().data, replaced, "а заменённые лежат новой копией")
        XCTAssertEqual(safetyCopies("main").count, 2)
    }

    func testBackupTexts() {
        XCTAssertEqual(BackupText.fileName(c.date(2026, 12, 3, 10, 0)), "Netto-копия-2026-12-03")
        var data = AppData(job: JobRules(hourlyRate: 45))
        data.shifts = [Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 17, 0), breakMinutes: 30)]
        data.extras = [MonthExtra(month: november, title: "Премия", amount: 500, kind: .bonus)]
        XCTAssertEqual(BackupText.summary(BackupFile(data: data, createdAt: c.date(2026, 12, 3, 10, 0))),
                       "Копия от 3 декабря 2026: смен 1, поездок 0, доплат 1")
        XCTAssertEqual(BackupText.summary(BackupFile(data: data, createdAt: nil)),
                       "Копия без даты: смен 1, поездок 0, доплат 1")
        // Идущая смена в копии — сказано заранее, с датой и временем начала.
        data.shifts.append(Shift(start: c.date(2026, 12, 3, 8, 15), end: nil, source: .timer,
                                 updatedAt: c.date(2026, 12, 3, 8, 15)))
        XCTAssertEqual(BackupText.summary(BackupFile(data: data, createdAt: c.date(2026, 12, 3, 10, 0))),
                       "Копия от 3 декабря 2026: смен 2, поездок 0, доплат 1\n"
                       + "В копии идёт смена: начата 3 декабря 2026 в 08:15. После восстановления она продолжит идти.")
        L10n.language = .en
        XCTAssertEqual(BackupText.fileName(c.date(2026, 12, 3, 10, 0)), "Netto-backup-2026-12-03")
    }

    // MARK: - Доплаты

    @MainActor
    func testExtrasAddEditDelete() throws {
        let m = try filled("main", FixedClock(c.date(2026, 12, 3, 10, 0)))
        let plain = m.month(november).gross - 500
        XCTAssertEqual(m.data.extras.count, 1)

        var bonus = m.data.extras[0]
        bonus.amount = 700
        m.saveExtra(bonus)
        XCTAssertEqual(m.data.extras.count, 1, "та же доплата заменяется, а не добавляется")
        XCTAssertEqual(m.month(november).gross, plain + 700)

        let tips = MonthExtra(month: november, title: "", amount: 200, taxable: false, kind: .tips)
        m.saveExtra(tips)
        let result = m.month(november)
        XCTAssertEqual(result.gross, plain + 900)
        XCTAssertEqual(result.taxable, plain + 700, "чаевые «без налога» в налоговую базу не идут")

        m.deleteExtra(bonus.id)
        XCTAssertEqual(m.data.extras.map(\.id), [tips.id])
        XCTAssertEqual(m.month(november).gross, plain + 200)
    }

    /// Доплаты — строками в таблице CSV; без названия строка называется по виду на языке приложения.
    func testExtrasAreLinesInCSV() {
        var data = AppData(job: JobRules(hourlyRate: 45))
        data.shifts = [Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 17, 0), breakMinutes: 30)]
        data.extras = [
            MonthExtra(month: november, title: "Премия", amount: 500, kind: .bonus),
            MonthExtra(month: november, title: "", amount: 200, taxable: false, kind: .tips)
        ]
        let result = MonthCalculator.calculate(month: november, data: data, now: c.date(2026, 12, 1), calendar: c)
        let text = MonthReportCSV.text(result: result)
        XCTAssertTrue(text.contains("Премия;;;;500"), text)
        XCTAssertTrue(text.contains("Чаевые;;;;200"), text)
        L10n.language = .en
        Fmt.apply(language: .en)
        let english = MonthReportCSV.text(result: result)
        XCTAssertTrue(english.contains("Tips;;;;200"), english)
        XCTAssertTrue(english.contains("Премия;;;;500"), "своё название не переводится")
    }

    /// Своё название доплаты с «;» и кавычками не ломает столбцы таблицы.
    func testCSVEscapesExtraTitles() {
        var data = AppData(job: JobRules(hourlyRate: 45))
        data.extras = [MonthExtra(month: november, title: "Премия; за \"смену\"", amount: 500, kind: .bonus)]
        let result = MonthCalculator.calculate(month: november, data: data, now: c.date(2026, 12, 1), calendar: c)
        let text = MonthReportCSV.text(result: result)
        XCTAssertTrue(text.contains("\"Премия; за \"\"смену\"\"\";;;;500"), text)
        let rows = ReportTable.rows(from: text)
        XCTAssertTrue(rows.contains { $0.first == "Премия; за \"смену\"" && $0.count == 5 }, text)
    }

    func testExtraCaptions() {
        let bonus = MonthExtra(month: november, title: "", amount: 500, pensionable: true, kind: .bonus)
        XCTAssertEqual(bonus.displayTitle, "Бонус")
        XCTAssertEqual(bonus.caption(showPension: true), "Бонус · в налог · в пенсию")
        XCTAssertEqual(bonus.caption(showPension: false), "Бонус · в налог")
        let old = MonthExtra(month: november, title: "День выборов", amount: 300, taxable: false)
        XCTAssertEqual(old.displayTitle, "День выборов")
        XCTAssertEqual(old.caption(showPension: true), "Разовая доплата · без налога")
    }
}
