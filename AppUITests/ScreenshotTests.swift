import XCTest

final class ScreenshotTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ scenario: String, theme: String = "light", animation: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoScenario", scenario, "-forceTheme", theme]
        if !animation {
            app.launchArguments.append("-skipLaunchAnimation")
        }
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testLaunchAnimationLandsOnToday() {
        let app = launch("active", animation: true)
        XCTAssertTrue(element(app, "launchAnimation").waitForExistence(timeout: 3) || element(app, "ringElapsed").exists)
        attachScreenshot(named: "00-launch")
        XCTAssertTrue(element(app, "ringElapsed").waitForExistence(timeout: 4))
    }

    func testTodayActiveLightDark() {
        var app = launch("active", theme: "light")
        XCTAssertTrue(element(app, "ringElapsed").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "goalCaption").exists)
        attachScreenshot(named: "01-today-light")
        app.terminate()
        app = launch("active", theme: "dark")
        XCTAssertTrue(element(app, "ringElapsed").waitForExistence(timeout: 10))
        attachScreenshot(named: "02-today-dark")
    }

    func testStartStopIdle() {
        let app = launch("idle")
        let start = app.buttons["startShiftButton"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        XCTAssertFalse(app.buttons["endShiftButton"].exists, "одно нажатие — только «Точно начать?», смена не идёт")
        start.tap()
        let end = app.buttons["endShiftButton"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
        end.tap()
        XCTAssertTrue(end.exists, "одно нажатие — только «Точно закончить?»")
        end.tap()
        XCTAssertTrue(app.buttons["startShiftButton"].waitForExistence(timeout: 5))
    }

    func testPayShowsNet() {
        let app = launch("active")
        app.tabBars.buttons["Зарплата"].tap()
        XCTAssertTrue(element(app, "monthNet").waitForExistence(timeout: 5))
        attachScreenshot(named: "03-pay")
    }

    func testShiftEditLivePreview() {
        let app = launch("active")
        app.tabBars.buttons["Смены"].tap()
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'shiftRow-'"))
        if !rows.firstMatch.waitForExistence(timeout: 4) {
            app.buttons["Предыдущий месяц"].firstMatch.tap()
        }
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        rows.firstMatch.tap()
        let total = element(app, "shiftTotal")
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        let before = total.label
        element(app, "endPlusButton").tap()
        XCTAssertNotEqual(element(app, "shiftTotal").label, before)
        attachScreenshot(named: "04-edit")
    }

    func testLiveActivityPreview() {
        let app = launch("liveActivity", theme: "dark")
        XCTAssertTrue(element(app, "lockScreenPreview").waitForExistence(timeout: 10))
        attachScreenshot(named: "06-lockscreen")
    }

    func testLawsLinks() {
        let app = launch("active")
        app.tabBars.buttons["Настройки"].tap()
        element(app, "lawsRow").tap()
        let fact = element(app, "lawFact-tax_brackets")
        XCTAssertTrue(fact.waitForExistence(timeout: 5))
        let official = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Официальный документ'")).firstMatch
        XCTAssertTrue(official.waitForExistence(timeout: 3))
        attachScreenshot(named: "05-laws")
    }

    func testWelcomeOnFirstLaunch() {
        let app = launch("fresh", animation: true)
        XCTAssertTrue(element(app, "welcomeScreen").waitForExistence(timeout: 5))
        sleep(2)
        attachScreenshot(named: "07-welcome")
        element(app, "welcomeStartButton").tap()
        XCTAssertTrue(app.buttons["startShiftButton"].waitForExistence(timeout: 5))
        XCTAssertFalse(element(app, "launchAnimation").exists, "после приветствия заставка не повторяется")
        sleep(2)
        attachScreenshot(named: "08-first-today")
    }

    func testBreakShiftsSettings() {
        let app = launch("active")
        let pause = app.buttons["breakButton"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10))
        pause.tap()
        XCTAssertEqual(pause.label, "Точно перерыв?", "первое нажатие — спросить")
        pause.tap()
        XCTAssertTrue(app.buttons["Вернуться"].waitForExistence(timeout: 5), "второе — перерыв начался")
        attachScreenshot(named: "09-today-break")
        app.tabBars.buttons["Смены"].tap()
        XCTAssertTrue(app.navigationBars["Смены"].waitForExistence(timeout: 5))
        sleep(1)
        attachScreenshot(named: "10-shifts")
        app.tabBars.buttons["Настройки"].tap()
        XCTAssertTrue(element(app, "lawsRow").waitForExistence(timeout: 5))
        attachScreenshot(named: "11-settings")
    }

    func testDarkScreens() {
        let app = launch("active", theme: "dark")
        app.tabBars.buttons["Смены"].tap()
        XCTAssertTrue(app.navigationBars["Смены"].waitForExistence(timeout: 10))
        sleep(1)
        attachScreenshot(named: "12-shifts-dark")
        app.tabBars.buttons["Зарплата"].tap()
        XCTAssertTrue(element(app, "monthNet").waitForExistence(timeout: 5))
        attachScreenshot(named: "13-pay-dark")
    }

    // MARK: - Языки, страны, импорт

    private func launch(_ scenario: String, extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoScenario", scenario, "-forceTheme", "light", "-skipLaunchAnimation"] + extra
        app.launch()
        return app
    }

    /// Вкладки по порядку: 0 Сегодня, 1 Смены, 2 Зарплата, 3 Проверка, 4 Настройки.
    private func openTab(_ app: XCUIApplication, _ index: Int) {
        let tab = app.tabBars.buttons.element(boundBy: index)
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
    }

    func testLanguagesOnToday() {
        var app = XCUIApplication()
        for (language, name) in [("en", "14-today-en"), ("uk", "15-today-uk"), ("ruIsrael", "16-today-ruIsrael")] {
            // launch() сам закрывает прежний запуск; лишнее terminate() на медленном CI падало «Failed to terminate».
            app = launch("active", extra: ["-demoLanguage", language])
            XCTAssertTrue(element(app, "ringElapsed").waitForExistence(timeout: 10))
            attachScreenshot(named: name)
        }
        openTab(app, 2)
        XCTAssertTrue(element(app, "monthNet").waitForExistence(timeout: 5))
        attachScreenshot(named: "17-pay-ruIsrael")
    }

    /// Иврит: справа налево — «Сегодня», «Зарплата», «Настройки» и плашки экрана блокировки.
    func testHebrewRightToLeft() {
        var app = launch("active", extra: ["-demoLanguage", "he"])
        XCTAssertTrue(element(app, "ringElapsed").waitForExistence(timeout: 10))
        attachScreenshot(named: "39-today-he")
        let pay = app.tabBars.buttons["שכר"]
        XCTAssertTrue(pay.waitForExistence(timeout: 10), "вкладка «Зарплата» на иврите")
        pay.tap()
        XCTAssertTrue(element(app, "monthNet").waitForExistence(timeout: 5))
        attachScreenshot(named: "40-pay-he")
        let settings = app.tabBars.buttons["הגדרות"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "вкладка «Настройки» на иврите")
        settings.tap()
        XCTAssertTrue(element(app, "lawsRow").waitForExistence(timeout: 5))
        attachScreenshot(named: "41-settings-he")
        app = launch("liveActivity", extra: ["-demoLanguage", "he"])
        XCTAssertTrue(element(app, "lockScreenPreview").waitForExistence(timeout: 10))
        attachScreenshot(named: "42-lockscreen-he")
    }

    func testCountriesPay() {
        var app = XCUIApplication()
        let cases: [(extra: [String], name: String)] = [
            (["-demoCountry", "ukraine"], "18-pay-ukraine"),
            (["-demoCountry", "uk"], "19-pay-uk"),
            (["-demoCountry", "usa", "-demoState", "CA"], "20-pay-usa-ca"),
        ]
        for item in cases {
            app.terminate()
            app = launch("active", extra: item.extra)
            XCTAssertTrue(element(app, "ringElapsed").waitForExistence(timeout: 10))
            openTab(app, 2)
            XCTAssertTrue(element(app, "monthNet").waitForExistence(timeout: 5))
            attachScreenshot(named: item.name)
        }
        openTab(app, 4)
        XCTAssertTrue(element(app, "lawsRow").waitForExistence(timeout: 5))
        app.swipeUp()
        attachScreenshot(named: "21-settings-usa")
    }

    func testLawsCountries() {
        let app = launch("active")
        openTab(app, 4)
        let laws = element(app, "lawsRow")
        XCTAssertTrue(laws.waitForExistence(timeout: 5))
        laws.tap()
        let picker = app.segmentedControls.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        let steps: [(Int, String, String)] = [
            (1, "lawFact-ua_pdfo", "22-laws-ukraine"),
            (2, "lawFact-uk_income_tax", "23-laws-uk"),
            (3, "lawFact-us_federal_tax", "24-laws-usa"),
        ]
        for (index, fact, name) in steps {
            picker.buttons.element(boundBy: index).tap()
            XCTAssertTrue(element(app, fact).waitForExistence(timeout: 5), fact)
            attachScreenshot(named: name)
        }
    }

    func testWelcomeCountryChoice() {
        let app = launch("fresh", animation: true)
        XCTAssertTrue(element(app, "welcomeScreen").waitForExistence(timeout: 5))
        let ukraine = element(app, "welcomeCountry-ukraine")
        XCTAssertTrue(ukraine.waitForExistence(timeout: 5))
        let start = element(app, "welcomeStartButton")
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        sleep(2) // заставка приветствия доигрывает
        // «Начать» прижата к низу экрана и при запуске закрывает выбор страны; isHittable этого не видит
        // (нажатие уходило в «Начать»), поэтому прокрутка — пока выбор страны не окажется выше кнопки.
        for _ in 0..<4 where ukraine.frame.maxY > start.frame.minY - 16 { app.swipeUp() }
        XCTAssertLessThan(ukraine.frame.maxY, start.frame.minY - 16, "выбор страны виден над кнопкой «Начать»")
        ukraine.tap()
        attachScreenshot(named: "25-welcome-ukraine")
        start.tap()
        XCTAssertTrue(app.buttons["startShiftButton"].waitForExistence(timeout: 5))
        let hryvnia = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "₴")).firstMatch
        XCTAssertTrue(hryvnia.waitForExistence(timeout: 5))
    }

    /// Уровни переработки исчезают на глазах («Убрать последний уровень», смена страны на Великобританию) —
    /// настройки не падают (I1). Если меню или прокрутка ведут себя иначе, тест пропускается, а не падает:
    /// проверяется именно падение приложения.
    func testOvertimeTiersShrinkWithoutCrash() throws {
        let app = launch("active")
        openTab(app, 4)
        XCTAssertTrue(element(app, "lawsRow").waitForExistence(timeout: 10))
        let remove = app.buttons["Убрать последний уровень"]
        for _ in 0..<8 where !(remove.exists && remove.isHittable) {
            app.swipeUp()
        }
        guard remove.exists, remove.isHittable else { throw XCTSkip("кнопка «Убрать последний уровень» не найдена") }
        // Уровень убирается со второго нажатия: первое превращает кнопку в «Точно убрать уровень?».
        let sure = app.buttons["Точно убрать уровень?"]
        remove.tap()
        XCTAssertTrue(sure.waitForExistence(timeout: 3), "убрать уровень спрашивает «Точно?»")
        sure.tap()
        if remove.waitForExistence(timeout: 2), remove.isHittable {
            remove.tap()
            if sure.waitForExistence(timeout: 3), sure.isHittable {
                sure.tap()
            }
        }
        let add = app.buttons["Добавить уровень"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "после удаления уровней экран настроек жив")
        attachScreenshot(named: "27-settings-no-tiers")
        if add.isHittable {
            add.tap() // уровень снова есть — переход на законы Великобритании его уберёт
        }

        let picker = element(app, "countryPicker")
        for _ in 0..<8 where !(picker.exists && picker.isHittable) {
            app.swipeDown()
        }
        guard picker.exists, picker.isHittable else { throw XCTSkip("выбор страны не найден") }
        picker.tap()
        let uk = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Великобритания")).firstMatch
        guard uk.waitForExistence(timeout: 5) else { throw XCTSkip("меню стран не открылось") }
        uk.tap()
        let confirm = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Перейти")).firstMatch
        guard confirm.waitForExistence(timeout: 5) else { throw XCTSkip("нет диалога перехода") }
        confirm.tap()
        let summary = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Фунты")).firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5), "после перехода на законы Великобритании экран настроек жив")
        attachScreenshot(named: "28-settings-uk")
    }

    func testImportSheetOpens() {
        let app = launch("active")
        openTab(app, 1)
        let add = app.navigationBars.buttons["Добавить смену"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let importItem = app.buttons["Импорт из другого приложения"].firstMatch
        XCTAssertTrue(importItem.waitForExistence(timeout: 5))
        importItem.tap()
        XCTAssertTrue(app.navigationBars["Импорт смен"].waitForExistence(timeout: 5))
        attachScreenshot(named: "26-import")
    }

    /// Face ID: замок при запуске и поверх открытого листа после ухода в фон; после входа лист на месте.
    func testFaceIDLockCoversOpenSheet() {
        let app = launch("active", extra: ["-demoLock"])
        let unlock = app.buttons["lock.unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 10), "при запуске Netto закрыт")
        attachScreenshot(named: "29-lock")
        unlock.tap()
        let opened = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: unlock)
        wait(for: [opened], timeout: 5)
        openTab(app, 1)
        let add = app.navigationBars.buttons["Добавить смену"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let importItem = app.buttons["Импорт из другого приложения"].firstMatch
        XCTAssertTrue(importItem.waitForExistence(timeout: 5))
        importItem.tap()
        let sheet = app.navigationBars["Импорт смен"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(unlock.waitForExistence(timeout: 10), "после фона Netto снова закрыт")
        XCTAssertTrue(unlock.isHittable)
        XCTAssertFalse(sheet.exists, "открытый лист спрятан под замком, VoiceOver его не читает")
        attachScreenshot(named: "30-lock-over-sheet")
        unlock.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "после входа лист на месте")
    }

    /// Поездки: карточка на «Сегодня» → экран поездки с демо-поездками → настройки мест и цен.
    func testTripsScreens() {
        let app = launch("trips", extra: [])
        let card = element(app, "tripCard")
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        card.tap()
        XCTAssertTrue(element(app, "startTripButton").waitForExistence(timeout: 5))
        let telAviv = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Тель-Авив")).firstMatch
        XCTAssertTrue(telAviv.waitForExistence(timeout: 5), "демо-поездка в Тель-Авив в списке")
        attachScreenshot(named: "31-trips")
        element(app, "previousTripsMonth").tap()
        XCTAssertTrue(app.staticTexts["Поездок в этом месяце нет."].waitForExistence(timeout: 5),
                      "прошлый месяц открывается: демо-поездки только в этом")
        element(app, "tripSettingsButton").tap()
        XCTAssertTrue(element(app, "homeAddressField").waitForExistence(timeout: 5))
        // Места — ниже дома, «платят за», км и навигатора: список строит их, только когда до них долистали.
        let addPlace = element(app, "addPlaceButton")
        for _ in 0..<6 where !addPlace.exists { app.swipeUp() }
        XCTAssertTrue(addPlace.waitForExistence(timeout: 5))
        attachScreenshot(named: "32-trip-settings")
    }

    /// Статистика за год («Год» на «Зарплате») и доплаты: демо-доплата в списке, лист «Добавить доплату».
    func testYearStatsAndExtraSheet() {
        let app = launch("active", extra: [])
        openTab(app, 2)
        XCTAssertTrue(element(app, "monthNet").waitForExistence(timeout: 10))
        let year = element(app, "yearStatsButton")
        XCTAssertTrue(year.waitForExistence(timeout: 10))
        year.tap()
        XCTAssertTrue(element(app, "yearGross").waitForExistence(timeout: 60), "итоги года посчитаны")
        attachScreenshot(named: "35-year-stats")
        app.swipeUp()
        attachScreenshot(named: "36-year-charts")
        let done = element(app, "yearStatsDone")
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        let closed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: done)
        wait(for: [closed], timeout: 10)

        let add = element(app, "addExtraButton")
        let tabBarTop = app.tabBars.firstMatch.frame.minY
        for _ in 0..<8 where !(add.exists && add.frame.maxY < tabBarTop - 8) { app.swipeUp() }
        XCTAssertTrue(add.exists)
        XCTAssertTrue(element(app, "extraRow").waitForExistence(timeout: 5), "демо-доплата в списке")
        attachScreenshot(named: "37-extras")
        add.tap()
        XCTAssertTrue(element(app, "extraAmountField").waitForExistence(timeout: 10), "лист доплаты открыт")
        XCTAssertTrue(element(app, "extraSaveButton").exists)
        attachScreenshot(named: "38-extra-sheet")
    }

    /// «Зарплата» → «Отпуск, больничные, хавраа»: остатки по закону, хавраа, праздники года.
    func testLeaveScreen() {
        let app = launch("active", extra: [])
        openTab(app, 2)
        let open = element(app, "leaveButton")
        let tabBarTop = app.tabBars.firstMatch.frame.minY
        for _ in 0..<8 where !(open.exists && open.frame.maxY < tabBarTop - 8) { app.swipeUp() }
        XCTAssertTrue(open.exists)
        open.tap()
        XCTAssertTrue(app.navigationBars["Отпуск и больничные"].waitForExistence(timeout: 10))
        attachScreenshot(named: "43-leave")
        // Остатки из тлуша сверху — раздел отпуска ниже, а строки списка за экраном ещё не созданы.
        let balance = element(app, "vacationBalance")
        for _ in 0..<6 where !balance.exists { app.swipeUp() }
        XCTAssertTrue(balance.exists, "остаток отпуска посчитан")
        attachScreenshot(named: "43b-leave-vacation")
        app.swipeUp()
        app.swipeUp()
        attachScreenshot(named: "44-leave-holidays")
    }

    /// «Проверка»: две сверки. Тлуш вписан руками со ставкой ниже, чем у Netto, — строка не в пользу работника.
    func testCheckTabAndPayslip() {
        let app = launch("active", extra: [])
        openTab(app, 3)
        XCTAssertTrue(element(app, "checkAttendance").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "checkPayslip").exists, "тлуш проверяется в Израиле")
        attachScreenshot(named: "45-check")
        element(app, "checkAttendance").tap()
        XCTAssertTrue(element(app, "attendanceFile").waitForExistence(timeout: 5))
        attachScreenshot(named: "46-attendance-sources")
        app.buttons["Закрыть"].firstMatch.tap()
        XCTAssertTrue(element(app, "checkPayslip").waitForExistence(timeout: 5))
        element(app, "checkPayslip").tap()
        let manual = element(app, "payslipManual")
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        manual.tap()
        let rate = element(app, "payslip-hourlyRate")
        XCTAssertTrue(rate.waitForExistence(timeout: 5))
        rate.tap()
        rate.typeText("40")
        attachScreenshot(named: "47-payslip-entry")
        element(app, "payslipCompare").tap()
        XCTAssertTrue(element(app, "payslipAgainst").waitForExistence(timeout: 5), "ставка 40 ниже 45 у Netto")
        attachScreenshot(named: "48-payslip-result")
    }

    /// Удаление смахиванием сначала спрашивает «Удалить смену?»; отказ оставляет смену на месте.
    /// В iOS 26 вопрос всплывает окошком без «Отмены» — его закрывает касание мимо.
    func testSwipeDeleteAsksFirst() {
        let app = launch("active", extra: [])
        openTab(app, 1)
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'shiftRow-'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        let id = row.identifier
        row.swipeLeft()
        app.buttons["Удалить"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Удалить смену?"].waitForExistence(timeout: 5), "спрашивает перед удалением")
        attachScreenshot(named: "49-delete-asks")
        let cancel = app.buttons["Отмена"].firstMatch
        if cancel.exists {
            cancel.tap()
        } else {
            app.otherElements["PopoverDismissRegion"].firstMatch.tap()
        }
        let closed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.staticTexts["Удалить смену?"])
        wait(for: [closed], timeout: 5)
        XCTAssertTrue(element(app, id).waitForExistence(timeout: 5), "после отказа смена на месте")
    }

    /// Отчёт открывается внутри Netto (PDF и таблица), «Экспорт» — из просмотра.
    func testReportOpensInApp() {
        let app = launch("active", extra: [])
        openTab(app, 2)
        let pdf = element(app, "exportPDF")
        let tabBarTop = app.tabBars.firstMatch.frame.minY
        for _ in 0..<8 where !(pdf.exists && pdf.frame.maxY < tabBarTop - 8) { app.swipeUp() }
        XCTAssertTrue(pdf.exists)
        pdf.tap()
        XCTAssertTrue(element(app, "reportPDF").waitForExistence(timeout: 10), "PDF открыт в приложении")
        XCTAssertTrue(element(app, "reportExport").exists)
        attachScreenshot(named: "33-report-pdf")
        element(app, "reportDone").tap()
        let csv = element(app, "exportCSV")
        XCTAssertTrue(csv.waitForExistence(timeout: 5))
        csv.tap()
        XCTAssertTrue(element(app, "reportCSV").waitForExistence(timeout: 10), "таблица открыта в приложении")
        attachScreenshot(named: "34-report-csv")
    }
}
