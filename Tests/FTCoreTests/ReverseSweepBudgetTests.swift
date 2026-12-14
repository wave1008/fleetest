// 順方向の払いが行を飛び越した探索の逆走査は、順方向に送った本数ぶん戻れる上限を持つ(DR-263)。
// 破ると: 実機 iPhone の Flutter で途中の行を飛び越した探索が、逆走査 8 本で始点へ戻り切れず在る行に届かない

import XCTest
@testable import FTCore

final class ReverseSweepBudgetTests: XCTestCase {
    func testWithoutSkippingTheDefaultLimitStays() {
        XCTAssertEqual(ScrollRecoveryGeometry.reverseSweepBudget(forwardSwipes: 6, contentSkipped: false), 8)
    }

    /// 実測の形: 枠なしの払い 6 本で末尾へ着き、逆走査 8 本では row_17 までしか戻れなかった(始点 row_01・対象 row_14)
    func testSkippingSearchGetsDragsForEveryForwardSwipe() {
        XCTAssertEqual(ScrollRecoveryGeometry.reverseSweepBudget(forwardSwipes: 6, contentSkipped: true), 24)
    }

    func testFewSwipesKeepTheFloor() {
        XCTAssertEqual(ScrollRecoveryGeometry.reverseSweepBudget(forwardSwipes: 1, contentSkipped: true), 8)
    }

    func testConstantsArePinned() {
        XCTAssertEqual(ScrollRecoveryGeometry.reverseSweepMaxSwipes, 8)
        XCTAssertEqual(ScrollRecoveryGeometry.reverseSweepDragsPerSkippingSwipe, 4)
    }
}
