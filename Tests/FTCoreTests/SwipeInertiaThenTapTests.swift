// swipe の直後の tap は、swipe が残した慣性を空打ちで吸ってから撃つ(CMP / Flutter の iOS。
// 負荷テスト 2026-10-30 c F6: tap が ok なのに慣性を止めただけで押せていない)。
// 吸うのは自前描画の iOS で、直前のステップの swipe が慣性を残したときだけ

import XCTest
@testable import FTCore

final class SwipeInertiaThenTapTests: XCTestCase {

    private func row() -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: "row_12", label: "row 12", value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: 300, width: 370, height: 56), depth: 3)
    }

    private func list() -> ElementInfo {
        ElementInfo(ref: 2, type: "scrollView", identifier: "list", label: nil, value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: 100, width: 402, height: 600), depth: 1, scrollable: true)
    }

    private func make(_ app: AppUIFramework, inAppPrimary: Bool = false, releases: Bool = true,
                      inList: Bool = true) -> (StepExecutor, FakeAppDriver) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [inList ? [list(), row()] : [row()]])
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: inAppPrimary,
                                    releasesScrollTouch: releases, isAndroid: !releases, tunables: RunTunables(),
                                    uiFramework: app)
        return (executor, driver)
    }

    private let swipe = FlowStep(action: "swipe", direction: "up")
    private let tap = FlowStep(action: "tap", locator: FlowLocator(id: "row_12"))

    func testTapAfterSwipeAbsorbsTheMomentumOnCompose() async {
        let (executor, driver) = make(.compose)
        _ = await executor.execute(swipe)
        XCTAssertEqual(driver.dragCalls.count, 0, "swipe 自身は空打ちを撃たない")
        _ = await executor.execute(tap)
        XCTAssertEqual(driver.dragCalls.count, 1)
    }

    /// XCUITest(木が動きに遅れる)では空打ちの前に撮り直す。撮り直した木で対象を引き直せなければ**撃たずに失敗**
    /// (撮った時点でブリッジの ref の表はその木のもの = 前の木の ref 1 は別の行を指す)
    func testTapIsRefusedWhenTheRetakenTreeLosesTheTarget() async {
        let other = ElementInfo(ref: 1, type: "button", identifier: "row_99", label: "row 99", value: nil,
                                placeholder: nil, enabled: true,
                                frame: FTRect(x: 16, y: 300, width: 370, height: 56), depth: 3)
        let (executor, driver) = make(.compose)
        driver.treeLags = true
        _ = await executor.execute(swipe)
        let tapStepStart = driver.snapshotCallCount
        let tapsBefore = driver.log.entries.filter { $0.hasPrefix("primary.tap(") }.count
        // tap のステップの最初の読み(解決)までは元の木、その次の読み(慣性の空打ちの前の撮り直し)から対象が消える
        driver.snapshotElements = Array(repeating: [list(), row()], count: tapStepStart + 1) + [[list(), other]]
        let outcome = await executor.execute(tap)
        XCTAssertEqual(driver.snapshotCallCount, tapStepStart + 2, "撮り直しの経路を通っていない: \(driver.log.entries)")
        XCTAssertFalse(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(driver.log.entries.filter { $0.hasPrefix("primary.tap(") }.count, tapsBefore, "\(driver.log.entries)")
        XCTAssertEqual(driver.dragCalls.count, 0)
    }

    /// 撮り直した木で引き直せたら、空打ちを撃たない枝(押す点が手前の要素に取られている = 空打ちが安全でない)でも
    /// **撮り直した木の ref で押す**(前の木の ref 1 は撮り直した木では別の物を指しうる)
    func testTapUsesTheRetakenRefWhenTheEmptyDragIsNotSafe() async {
        let moved = ElementInfo(ref: 5, type: "button", identifier: "row_12", label: "row 12", value: nil,
                                placeholder: nil, enabled: true,
                                frame: FTRect(x: 16, y: 300, width: 370, height: 56), depth: 3)
        let badge = ElementInfo(ref: 6, type: "staticText", identifier: "badge", label: "new", value: nil,
                                placeholder: nil, enabled: true,
                                frame: FTRect(x: 180, y: 310, width: 60, height: 40), depth: 3)
        let (executor, driver) = make(.compose)
        driver.treeLags = true
        _ = await executor.execute(swipe)
        let tapStepStart = driver.snapshotCallCount
        driver.snapshotElements = Array(repeating: [list(), row()], count: tapStepStart + 1) + [[list(), moved, badge]]
        _ = await executor.execute(tap)
        XCTAssertEqual(driver.dragCalls.count, 0, "空打ちが安全でない配置になっていない: \(driver.log.entries)")
        XCTAssertEqual(driver.log.entries.filter { $0.hasPrefix("primary.tap(") }.last, "primary.tap(ref:5)",
                       "\(driver.log.entries)")
    }

    /// 探索つきの tap でも、対象が最初から見えていて1本も送らなければ、前の swipe の慣性は残っている
    func testSearchThatSentNoSwipeStillAbsorbsTheMomentum() async {
        let (executor, driver) = make(.compose)
        _ = await executor.execute(swipe)
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_12"), direction: "down"))
        XCTAssertEqual(driver.dragCalls.count, 1, "\(driver.log.entries)")
    }

    func testTheMomentumIsAbsorbedOnlyOnce() async {
        let (executor, driver) = make(.compose)
        _ = await executor.execute(swipe)
        _ = await executor.execute(tap)
        _ = await executor.execute(tap)
        XCTAssertEqual(driver.dragCalls.count, 1)
    }

    func testTapWithoutAPriorSwipeDoesNotDrag() async {
        let (executor, driver) = make(.compose)
        _ = await executor.execute(tap)
        XCTAssertEqual(driver.dragCalls.count, 0)
    }

    func testUIKitAndAndroidDoNotDrag() async {
        let (uikit, uikitDriver) = make(.uikit)
        _ = await uikit.execute(swipe)
        _ = await uikit.execute(tap)
        XCTAssertEqual(uikitDriver.dragCalls.count, 0)
        let (android, androidDriver) = make(.compose, releases: false)
        _ = await android.execute(swipe)
        _ = await android.execute(tap)
        XCTAssertEqual(androidDriver.dragCalls.count, 0)
    }

    func testButtonOutsideAnyListDoesNotPayForTheDrag() async {
        let (executor, driver) = make(.compose, inList: false)
        _ = await executor.execute(swipe)
        _ = await executor.execute(tap)
        XCTAssertEqual(driver.dragCalls.count, 0)
    }

    func testFlutterIsNotDraggedEvenAfterARealFinger() async {
        let (executor, driver) = make(.flutter)
        _ = await executor.execute(swipe)
        _ = await executor.execute(tap)
        XCTAssertEqual(driver.dragCalls.count, 0)
    }

    func testFlutterInAppSwipeLeavesNoInertiaToAbsorb() async {
        let (executor, driver) = make(.flutter, inAppPrimary: true)
        _ = await executor.execute(swipe)
        _ = await executor.execute(tap)
        XCTAssertEqual(driver.dragCalls.count, 0)
    }

    /// 座標ドラッグの払い(swipePointToPoint / swipeElementToElement / swipeBy / flick)も慣性を残す。
    /// 立てるのは swipeWithFallback を通る swipe 系だけで、座標の払いは立てていなかった(分類は StepAction.dragsByCoordinates)
    func testTapAfterAPointToPointSwipeAbsorbsTheMomentum() async {
        let (executor, driver) = make(.compose)
        _ = await executor.execute(FlowStep(action: "swipePointToPoint", x: 200, y: 600, toX: 200, toY: 300))
        XCTAssertEqual(driver.dragCalls.count, 1, "払い自身の1本だけ")
        _ = await executor.execute(tap)
        XCTAssertEqual(driver.dragCalls.count, 2, "次の tap の前に空打ちで吸う")
    }

    func testDragClassificationTable() {
        let dragging = Set(StepAction.allCases.filter(\.dragsByCoordinates))
        XCTAssertEqual(dragging, [.flick, .swipePointToPoint, .swipeElementToElement, .swipeBy])
    }
}
