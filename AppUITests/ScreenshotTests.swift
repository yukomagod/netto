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
        let end = app.buttons["endShiftButton"]
        XCTAssertTrue(end.waitForExistence(timeout: 5))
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
        XCTAssertTrue(app.buttons["breakButton"].waitForExistence(timeout: 5))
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
}
