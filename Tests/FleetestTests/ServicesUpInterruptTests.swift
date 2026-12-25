import XCTest
import FTCore
@testable import fleetest

/// `services up` の中断: 所有者が終わらなくても、上限か2回目の中断で抜ける(前は所有者の終わりを上限なしで待った)
final class ServicesUpInterruptTests: XCTestCase {
    func testReturnsTrueWhenTheOwnerExits() {
        let polls = LockedValue(0)
        XCTAssertTrue(ServicesCommand.waitForOwnerExit(
            isRunning: { polls.withLock { $0 += 1; return $0 < 3 } }, budgetSeconds: 5,
            stopWaiting: { false }, pollSeconds: 0.01))
    }

    func testStopsAtTheBudget() {
        let started = Date()
        XCTAssertFalse(ServicesCommand.waitForOwnerExit(
            isRunning: { true }, budgetSeconds: 0.2, stopWaiting: { false }, pollSeconds: 0.01))
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(started), 0.2)
    }

    func testASecondInterruptStopsWaitingAtOnce() {
        XCTAssertFalse(ServicesCommand.waitForOwnerExit(
            isRunning: { true }, budgetSeconds: 60, stopWaiting: { true }, pollSeconds: 0.01))
    }

    func testTheDefaultBudgetIsPinned() {
        XCTAssertEqual(ServicesTeardown.defaultTeardownBudgetSeconds, 40)
    }
}
