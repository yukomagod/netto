import XCTest
@testable import Netto

final class StepGridTests: XCTestCase {
    func testBreakStepsLandOnQuarterHours() {
        XCTAssertEqual(StepGrid.down(4, step: 15, range: 0...240), 0)
        XCTAssertEqual(StepGrid.up(4, step: 15, range: 0...240), 15)
        XCTAssertEqual(StepGrid.down(0, step: 15, range: 0...240), 0)
        XCTAssertEqual(StepGrid.up(240, step: 15, range: 0...240), 240)
    }

    func testGoalReachesWholeHoursAndLawNorm() {
        XCTAssertEqual(StepGrid.down(516, step: 30, stops: [516], range: 30...1440), 510)
        XCTAssertEqual(StepGrid.down(510, step: 30, stops: [516], range: 30...1440), 480)
        XCTAssertEqual(StepGrid.up(510, step: 30, stops: [516], range: 30...1440), 516)
        XCTAssertEqual(StepGrid.up(516, step: 30, stops: [516], range: 30...1440), 540)
    }
}
