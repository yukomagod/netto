import XCTest
@testable import NettoCore

/// Доплаты в расчёте месяца, резервная копия и статистика года.
final class ExtrasBackupYearTests: XCTestCase {
    let c = IsraelCalendar.shared
    let november = YearMonth(year: 2026, month: 11)

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    /// Тот же ноябрь, что в `MonthCalculatorTests.testNovemberExample`: брутто 1904,75, база пенсии 1494.
    private func baseData() -> AppData {
        var job = JobRules(hourlyRate: 45)
        job.travel = .perWorkDay(20)
        var data = AppData(job: job)
        data.shifts = [
            Shift.manual(start: c.date(2026, 11, 8, 8, 0), end: c.date(2026, 11, 8, 17, 0), breakMinutes: 30),
            Shift.manual(start: c.date(2026, 11, 9, 8, 0), end: c.date(2026, 11, 9, 17, 30), breakMinutes: 30),
            Shift.manual(start: c.date(2026, 11, 12, 8, 0), end: c.date(2026, 11, 12, 19, 30), breakMinutes: 30),
            Shift.manual(start: c.date(2026, 11, 14, 10, 0), end: c.date(2026, 11, 14, 18, 0), breakMinutes: 30)
        ]
        return data
    }

    private func month(_ data: AppData) -> MonthResult {
        MonthCalculator.calculate(month: november, data: data, now: c.date(2026, 12, 1), calendar: c)
    }

    // MARK: - Доплаты

    func testExtrasAlwaysGoIntoGross() {
        var data = baseData()
        data.extras = [
            MonthExtra(month: november, title: "Премия", amount: 500, kind: .bonus),
            MonthExtra(month: november, title: "", amount: 200, taxable: false, kind: .tips),
            MonthExtra(month: november, title: "День выборов", amount: 100, pensionable: true, kind: .oneTime),
            MonthExtra(month: YearMonth(year: 2026, month: 10), title: "Прошлый месяц", amount: 999, kind: .bonus)
        ]
        let r = month(data)
        XCTAssertEqual(r.gross, d("2704.75"))
        let extraLines = r.lines.filter { $0.category == .extra }
        XCTAssertEqual(extraLines.map(\.title), ["Премия", "Чаевые", "День выборов"])
        XCTAssertEqual(extraLines.map(\.formula), ["бонус", "чаевые", "разовая доплата"])
        XCTAssertEqual(extraLines.map(\.amount), [500, 200, 100])
        XCTAssertEqual(r.lines.reduce(Decimal(0)) { $0 + $1.amount }, r.gross, "строки складываются в брутто")
    }

    func testTaxBaseTakesOnlyTaxableExtras() {
        var data = baseData()
        data.extras = [
            MonthExtra(month: november, title: "Премия", amount: 500, taxable: true, kind: .bonus),
            MonthExtra(month: november, title: "Чаевые", amount: 200, taxable: false, kind: .tips)
        ]
        let r = month(data)
        XCTAssertEqual(r.gross, d("2604.75"))
        XCTAssertEqual(r.taxable, d("2404.75"), "чаевые «не в налог» в налоговую базу не идут")
        XCTAssertEqual(r.pensionBase, d("1494.00"), "ни одна доплата не отмечена «в пенсию»")
        let plain = month(baseData())
        XCTAssertGreaterThan(r.deductions.bituachLeumi, plain.deductions.bituachLeumi, "с бонуса взносы удержаны")

        data.extras[0].taxable = false
        let untaxed = month(data)
        XCTAssertEqual(untaxed.taxable, plain.taxable)
        XCTAssertEqual(untaxed.deductions, plain.deductions, "доплаты «не в налог» удержаний не меняют")
        XCTAssertEqual(untaxed.net, plain.net + 700)
    }

    func testPensionBaseTakesOnlyPensionableExtras() {
        var data = baseData()
        data.extras = [
            MonthExtra(month: november, title: "Бонус в пенсию", amount: 100, pensionable: true, kind: .bonus),
            MonthExtra(month: november, title: "Бонус", amount: 300, pensionable: false, kind: .bonus)
        ]
        let r = month(data)
        XCTAssertEqual(r.pensionBase, d("1594.00"))
        XCTAssertEqual(r.deductions.pensionEmployee, d("95.64"), "6% от базы с доплатой «в пенсию»")
        XCTAssertEqual(r.taxable, d("2304.75"))
    }

    /// Доплата из файла до экрана доплат (без вида) — разовая; новый вид сохраняется и читается.
    func testExtraWithoutKindIsOneTime() throws {
        let json = """
        {"id": "7C0E8C52-4F1D-4F43-9A51-2B9E1D1A0C11", "month": {"year": 2026, "month": 11},
         "title": "День выборов", "amount": 300, "taxable": true, "pensionable": false}
        """
        let old = try JSONDecoder().decode(MonthExtra.self, from: Data(json.utf8))
        XCTAssertNil(old.kind)
        XCTAssertEqual(old.resolvedKind, .oneTime)
        XCTAssertEqual(old.lineTitle, "День выборов")

        let tips = MonthExtra(month: november, title: "  ", amount: 50, taxable: false, kind: .tips)
        XCTAssertEqual(tips.lineTitle, "Чаевые", "без названия строка называется по виду")
        let back = try JSONDecoder().decode(MonthExtra.self, from: JSONEncoder().encode(tips))
        XCTAssertEqual(back, tips)
    }

    // MARK: - Резервная копия

    private func sampleData() -> AppData {
        var data = baseData()
        data.extras = [MonthExtra(month: november, title: "Премия", amount: 500, kind: .bonus)]
        data.trips = [Trip(start: c.date(2026, 11, 8, 7, 0), end: c.date(2026, 11, 8, 8, 0), meters: 60_000)]
        data.settings.onboardingDone = true
        data.settings.language = .uk
        return data
    }

    func testBackupRoundTrip() throws {
        let data = sampleData()
        let made = BackupFile(data: data, createdAt: c.date(2026, 12, 3, 10, 0))
        let read = try BackupFile.decode(made.encoded())
        XCTAssertEqual(read, made)
        XCTAssertEqual(read.data, data)
        XCTAssertEqual(read.formatVersion, BackupFile.currentVersion)
        XCTAssertEqual(read.createdAt, c.date(2026, 12, 3, 10, 0))
    }

    func testBackupRejectsGarbage() {
        for text in ["", "{oops", "[1, 2, 3]", "{\"a\": 1}", "{\"format\": \"other\", \"formatVersion\": 1}",
                     "{\"format\": \"netto-backup\", \"formatVersion\": 1, \"data\": {}}"] {
            XCTAssertThrowsError(try BackupFile.decode(Data(text.utf8)), text) { error in
                XCTAssertEqual(error as? BackupError, .notBackup, text)
            }
        }
    }

    func testBackupFromNewerVersionIsNamed() throws {
        let bytes = try BackupFile(data: sampleData(), createdAt: c.date(2026, 12, 3)).encoded()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        object["formatVersion"] = 99
        let newer = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try BackupFile.decode(newer)) { error in
            XCTAssertEqual(error as? BackupError, .newerVersion(99))
        }
    }

    /// Файл данных Netto без обёртки копии тоже подходит.
    func testBackupAcceptsBareDataFile() throws {
        let data = sampleData()
        let read = try BackupFile.decode(JSONEncoder().encode(data))
        XCTAssertEqual(read.data, data)
        XCTAssertNil(read.createdAt)
    }

    func testBackupFileName() {
        XCTAssertEqual(BackupFile.fileName(date: c.date(2026, 12, 3, 10, 0), calendar: c), "Netto-копия-2026-12-03")
        XCTAssertEqual(BackupFile.fileName(word: "backup", date: c.date(2027, 1, 15), calendar: c), "Netto-backup-2027-01-15")
    }

    // MARK: - Статистика года

    func testYearStatsByMonth() {
        var data = baseData()
        data.extras = [MonthExtra(month: november, title: "Премия", amount: 500, kind: .bonus)]
        data.shifts.append(Shift.manual(start: c.date(2026, 3, 2, 8, 0), end: c.date(2026, 3, 2, 16, 0), breakMinutes: 0))
        let stats = YearCalculator.calculate(year: 2026, data: data, now: c.date(2026, 12, 1), calendar: c)
        XCTAssertEqual(stats.months.count, 12)
        XCTAssertEqual(stats.months.map(\.month.month), Array(1...12))

        let nov = stats.months[10]
        XCTAssertEqual(nov.gross, d("2404.75"))
        XCTAssertEqual(nov.paidMinutes, 2160)
        XCTAssertEqual(nov.regularMinutes, 1542)
        XCTAssertEqual(nov.overtimeMinutes, 168)
        XCTAssertEqual(nov.restMinutes, 450)
        XCTAssertEqual(nov.overtimePay, d("162.00"))
        XCTAssertEqual(nov.travel, d("80.00"))
        XCTAssertEqual(nov.extras, 500)
        XCTAssertEqual(nov.net, month(data).net)

        let march = stats.months[2]
        XCTAssertEqual(march.paidMinutes, 480)
        XCTAssertEqual(march.gross, d("380.00"), "8 ч × 45 + проезд 20")
        XCTAssertEqual(stats.months[0].gross, 0)

        XCTAssertEqual(stats.gross, nov.gross + march.gross)
        XCTAssertEqual(stats.net, nov.net + march.net)
        XCTAssertEqual(stats.paidMinutes, 2640)
        XCTAssertEqual(stats.overtimeMinutes, 168)
        XCTAssertEqual(stats.extras, 500)
        XCTAssertEqual(stats.travel, d("100.00"))
        XCTAssertFalse(stats.isEmpty)
        XCTAssertEqual(stats.netPerHour, Money.perHour(stats.net, minutes: stats.paidMinutes))
        XCTAssertEqual(stats.taxCheck?.months, 2, "март и ноябрь")
        XCTAssertEqual(month(data).netPerHour, Money.perHour(month(data).net, minutes: month(data).paidMinutes))
        let empty = YearCalculator.calculate(year: 2024, data: data, now: c.date(2026, 12, 1), calendar: c)
        XCTAssertTrue(empty.isEmpty)
        XCTAssertNil(empty.taxCheck)
        XCTAssertNil(empty.netPerHour)
    }

    /// Идущий месяц в проверку налога не входит: его налоговые пункты ещё не «пропали», и возврат показался бы зря.
    func testYearTaxCheckSkipsUnfinishedMonth() {
        var data = baseData()
        data.shifts.append(Shift.manual(start: c.date(2026, 12, 2, 8, 0), end: c.date(2026, 12, 2, 16, 0), breakMinutes: 0))
        let stats = YearCalculator.calculate(year: 2026, data: data, now: c.date(2026, 12, 3, 12, 0), calendar: c)
        XCTAssertEqual(stats.taxCheck?.months, 1, "только ноябрь: декабрь ещё идёт")
        XCTAssertNil(YearCalculator.calculate(year: 2026, data: data, now: c.date(2026, 11, 20), calendar: c).taxCheck,
                     "ноябрь идёт, закончившихся месяцев с доходом нет")
    }

    /// «Удержано по месяцам» — ровно подоходный тех месяцев, и с налогооблагаемой премией тоже.
    func testYearTaxCheckWithheldMatchesMonths() throws {
        var data = baseData()
        data.extras = [MonthExtra(month: november, title: "Премия", amount: 8000, kind: .bonus)]
        let check = try XCTUnwrap(YearCalculator.calculate(year: 2026, data: data, now: c.date(2026, 12, 3), calendar: c).taxCheck)
        XCTAssertGreaterThan(check.withheld, 0)
        XCTAssertEqual(check.withheld, month(data).deductions.incomeTax)
    }

    /// Ставок прошлых лет в Netto нет: проверка говорит, по ставкам какого года посчитана.
    func testOldYearTaxCheckSaysWhichRates() {
        var data = AppData(job: JobRules(hourlyRate: 45))
        data.shifts = [Shift.manual(start: c.date(2025, 3, 2, 8, 0), end: c.date(2025, 3, 2, 16, 0), breakMinutes: 0)]
        let stats = YearCalculator.calculate(year: 2025, data: data, now: c.date(2026, 12, 3), calendar: c)
        XCTAssertEqual(stats.taxCheck?.year, 2025)
        XCTAssertEqual(stats.taxCheck?.paramsYear, 2026)
    }

    /// Первые минуты месяца «за час» не показывается: поездка или проезд за день дали бы огромную сумму за час.
    func testPerHourWaitsForAnHour() {
        var data = baseData()
        data.shifts = [Shift.manual(start: c.date(2026, 11, 8, 8, 0), end: c.date(2026, 11, 8, 8, 30), breakMinutes: 0)]
        XCTAssertNil(month(data).netPerHour)
    }

    /// На руки за час: деньги ÷ оплаченные часы, до агоры; без часов — ничего.
    func testPerHour() {
        XCTAssertEqual(Money.perHour(d("282.07"), minutes: 333), d("50.82"))
        XCTAssertNil(Money.perHour(100, minutes: 0))
    }
}
