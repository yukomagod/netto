import SwiftUI
import UIKit
import XCTest
import NettoCore
@testable import Netto

/// Один цвет — одно значение: на «Зарплате» синий — обычные часы, а не ещё и пенсия; янтарный — переработка,
/// а не Битуах Леуми; красный подоходного — не больничные.
final class PaletteTests: XCTestCase {
    private func rgb(_ color: Color) -> [Int] {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue].map { Int(($0 * 255).rounded()) }
    }

    func testDeductionsDoNotReuseEarningColors() {
        let earnings = Set(PayCategory.allCases.map { rgb(Palette.color($0)) })
        for id in ["income_tax", "federal_tax", "pdfo", "state_tax", "local_tax", "military_levy", "bl", "health", "ni",
                   "esv", "social_security", "medicare", "pension", "keren", "student_loan", "retirement"] {
            XCTAssertFalse(earnings.contains(rgb(Palette.deduction(id))), id)
        }
    }

    /// Разные по смыслу начисления — разными цветами; шабат 150/175/200 — один цвет, השלמה — светлее обычных часов.
    func testEarningGroupsHaveTheirOwnColors() {
        let groups: [[PayCategory]] = [[.base, .hashlama], [.ot125], [.ot150], [.rest150, .rest175, .rest200],
                                       [.nightBonus], [.vacation, .holidayPay], [.sick], [.travel], [.extra]]
        XCTAssertEqual(Set(groups.map { rgb(Palette.color($0[0])) }).count, groups.count)
        XCTAssertEqual(rgb(Palette.color(.base)), [0x3B, 0x82, 0xF6], "обычные часы — синие")
    }
}
