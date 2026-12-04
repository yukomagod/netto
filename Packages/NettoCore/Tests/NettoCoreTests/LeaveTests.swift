import XCTest
@testable import NettoCore

/// Отпуск, больничные, хавраа и праздничные: правила 2026 года (почасовой, частный сектор, пятидневка),
/// остатки и строки месяца.
final class LeaveTests: XCTestCase {
    private let c = IsraelCalendar.shared

    private func d(_ s: String) -> Decimal { Decimal(string: s)! }

    /// `count` смен по `hours` часов с 08:00 — по рабочим дням (вс–чт, без праздников), начиная с `from`.
    private func shifts(from: Date, count: Int, hours: Int = 8) -> [Shift] {
        var result: [Shift] = []
        var day = c.workDay(of: from)
        while result.count < count {
            let weekday = c.weekday(day)
            if weekday != 6 && weekday != 7 && !Holidays.allKeys.contains(c.dayKey(day)) {
                let start = day.addingTimeInterval(8 * 3600)
                result.append(Shift.manual(start: start, end: start.addingTimeInterval(Double(hours) * 3600), breakMinutes: 0))
            }
            day = c.calendar.date(byAdding: .day, value: 1, to: day)!
        }
        return result
    }

    private func data(start: Date?, shifts: [Shift] = [], absences: [Absence] = []) -> AppData {
        var job = JobRules(hourlyRate: 45, employmentStart: start)
        job.travel = .none
        var data = AppData(job: job)
        data.shifts = shifts
        data.absences = absences
        return data
    }

    // MARK: - Таблицы закона

    func testVacationDaysBySeniority() {
        XCTAssertEqual((1...14).map { LeaveRules.vacationDays(seniority: $0, order1990: false) },
                       [12, 12, 12, 12, 12, 14, 15, 16, 17, 18, 19, 20, 20, 20])
        XCTAssertEqual([5, 6, 8, 9, 12].map { LeaveRules.vacationDays(seniority: $0, order1990: true) },
                       [12, 17, 17, 23, 23], "приказ 1990 года: большее из двух")
    }

    func testHavraaDaysBySeniority() {
        XCTAssertEqual([1, 2, 3, 4, 10, 11, 15, 16, 19, 20, 25].map { LeaveRules.havraaDays(seniority: $0) },
                       [5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10])
    }

    func testSickPayByDayOfIllness() {
        XCTAssertEqual([1, 2, 3, 4, 10].map { LeaveRules.sickPayPercent(dayOfIllness: $0) }, [0, 50, 50, 100, 100])
    }

    // MARK: - Отпуск

    /// Работает с 2024 года: за 2025 отработано 100 дней (12 × 100 ÷ 200 = 6), за 2026 — 220 (полные 12),
    /// взято 3 дня. Остаток = 6 + 12 − 3 = 15.
    func testVacationAccrualAndBalance() throws {
        let taken = [c.date(2026, 11, 29), c.date(2026, 11, 30), c.date(2026, 12, 1)].map {
            Absence(day: $0, kind: .vacation)
        }
        let all = shifts(from: c.date(2025, 1, 5), count: 100) + shifts(from: c.date(2026, 1, 4), count: 220)
        let summary = try XCTUnwrap(LeaveCalculator.summary(data: data(start: c.date(2024, 1, 1), shifts: all, absences: taken),
                                                            now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertEqual(summary.vacation.seniority, 3)
        XCTAssertEqual(summary.vacation.yearDays, 12)
        XCTAssertEqual(summary.vacation.accruedThisYear, 12)
        XCTAssertEqual(summary.vacation.takenThisYear, 3)
        XCTAssertEqual(summary.vacation.balance, 15)
    }

    /// Начал в июле: часть года — полный отпуск только за 240 дней; 100 дней → 12 × 100 ÷ 240 = 5.
    func testVacationForPartOfYearCountsBy240() throws {
        let summary = try XCTUnwrap(LeaveCalculator.summary(
            data: data(start: c.date(2026, 7, 1), shifts: shifts(from: c.date(2026, 7, 1), count: 100)),
            now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertEqual(summary.vacation.seniority, 1)
        XCTAssertEqual(summary.vacation.accruedThisYear, 5)
    }

    /// Без даты начала работы остатки не посчитать.
    func testNoSummaryWithoutEmploymentStart() {
        XCTAssertNil(LeaveCalculator.summary(data: data(start: nil), now: c.date(2026, 12, 3), calendar: c))
    }

    // MARK: - Больничные

    /// Сентябрь 2026 — 20 рабочих дней (13 и 21-е — праздники), октябрь — 10 смен и 1 день болезни; ноябрь — без работы.
    /// Набрано 1,5 × (20 + 11) ÷ 21,67 = 2,15; взят 1 день → остаток 1,15.
    func testSickAccrualAndBalance() throws {
        let all = shifts(from: c.date(2026, 9, 1), count: 22).filter { c.yearMonth($0.start).month == 9 }
            + shifts(from: c.date(2026, 10, 4), count: 10)
        let summary = try XCTUnwrap(LeaveCalculator.summary(
            data: data(start: c.date(2026, 9, 1), shifts: all, absences: [Absence(day: c.date(2026, 10, 20), kind: .sick)]),
            now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertEqual(summary.sick.taken, 1)
        XCTAssertEqual(summary.sick.accrued, d("2.15"))
        XCTAssertEqual(summary.sick.balance, d("1.15"))
    }

    // MARK: - Строки месяца

    /// Январь–март по 8 ч в день → дневная ставка 8 × 45 = 360. В апреле: 4 дня болезни подряд (0 + 50% + 50% + 100%
    /// = 2 оплаченных дня = 720), 2 дня отпуска (720), праздники 2, 8 и 22 апреля (после 3 месяцев, будни) — 1 080.
    /// Всё это в брутто и в базе пенсии.
    func testMonthLinesForLeave() throws {
        let first = shifts(from: c.date(2026, 1, 1), count: 80).filter { c.yearMonth($0.start).month <= 3 }
        let absences = [13, 14, 15, 16].map { Absence(day: c.date(2026, 4, $0), kind: .sick) }
            + [20, 21].map { Absence(day: c.date(2026, 4, $0), kind: .vacation) }
        let data = data(start: c.date(2026, 1, 1), shifts: first, absences: absences)
        XCTAssertEqual(LeaveCalculator.dailyValue(before: YearMonth(year: 2026, month: 4), data: data,
                                                  now: c.date(2026, 5, 1), calendar: c), 360)
        let april = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 4), data: data,
                                              now: c.date(2026, 5, 1), calendar: c)
        let amounts = Dictionary(uniqueKeysWithValues: april.lines.map { ($0.id, $0.amount) })
        XCTAssertEqual(amounts["sick"], 720)
        XCTAssertEqual(amounts["vacation"], 720)
        XCTAssertEqual(amounts["holidayPay"], 1080)
        XCTAssertEqual(april.gross, 2520)
        XCTAssertEqual(april.pensionBase, 2520)
    }

    /// Праздничные — только после 3 месяцев работы.
    func testNoHolidayPayInFirstThreeMonths() {
        let data = data(start: c.date(2026, 2, 1), shifts: shifts(from: c.date(2026, 2, 1), count: 30))
        let april = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 4), data: data,
                                              now: c.date(2026, 5, 1), calendar: c)
        XCTAssertNil(april.lines.first { $0.id == "holidayPay" })
    }

    /// Нет ни одной смены — дневная ставка по норме 8:36: 8,6 × 45 = 387.
    func testDailyValueWithoutShifts() {
        XCTAssertEqual(LeaveCalculator.dailyValue(before: YearMonth(year: 2026, month: 4), data: data(start: nil),
                                                  now: c.date(2026, 4, 10), calendar: c), 387)
    }

    // MARK: - Хавраа и праздники года

    /// С июня 2024: два года отработано → третий год стажа, 6 дней; полная ставка (часов больше 182 в месяц) →
    /// 6 × 451,50 = 2 709.
    func testHavraaAfterTwoYears() throws {
        let summary = try XCTUnwrap(LeaveCalculator.summary(
            data: data(start: c.date(2024, 6, 1), shifts: shifts(from: c.date(2025, 11, 2), count: 280, hours: 10)),
            now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertTrue(summary.havraa.eligible)
        XCTAssertEqual(summary.havraa.days, 6)
        XCTAssertEqual(summary.havraa.fraction, 1)
        XCTAssertEqual(summary.havraa.amount, 2709)
    }

    /// Первый год ещё не отработан — хавраа с годовщины, за первый год 5 дней.
    func testHavraaWaitsForFirstYear() throws {
        let summary = try XCTUnwrap(LeaveCalculator.summary(data: data(start: c.date(2026, 3, 1)),
                                                            now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertFalse(summary.havraa.eligible)
        XCTAssertEqual(summary.havraa.eligibleFrom, c.date(2027, 3, 1))
        XCTAssertEqual(summary.havraa.days, 5)
    }

    /// Праздники 2026: суббота и пятница не оплачиваются; оплачены 2, 8 и 22 апреля, 13 и 21 сентября.
    func testHolidaysOfTheYear() throws {
        let summary = try XCTUnwrap(LeaveCalculator.summary(data: data(start: c.date(2026, 1, 1)),
                                                            now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertEqual(summary.holidayPayFrom, c.date(2026, 4, 1))
        XCTAssertEqual(summary.holidays.count, 9)
        XCTAssertEqual(summary.holidays.filter(\.paid).count, 5)
        XCTAssertEqual(summary.holidays.first { $0.date == c.date(2026, 5, 22) }?.reason, .friday)
        XCTAssertEqual(summary.holidays.first { $0.date == c.date(2026, 9, 12) }?.reason, .shabbat)
    }

    /// Отпуск с 1 по 9 апреля 2026: без праздников (2 и 8), пятницы и субботы — 5 дней.
    func testMarkableDaysSkipDaysOff() {
        XCTAssertEqual(LeaveCalculator.markableDays(from: c.date(2026, 4, 9), to: c.date(2026, 4, 1), calendar: c),
                       [1, 5, 6, 7, 9].map { c.date(2026, 4, $0) })
    }

    /// Итог года: отпускные и праздничные апреля — в строке «Отпуск, больничные, праздничные».
    func testYearLeaveTotal() {
        let first = shifts(from: c.date(2026, 1, 1), count: 80).filter { c.yearMonth($0.start).month <= 3 }
        let stats = YearCalculator.calculate(
            year: 2026,
            data: data(start: c.date(2026, 1, 1), shifts: first,
                       absences: [20, 21].map { Absence(day: c.date(2026, 4, $0), kind: .vacation) }),
            now: c.date(2026, 5, 1), calendar: c)
        XCTAssertEqual(stats.leave, 720 + 1080, "отпуск 2 дня и праздничные апреля")
    }

    // MARK: - Остатки из тлуша и данные Netto

    /// Работает с 2023, а смены в Netto — только с ноября 2026: остатки из тлуша на 1 ноября + набранное после.
    func testOpeningBalancesFromPayslip() throws {
        var data = data(start: c.date(2023, 1, 1), shifts: shifts(from: c.date(2026, 11, 1), count: 20))
        data.job.leaveOpening = LeaveOpening(date: c.date(2026, 11, 1), vacationDays: 10, sickDays: 30)
        let summary = try XCTUnwrap(LeaveCalculator.summary(data: data, now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertEqual(summary.vacation.accruedThisYear, d("1.2"), "12 дн. × 20 ÷ 200 — с 1 ноября")
        XCTAssertEqual(summary.vacation.countedFrom, c.date(2026, 11, 1))
        XCTAssertEqual(summary.vacation.balance, d("11.2"))
        XCTAssertEqual(summary.sick.balance, d("31.38"), "30 + 1,5 × 20 ÷ 21,67")
        XCTAssertFalse(summary.historyMissing)
    }

    /// Без остатков из тлуша, а смены — только за последний месяц из почти четырёх лет: Netto предупреждает.
    func testMissingHistoryIsFlagged() throws {
        let summary = try XCTUnwrap(LeaveCalculator.summary(
            data: data(start: c.date(2023, 1, 1), shifts: shifts(from: c.date(2026, 11, 1), count: 20)),
            now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertTrue(summary.historyMissing)
        XCTAssertNil(summary.vacation.countedFrom)
    }

    /// Остаток больничных 2,9 дня, болел 4 дня подряд: 0 + 50% + 50% × 0,9 — на 4-й день остатка уже нет.
    func testSickPayUsesTheFractionLeft() throws {
        var data = data(start: c.date(2023, 1, 1), shifts: shifts(from: c.date(2026, 9, 1), count: 60))
        data.job.leaveOpening = LeaveOpening(date: c.date(2026, 12, 1), vacationDays: 0, sickDays: d("2.9"))
        data.absences = LeaveCalculator.markableDays(from: c.date(2026, 12, 6), to: c.date(2026, 12, 9), calendar: c)
            .map { Absence(day: $0, kind: .sick) }
        let december = YearMonth(year: 2026, month: 12)
        let now = c.date(2026, 12, 20)
        let sick = try XCTUnwrap(LeaveCalculator.monthLines(december, data: data, now: now, calendar: c)
            .first { $0.category == .sick })
        let daily = LeaveCalculator.dailyValue(before: december, data: data, now: now, calendar: c)
        XCTAssertEqual(sick.amount, Money.round2(daily * d("0.95")))
    }

    /// Отпуск сверх остатка не оплачивается: остаток 2 дня + набранные за эти же 5 дней 0,3 — оплачено 2,3 из 5.
    func testVacationPaidUpToTheBalance() throws {
        var data = data(start: c.date(2023, 1, 1))
        data.job.leaveOpening = LeaveOpening(date: c.date(2026, 12, 1), vacationDays: 2, sickDays: 0)
        data.absences = LeaveCalculator.markableDays(from: c.date(2026, 12, 6), to: c.date(2026, 12, 10), calendar: c)
            .map { Absence(day: $0, kind: .vacation) }
        let vacation = try XCTUnwrap(LeaveCalculator.monthLines(YearMonth(year: 2026, month: 12), data: data,
                                                                now: c.date(2026, 12, 20), calendar: c)
            .first { $0.category == .vacation })
        XCTAssertEqual(vacation.amount, Money.round2(try XCTUnwrap(vacation.rate) * d("2.3")))
        XCTAssertTrue(vacation.formula.hasPrefix(Format.number(d("2.3")) + " из 5 дн. × "), vacation.formula)
    }

    /// День со сменой оплачен работой: отпуск, отмеченный на тот же день, второй раз не платится.
    func testAbsenceOnAWorkedDayIsNotPaid() throws {
        var data = data(start: c.date(2023, 1, 1),
                        shifts: [Shift.manual(start: c.date(2026, 12, 7, 8, 0), end: c.date(2026, 12, 7, 16, 0), breakMinutes: 0)],
                        absences: [7, 8].map { Absence(day: c.date(2026, 12, $0), kind: .vacation) })
        data.job.leaveOpening = LeaveOpening(date: c.date(2026, 12, 1), vacationDays: 10, sickDays: 0)
        let vacation = try XCTUnwrap(LeaveCalculator.monthLines(YearMonth(year: 2026, month: 12), data: data,
                                                                now: c.date(2026, 12, 20), calendar: c)
            .first { $0.category == .vacation })
        XCTAssertTrue(vacation.formula.hasPrefix("1 дн. × "), vacation.formula)
    }

    /// Хавраа: доля ставки — только за месяцы, где в Netto есть данные (160 ч за ноябрь ÷ 182 = 0,88), а не за 12.
    func testHavraaShareCountsOnlyMonthsWithData() throws {
        let summary = try XCTUnwrap(LeaveCalculator.summary(
            data: data(start: c.date(2023, 1, 1), shifts: shifts(from: c.date(2026, 11, 1), count: 20)),
            now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertEqual(summary.havraa.fraction, d("0.88"))
        XCTAssertEqual(summary.havraa.yearOfWork, 4)
        XCTAssertEqual(summary.havraa.days, 7)
    }

    /// Данные с 16 ноября — ноябрь считается за полмесяца: 80 ч ÷ (0,5 × 182) = 0,88.
    func testHavraaPartialFirstMonthCountsItsShare() throws {
        let summary = try XCTUnwrap(LeaveCalculator.summary(
            data: data(start: c.date(2023, 1, 1), shifts: shifts(from: c.date(2026, 11, 16), count: 10)),
            now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertEqual(summary.havraa.fraction, d("0.88"))
    }

    /// Дни отпуска в доле ставки — как средний день работы: 15 смен по 8 ч и 5 дней отпуска = 160 ч → 0,88.
    func testHavraaShareCountsLeaveDays() throws {
        let summary = try XCTUnwrap(LeaveCalculator.summary(
            data: data(start: c.date(2023, 1, 1), shifts: shifts(from: c.date(2026, 11, 1), count: 15),
                       absences: (22...26).map { Absence(day: c.date(2026, 11, $0), kind: .vacation) }),
            now: c.date(2026, 12, 3, 12, 0), calendar: c))
        XCTAssertEqual(summary.havraa.fraction, d("0.88"))
    }

    /// Праздники — по еврейскому календарю на любой год; 2026 и 2027 — как в прежней таблице (hebcal + Kol-Zchut).
    func testHolidaysFollowTheHebrewCalendar() {
        func days(_ year: Int) -> [String] {
            (Holidays.restDays(year: year) ?? []).map { String(format: "%02d-%02d", $0.month ?? 0, $0.day ?? 0) }
        }
        XCTAssertEqual(days(2026), ["04-02", "04-08", "04-22", "05-22", "09-12", "09-13", "09-21", "09-26", "10-03"])
        XCTAssertEqual(days(2027), ["04-22", "04-28", "05-12", "06-11", "10-02", "10-03", "10-11", "10-16", "10-23"])
        // 2025: День независимости с субботы 3 мая переносится на четверг 1 мая.
        XCTAssertEqual(days(2025), ["04-13", "04-19", "05-01", "06-02", "09-23", "09-24", "10-02", "10-07", "10-14"])
        // 2028: с понедельника 1 мая — на вторник 2 мая; и это день отдыха.
        XCTAssertTrue(days(2028).contains("05-02"), days(2028).joined(separator: " "))
        XCTAssertTrue(LeaveCalculator.isDayOff(c.date(2028, 5, 2), calendar: c))
    }

    /// На руки за час — за работу: доля отпускных в «на руки» на часы работы не делится.
    func testNetPerHourLeavesOutLeavePay() throws {
        var data = data(start: c.date(2023, 1, 1), shifts: shifts(from: c.date(2026, 12, 1), count: 10))
        data.job.leaveOpening = LeaveOpening(date: c.date(2026, 12, 1), vacationDays: 10, sickDays: 0)
        data.absences = [c.date(2026, 12, 20), c.date(2026, 12, 21)].map { Absence(day: $0, kind: .vacation) }
        let result = MonthCalculator.calculate(month: YearMonth(year: 2026, month: 12), data: data,
                                               now: c.date(2026, 12, 31, 20, 0), calendar: c)
        let leave = result.lines.filter { $0.category == .vacation }.reduce(Decimal(0)) { $0 + $1.amount }
        XCTAssertGreaterThan(leave, 0)
        let work = result.net * (result.gross - leave) / result.gross
        XCTAssertEqual(result.netPerHour, Money.perHour(work, minutes: result.paidMinutes + result.tripMinutes))
    }

    /// Неоплаченные дни отпуска (сверх остатка) остаток не тратят: в июне оплачено 3,3 из 5, в декабре остаток —
    /// 3 + 6,6 − 3,3 = 6,3, и все 6 дней декабря оплачиваются.
    func testUnpaidVacationDaysDoNotUseUpTheBalance() throws {
        var data = data(start: c.date(2024, 1, 1), shifts: shifts(from: c.date(2026, 7, 1), count: 100))
        data.job.leaveOpening = LeaveOpening(date: c.date(2026, 6, 1), vacationDays: 3, sickDays: 0)
        data.absences = (LeaveCalculator.markableDays(from: c.date(2026, 6, 7), to: c.date(2026, 6, 11), calendar: c)
            + LeaveCalculator.markableDays(from: c.date(2026, 12, 6), to: c.date(2026, 12, 13), calendar: c))
            .map { Absence(day: $0, kind: .vacation) }
        let june = try XCTUnwrap(LeaveCalculator.monthLines(YearMonth(year: 2026, month: 6), data: data,
                                                            now: c.date(2027, 1, 5), calendar: c).first { $0.category == .vacation })
        XCTAssertTrue(june.formula.hasPrefix(Format.number(d("3.3")) + " из 5 дн."), june.formula)
        let december = try XCTUnwrap(LeaveCalculator.monthLines(YearMonth(year: 2026, month: 12), data: data,
                                                                now: c.date(2027, 1, 5), calendar: c).first { $0.category == .vacation })
        XCTAssertTrue(december.formula.hasPrefix("6 дн. × "), december.formula)
    }

    /// Работает с 2020, а смены в Netto — только с ноября 2026, остатков из тлуша нет: остаток неизвестен, и отпуск
    /// декабря оплачивается весь, а не «1,6 из 5».
    func testVacationIsNotCappedWhenHistoryIsMissing() throws {
        var data = data(start: c.date(2020, 1, 1), shifts: shifts(from: c.date(2026, 11, 1), count: 20))
        data.absences = LeaveCalculator.markableDays(from: c.date(2026, 12, 6), to: c.date(2026, 12, 10), calendar: c)
            .map { Absence(day: $0, kind: .vacation) }
        let vacation = try XCTUnwrap(LeaveCalculator.monthLines(YearMonth(year: 2026, month: 12), data: data,
                                                                now: c.date(2026, 12, 20), calendar: c).first { $0.category == .vacation })
        XCTAssertTrue(vacation.formula.hasPrefix("5 дн. × "), vacation.formula)
    }

    /// Больничный тоже: остаток неизвестен (смены в Netto только с ноября 2026, остатков из тлуша нет) — дни болезни
    /// оплачиваются по правилу дней (0 + 50% + 50%), а не урезаются остатком, набранным за один ноябрь.
    func testSickIsNotCappedWhenHistoryIsMissing() throws {
        var data = data(start: c.date(2020, 1, 1), shifts: shifts(from: c.date(2026, 11, 1), count: 20))
        data.absences = [6, 7, 8].map { Absence(day: c.date(2026, 12, $0), kind: .sick) }
        let sick = try XCTUnwrap(LeaveCalculator.monthLines(YearMonth(year: 2026, month: 12), data: data,
                                                            now: c.date(2026, 12, 20), calendar: c).first { $0.category == .sick })
        XCTAssertTrue(sick.formula.hasPrefix("1 дн. × "), sick.formula)
    }

    /// Отпуск закрытого декабря не меняется после Нового года.
    func testDecemberVacationStaysAfterNewYear() throws {
        var data = data(start: c.date(2026, 1, 1), shifts: shifts(from: c.date(2026, 1, 4), count: 55))
        data.absences = LeaveCalculator.markableDays(from: c.date(2026, 12, 6), to: c.date(2026, 12, 10), calendar: c)
            .map { Absence(day: $0, kind: .vacation) }
        func december(now: Date) throws -> Decimal {
            try XCTUnwrap(LeaveCalculator.monthLines(YearMonth(year: 2026, month: 12), data: data, now: now, calendar: c)
                .first { $0.category == .vacation }).amount
        }
        XCTAssertEqual(try december(now: c.date(2027, 1, 3)), try december(now: c.date(2026, 12, 31, 20, 0)))
    }

    /// Остатки из тлуша на середину месяца считаются с начала месяца: больничные 15–17 декабря оплачиваются из них.
    func testMidMonthOpeningCountsFromTheMonthStart() throws {
        var data = data(start: c.date(2023, 1, 1))
        data.job.leaveOpening = LeaveOpening(date: c.date(2026, 12, 10), vacationDays: 0, sickDays: 24)
        data.absences = [15, 16, 17].map { Absence(day: c.date(2026, 12, $0), kind: .sick) }
        let sick = try XCTUnwrap(LeaveCalculator.monthLines(YearMonth(year: 2026, month: 12), data: data,
                                                            now: c.date(2026, 12, 20), calendar: c).first { $0.category == .sick })
        XCTAssertTrue(sick.formula.hasPrefix("1 дн. × "), "0 + 50% + 50%: \(sick.formula)")
    }

    /// «Вписать остатки из тлуша» предлагает остатки на начало месяца — если ничего не менять, «Осталось» прежнее.
    func testOpeningSuggestionKeepsTheBalance() throws {
        var data = data(start: c.date(2025, 1, 1), shifts: shifts(from: c.date(2025, 1, 5), count: 400),
                        absences: [c.date(2026, 12, 10)].map { Absence(day: $0, kind: .vacation) })
        let now = c.date(2026, 12, 20, 12, 0)
        let before = try XCTUnwrap(LeaveCalculator.summary(data: data, now: now, calendar: c))
        let suggestion = LeaveCalculator.openingSuggestion(data: data, now: now, calendar: c)
        XCTAssertEqual(suggestion.date, c.date(2026, 12, 1))
        data.job.leaveOpening = suggestion
        let after = try XCTUnwrap(LeaveCalculator.summary(data: data, now: now, calendar: c))
        XCTAssertLessThanOrEqual(abs(after.vacation.balance - before.vacation.balance), d("0.2"))
        XCTAssertLessThanOrEqual(abs(after.sick.balance - before.sick.balance), d("0.01"))
    }

    // MARK: - Данные

    /// Файлы без отпусков и больничных читаются: отметок нет.
    func testOldFilesHaveNoAbsences() throws {
        let json = try JSONEncoder().encode(AppData(job: JobRules(hourlyRate: 45)))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        object.removeValue(forKey: "absences")
        let decoded = try JSONDecoder().decode(AppData.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(decoded.absences, [])
    }

    /// Год уже набран полностью (200 рабочих дней к декабрю): остатки, вписанные «как есть», не добавляют декабрь сверх
    /// годовой нормы.
    func testOpeningSuggestionDoesNotAddToAFullYear() throws {
        var data = data(start: c.date(2020, 1, 1),
                        shifts: shifts(from: c.date(2026, 1, 4), count: 205) + shifts(from: c.date(2026, 12, 1), count: 10))
        let now = c.date(2026, 12, 20, 12, 0)
        let before = try XCTUnwrap(LeaveCalculator.summary(data: data, now: now, calendar: c))
        data.job.leaveOpening = LeaveCalculator.openingSuggestion(data: data, now: now, calendar: c)
        let after = try XCTUnwrap(LeaveCalculator.summary(data: data, now: now, calendar: c))
        XCTAssertEqual(after.vacation.balance, before.vacation.balance)
    }
}
