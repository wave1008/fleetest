// キーボードが出ている回の送り・探索・寄せ: 閉じた後は照合してから軌跡を作り直す・指はキーの上に置かない・
// 木から消えた名指しの枠は閉じて引き直す・Web のページを中の小さい一覧より先に払う

import XCTest
@testable import FTCore

private func el(_ ref: Int, _ type: String, id: String? = nil, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                scrollable: Bool? = nil) -> ElementInfo {
    ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                frame: FTRect(x: x, y: y, width: w, height: h), depth: 1, scrollable: scrollable)
}

final class KeyboardSwipeAftermathTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 2340, height: 1080)
    private let fullKeyboard = FTRect(x: 0, y: 60, width: 2340, height: 1020)
    private let bar = el(1, "other", id: "bar", 0, 0, 2340, 50)
    private let lowList = el(2, "scrollView", id: "rows", 100, 700, 2000, 380, scrollable: true)

    private func make(before: [ElementInfo], after: [ElementInfo], keyboard: FTRect) -> (StepExecutor, FakeAppDriver) {
        let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [before])
        driver.screenOverride = screen
        driver.keyboardFrame = keyboard
        driver.afterHideKeyboard = {
            driver.keyboardFrame = nil
            driver.snapshotElements = [after]
        }
        return (StepExecutor(driver: driver, releasesScrollTouch: false, isAndroid: true, tunables: RunTunables(), uiFramework: .uikit),
                driver)
    }

    private func search(_ assert: String?, _ id: String, frame: String? = nil) -> FlowStep {
        FlowStep(action: assert == nil ? "scrollTo" : nil, assert: assert, locator: FlowLocator(id: id), direction: "up", timeout: 0,
                 maxSwipes: 2, scrollFrame: frame.map { FlowLocator(id: $0) })
    }

    func testTargetShownByClosingTheKeyboardIsNotSwipedPast() async {
        let field = el(3, "textField", id: "field_password", 200, 800, 1800, 170)
        let (executor, driver) = make(before: [bar], after: [bar, field], keyboard: fullKeyboard)
        let outcome = await executor.execute(search("notExists", "field_password"))
        XCTAssertFalse(outcome.status.isSuccess, "閉じて見えた欄を無いと言った: \(outcome.status)")
        XCTAssertEqual(driver.swipeDirections.count, 0)
    }

    /// 対照: 閉じた後の木にも無ければ、その木から作った軌跡で払う(唯一の低い一覧の中 = 一覧より長く払わない)
    func testStrokeAfterClosingIsMadeFromTheClosedTree() async throws {
        let (executor, driver) = make(before: [bar], after: [bar, lowList], keyboard: fullKeyboard)
        _ = await executor.execute(search(nil, "missing"))
        let path = try XCTUnwrap(driver.swipePaths.first ?? nil)
        XCTAssertTrue(lowList.frame.containsClosed(x: path.fromX, y: path.fromY), "\(path)")
        XCTAssertTrue(lowList.frame.containsClosed(x: path.toX, y: path.toY), "\(path)")
    }

    func testNudgeIsNotDraggedOverTheKeyboard() async {
        let sliver = el(3, "staticText", id: "target", 100, 1070, 2000, 10)
        let (executor, driver) = make(before: [bar, lowList, sliver], after: [bar, lowList, sliver], keyboard: fullKeyboard)
        var dragsWhenClosed: Int?
        driver.afterHideKeyboard = {
            dragsWhenClosed = dragsWhenClosed ?? driver.dragCalls.count
            driver.keyboardFrame = nil
        }
        _ = await executor.execute(search(nil, "target"))
        XCTAssertEqual(dragsWhenClosed, 0, "キーボードの上をなぞった(または閉じていない): \(driver.dragCalls)")
    }

    func testDragAreaKeepsOffAnAttachedKeyboard() {
        let (executor, _) = make(before: [], after: [], keyboard: fullKeyboard)
        XCTAssertNil(executor.keyboardFreeDragArea(lowList.frame, screen: screen, keyboard: fullKeyboard))
        let half = FTRect(x: 0, y: 500, width: 2340, height: 580)
        XCTAssertEqual(executor.keyboardFreeDragArea(screen, screen: screen, keyboard: half),
                       FTRect(x: 0, y: 48, width: 2340, height: 452), "中心線をまたぐ帯は帯の上に収める")
        let above = FTRect(x: 0, y: 100, width: 2340, height: 200)
        XCTAssertEqual(executor.keyboardFreeDragArea(above, screen: screen, keyboard: half), above, "容器を下へ伸ばさない")
        XCTAssertEqual(executor.keyboardFreeDragArea(lowList.frame, screen: screen, keyboard: nil), lowList.frame)
        let floating = FTRect(x: 600, y: 300, width: 900, height: 500)
        XCTAssertNotNil(executor.keyboardFreeDragArea(screen, screen: screen, keyboard: floating), "浮いたキーボードでは止めない")
    }

    func testVisibleDragAreaKeepsOffALandscapeKeyboard() {
        let keyboard = FTRect(x: 0, y: 500, width: 2340, height: 580)
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0,
                                        keyboardShown: true, keyboardFrame: keyboard)
        XCTAssertEqual(KeyboardGeometry.visibleDragArea(FTRect(x: 0, y: 200, width: 2340, height: 800), in: snapshot),
                       FTRect(x: 0, y: 200, width: 2340, height: 300))
        XCTAssertNil(KeyboardGeometry.visibleDragArea(lowList.frame, in: snapshot))
    }

    func testReverseSweepKeepsOffTheKeyboard() async throws {
        let keyboard = FTRect(x: 0, y: 500, width: 2340, height: 580)
        let (executor, driver) = make(before: [bar], after: [bar], keyboard: keyboard)
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await executor.reverseSweep(step: search(nil, "missing"), container: FTRect(x: 0, y: 100, width: 2340, height: 900),
                                            searching: .up, start: nil, maxDrags: 1, phase: &phase)
        let drag = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertLessThan(max(drag.fromY, drag.toY), keyboard.y, "\(drag)")
    }

    func testNamedFrameHiddenByTheKeyboardIsResolvedAfterClosing() async throws {
        for step in [FlowStep(action: "scroll", direction: "up", maxSwipes: 1, scrollFrame: FlowLocator(id: "rows")),
                     search(nil, "missing", frame: "rows")] {
            let (executor, driver) = make(before: [bar], after: [bar, lowList], keyboard: fullKeyboard)
            let outcome = await executor.execute(step)
            let path = try XCTUnwrap(driver.swipePaths.first ?? nil, "払っていない: \(outcome.status)")
            XCTAssertTrue(lowList.frame.containsClosed(x: path.fromX, y: path.fromY), "\(path)")
        }
    }

    /// 反例: キーボードが無いのに枠が無いのはセレクタの誤り = 閉じずに断る
    func testMissingFrameWithoutAKeyboardStillFails() async {
        let (executor, driver) = make(before: [bar], after: [bar, lowList], keyboard: fullKeyboard)
        driver.keyboardFrame = nil
        let outcome = await executor.execute(FlowStep(action: "scroll", direction: "up", maxSwipes: 1,
                                                      scrollFrame: FlowLocator(id: "rows")))
        XCTAssertFalse(outcome.status.isSuccess)
        XCTAssertEqual(driver.swipeDirections.count, 0)
    }

    func testWebPageWinsOverAnInnerColumnWhileTheKeyboardIsUp() {
        let page = el(1, "webView", 0, 106, 402, 734)
        let column = el(2, "other", id: "drum", 91, 200, 108, 132, scrollable: true)
        func picked(_ elements: [ElementInfo]) -> Int? {
            KeyboardGeometry.keyboardScrollContainer(
                in: SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements,
                                     truncatedCount: 0, keyboardShown: true, keyboardFrame: FTRect(x: 0, y: 500, width: 402, height: 374)),
                vertical: true)?.ref
        }
        XCTAssertEqual(picked([page, column]), 1)
        XCTAssertEqual(picked([column]), 2)
        XCTAssertEqual(picked([el(3, "webView", 0, 106, 402, 60), column]), 2, "一覧を囲まない WebView は相手にしない")
        XCTAssertEqual(picked([page, el(4, "other", id: "feed", 0, 166, 402, 614, scrollable: true)]), 4, "ページの本文の一覧は替えない")
    }
}
