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

    private func attachScreenshot(named name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testLaunchAnimationLandsOnToday() {
        let app = launch("active", animation: true)
        XCTAssertTrue(app.otherElements["launchAnimation"].waitForExistence(timeout: 3) || app.staticTexts["ringElapsed"].exists)
        attachScreenshot(named: "00-launch")
        XCTAssertTrue(app.staticTexts["ringElapsed"].waitForExistence(timeout: 4))
    }

    func testTodayActiveLightDark() {
        var app = launch("active", theme: "light")
        XCTAssertTrue(app.staticTexts["ringElapsed"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["goalCaption"].exists)
        attachScreenshot(named: "01-today-light")
        app.terminate()
        app = launch("active", theme: "dark")
        XCTAssertTrue(app.staticTexts["ringElapsed"].waitForExistence(timeout: 10))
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
        XCTAssertTrue(app.staticTexts["monthNet"].waitForExistence(timeout: 5))
        attachScreenshot(named: "03-pay")
    }

    func testShiftEditLivePreview() {
        let app = launch("active")
        app.tabBars.buttons["Смены"].tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'shiftRow-'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        let total = app.staticTexts["shiftTotal"]
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        let before = total.label
        app.buttons["endPlusButton"].tap()
        XCTAssertNotEqual(app.staticTexts["shiftTotal"].label, before)
        attachScreenshot(named: "04-edit")
    }

    func testLiveActivityPreview() {
        let app = launch("liveActivity", theme: "dark")
        XCTAssertTrue(app.otherElements["lockScreenPreview"].waitForExistence(timeout: 10))
        attachScreenshot(named: "06-lockscreen")
    }

    func testLawsLinks() {
        let app = launch("active")
        app.tabBars.buttons["Настройки"].tap()
        app.buttons["lawsRow"].tap()
        let fact = app.otherElements["lawFact-tax_brackets"]
        XCTAssertTrue(fact.waitForExistence(timeout: 5))
        XCTAssertTrue(app.links["Официальный документ"].firstMatch.exists || app.buttons["Официальный документ"].firstMatch.exists)
        attachScreenshot(named: "05-laws")
    }
}
