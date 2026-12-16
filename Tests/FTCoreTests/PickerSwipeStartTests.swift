// 画面を送る払いの始点がピッカーのホイールの上なら、同じ高さで横にずらす(`PickerSwipeStart`・`StepExecutor.avoidingPickerWheelStart`)。
// 形は E2EX-Android の固有部品(ScrollView の中に日付ピッカーの3本の輪・既定の始点 (640, 0.7h) が日の輪の上)。

import XCTest
@testable import FTCore

private let screen = FTRect(x: 0, y: 0, width: 1280, height: 2856)

private func element(_ ref: Int, _ type: String, _ frame: FTRect, scrollable: Bool? = nil) -> ElementInfo {
    ElementInfo(ref: ref, type: type, identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                frame: frame, depth: 1, scrollable: scrollable)
}

/// ページ(48..1232)の中の3本の輪(年・月・日)。輪の縦は 1536..2076 で、既定の始点 y = 1999.2 を含む
private let page = element(1, "scrollView", FTRect(x: 48, y: 501, width: 1184, height: 2235), scrollable: true)
private let wheels = [
    element(2, "pickerWheel", FTRect(x: 72, y: 1536, width: 192, height: 540), scrollable: true),
    element(3, "pickerWheel", FTRect(x: 336, y: 1536, width: 192, height: 540), scrollable: true),
    element(4, "pickerWheel", FTRect(x: 576, y: 1536, width: 192, height: 540), scrollable: true),
]

final class PickerSwipeStartTests: XCTestCase {

    private let up = FTSwipePath(fromX: 640, fromY: 1999.2, toX: 640, toY: 856.8)

    /// 始点が日の輪の上: 同じ高さで輪の無いいちばん広い区間(768..1232)の中央へずらす。高さと送る距離は変えない
    func testMovesTheStartToTheWidestFreeSpanAtTheSameHeight() {
        guard case .moved(let path, let wheel) = PickerSwipeStart.decide(path: up, vertical: true, aim: nil, elements: [page] + wheels,
                                                                          screen: screen, minimumSpan: 0) else { return XCTFail("ずらしていない") }
        XCTAssertEqual(wheel.ref, 4)
        XCTAssertEqual(path.fromX, 1000)
        XCTAssertEqual(path.toX, 1000)
        XCTAssertEqual(path.fromY, up.fromY)
        XCTAssertEqual(path.toY, up.toY)
    }

    /// 横の範囲はページ(送るつもりの一覧)の中: 画面の右端(1232..1280)まで広げない
    func testKeepsTheStartInsideTheScrollingContainer() {
        let narrowPage = element(1, "scrollView", FTRect(x: 0, y: 501, width: 900, height: 2235), scrollable: true)
        guard case .moved(let path, _) = PickerSwipeStart.decide(path: up, vertical: true, aim: nil, elements: [narrowPage] + wheels,
                                                                  screen: screen, minimumSpan: 0) else { return XCTFail("ずらしていない") }
        XCTAssertEqual(path.fromX, 834, "768..900 の中央(画面の 768..1280 の中央 1024 は一覧の外)")
    }

    func testLeavesAStartThatIsNotOnAWheel() {
        let beside = FTSwipePath(fromX: 1000, fromY: 1999.2, toX: 1000, toY: 856.8)
        guard case .keep = PickerSwipeStart.decide(path: beside, vertical: true, aim: nil, elements: [page] + wheels, screen: screen, minimumSpan: 0)
        else { return XCTFail("輪の上ではないのにずらした") }
    }

    /// 横の払いでは輪は回らない
    func testLeavesAHorizontalSwipe() {
        let left = FTSwipePath(fromX: 640, fromY: 1999.2, toX: 256, toY: 1999.2)
        guard case .keep = PickerSwipeStart.decide(path: left, vertical: false, aim: nil, elements: [page] + wheels, screen: screen, minimumSpan: 0)
        else { return XCTFail("横の払いをずらした") }
    }

    /// 同じ高さが端から端まで輪で埋まっている = ずらす先が無い
    func testBlocksWhenWheelsFillTheWholeWidth() {
        let wide = element(5, "pickerWheel", FTRect(x: 0, y: 1536, width: 1280, height: 540), scrollable: true)
        guard case .blocked(let wheel) = PickerSwipeStart.decide(path: up, vertical: true, aim: nil, elements: [page, wide], screen: screen, minimumSpan: 0)
        else { return XCTFail("ずらす先が無いのに blocked にしなかった") }
        XCTAssertEqual(wheel.ref, 5)
    }

    /// 狙った枠(scrollFrame)がホイール自身 = ホイールを回すのが目的なのでずらさない。ページを狙った払いはずらす
    func testLeavesASwipeAimedAtTheWheelItself() {
        guard case .keep = PickerSwipeStart.decide(path: up, vertical: true, aim: wheels[2].frame, elements: [page] + wheels, screen: screen, minimumSpan: 0)
        else { return XCTFail("ホイールを狙った払いをずらした") }
        guard case .moved = PickerSwipeStart.decide(path: up, vertical: true, aim: page.frame, elements: [page] + wheels, screen: screen, minimumSpan: 0)
        else { return XCTFail("ページを狙った払いをずらさなかった") }
    }

    /// flick(画面基点の固定幾何・drag で撃つ)も同じ: 下→上の始点 (200, 800*(1-ratio)) が輪の上なら脇へ
    func testExecutorMovesAFlickStartOffTheWheel() async throws {
        let driver = FakeAppDriver(name: "android", log: CallLog(), snapshotElements: [tallPicker])
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "flick", direction: "bottomToTop"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        let sent = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertEqual(sent.fromX, 310, "輪(100..220)の右の 220..400 の中央")
        XCTAssertTrue(outcome.notes.contains(.swipeStartMovedOffPicker))
    }

    /// 寄せ・逆走査のゆっくりしたドラッグ(`slowDrag`)も同じ: 木を渡せば輪の上の始点を脇へ
    func testSlowDragMovesItsStartOffTheWheel() async throws {
        let driver = FakeAppDriver(name: "android", log: CallLog(), snapshotElements: [tallPicker])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await executor.slowDrag(jump: -300, container: FTRect(x: 0, y: 100, width: 400, height: 700),
                                           screen: FTRect(x: 0, y: 0, width: 400, height: 800), vertical: true,
                                           avoidingPickerWheelsIn: tallPicker, phase: &phase)
        XCTAssertTrue(sent)
        let drag = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertEqual(drag.fromX, 310, "輪(100..220)の右の 220..400 の中央(始点 x=200 は輪の上)")
    }

    /// 指の幅に満たない隙間へはずらさない(ホイールの間 72px・48px は 500 未満)= blocked
    func testBlocksWhenNoFreeSpanIsWideEnough() {
        guard case .blocked = PickerSwipeStart.decide(path: up, vertical: true, aim: nil, elements: [page] + wheels, screen: screen,
                                                      minimumSpan: 500) else { return XCTFail("狭い隙間へずらした") }
        guard case .moved = PickerSwipeStart.decide(path: up, vertical: true, aim: nil, elements: [page] + wheels, screen: screen,
                                                    minimumSpan: 464) else { return XCTFail("足りる区間(768..1232)へずらさなかった") }
    }

    /// 狙った枠(寄せのドラッグの窓)の外へずらさない: 窓 0..850 なら 768..850 の中央
    func testKeepsTheMovedStartInsideTheAimedFrame() {
        guard case .moved(let path, _) = PickerSwipeStart.decide(path: up, vertical: true, aim: FTRect(x: 0, y: 501, width: 850, height: 2000),
                                                                  elements: [page] + wheels, screen: screen, minimumSpan: 0)
        else { return XCTFail("ずらしていない") }
        XCTAssertEqual(path.fromX, 809)
    }

    /// scrollFrame にホイール自身を名指した送りは、実行機を通してもずらさない(軌跡の region が狙いとして渡る)
    func testExecutorLeavesASwipeWhoseScrollFrameIsTheWheel() async throws {
        let named = ElementInfo(ref: 2, type: "pickerWheel", identifier: "wheel", label: nil, value: "1", placeholder: nil, enabled: true,
                                frame: FTRect(x: 100, y: 100, width: 120, height: 700), depth: 1, scrollable: true)
        let tree = [tallPicker[0], named]
        let driver = FakeAppDriver(name: "android", log: CallLog(), snapshotElements: [tree])
        var step = FlowStep(action: "scroll", direction: "down")
        step.scrollFrame = FlowLocator(id: "wheel")
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step)
        let sent = try XCTUnwrap(driver.swipePaths.first ?? nil, "\(outcome.status)")
        XCTAssertTrue(named.frame.containsClosed(x: sent.fromX, y: sent.fromY), "ホイールの中から払う: \(sent)")
        XCTAssertFalse(outcome.notes.contains(.swipeStartMovedOffPicker))
    }

    /// 寄せのドラッグは**撃つ直前の始点でも**輪を確かめる: 最初の始点 (200, 205) は輪の外だが、押せる要素(100..220)を避けて
    /// y が 236 へ下がると輪(225..425)の上に乗る = その高さで脇へずらし、注記を付ける(実測した y で組んだ形)
    func testSlowDragRechecksTheWheelAfterTheStartMovesDown() async throws {
        let button = ElementInfo(ref: 3, type: "button", identifier: nil, label: "B", value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: 100, width: 400, height: 120), depth: 2)
        let wheel = element(4, "pickerWheel", FTRect(x: 100, y: 225, width: 200, height: 200), scrollable: true)
        let tree = [tallPicker[0], button, wheel]
        let driver = FakeAppDriver(name: "android", log: CallLog(), snapshotElements: [tree])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await executor.slowDrag(jump: -300, container: tallPicker[0].frame, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                           vertical: true, avoidingPressablesIn: tree, phase: &phase)
        XCTAssertTrue(sent)
        let drag = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertEqual(drag.fromY, 236, "押せる要素を避けた高さ(前提の確かめ)")
        XCTAssertFalse(wheel.frame.containsClosed(x: drag.fromX, y: drag.fromY), "輪の上から撃った: \(drag)")
        XCTAssertTrue(executor.noteCodesThisStep.contains(.swipeStartMovedOffPicker))
    }

    /// ずらし直した先が押せる要素の上なら撃たない(ずらし直しは押せる要素を確かめていない = 押下に化ける)。
    /// 形は上と同じで、右の区間(300..400)の y=236 にボタンを置く(左の区間 0..60 は狭いので右へずらす)
    func testSlowDragDoesNotSendWhenTheRecheckedStartLandsOnAPressable() async throws {
        let button = ElementInfo(ref: 3, type: "button", identifier: nil, label: "B", value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: 100, width: 400, height: 120), depth: 2)
        let side = ElementInfo(ref: 5, type: "button", identifier: nil, label: "S", value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 300, y: 230, width: 100, height: 30), depth: 2)
        let wheel = element(4, "pickerWheel", FTRect(x: 60, y: 225, width: 240, height: 200), scrollable: true)
        let tree = [tallPicker[0], button, side, wheel]
        let driver = FakeAppDriver(name: "android", log: CallLog(), snapshotElements: [tree])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await executor.slowDrag(jump: -300, container: tallPicker[0].frame, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                           vertical: true, avoidingPressablesIn: tree, phase: &phase)
        XCTAssertFalse(sent, "ボタンの上から撃った: \(driver.dragCalls)")
        XCTAssertTrue(driver.dragCalls.isEmpty)
        XCTAssertFalse(executor.noteCodesThisStep.contains(.swipeStartMovedOffPicker), "撃っていない回に注記を残した")
    }

    /// 始点は**先に**横へずらしてから押せる要素を避ける: ずらした先(x=310)の始点の高さにボタンがあっても、縦に避けて撃てる
    /// (後でずらすだけだと、ずらした先のボタンの上になり撃たずに終わる)
    func testSlowDragShiftsFirstSoThePressableAvoidanceSeesTheMovedStart() async throws {
        let button = ElementInfo(ref: 3, type: "button", identifier: nil, label: "B", value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 230, y: 180, width: 170, height: 50), depth: 2)
        let tree = tallPicker + [button]
        let driver = FakeAppDriver(name: "android", log: CallLog(), snapshotElements: [tree])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await executor.slowDrag(jump: -300, container: tallPicker[0].frame, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                           vertical: true, avoidingPressablesIn: tree, phase: &phase)
        XCTAssertTrue(sent, "撃たずに終わった")
        let drag = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertEqual(drag.fromX, 310)
        XCTAssertFalse(button.frame.containsClosed(x: drag.fromX, y: drag.fromY), "ボタンの上から撃った: \(drag)")
    }

    /// 送れなかった(ドライバが投げた)ドラッグには注記を残さない
    func testSlowDragLeavesNoNoteWhenTheDragFails() async throws {
        let driver = FakeAppDriver(name: "android", log: CallLog(), snapshotElements: [tallPicker])
        driver.dragError = DriverError.badResponse(status: 500, body: "x")
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await executor.slowDrag(jump: -300, container: FTRect(x: 0, y: 100, width: 400, height: 700),
                                           screen: FTRect(x: 0, y: 0, width: 400, height: 800), vertical: true,
                                           avoidingPickerWheelsIn: tallPicker, phase: &phase)
        XCTAssertFalse(sent)
        XCTAssertFalse(executor.noteCodesThisStep.contains(.swipeStartMovedOffPicker))
    }

    /// 実行機を通す(偽ドライバの画面は 400x800 = 既定の上向きの始点は (200, 560)): path なしの払い(swipe)はブリッジ既定の軌跡で
    /// 確かめ、輪の上ならずらした座標つきで撃ち、注記を立てる
    func testExecutorSendsTheMovedPathAndNotesIt() async throws {
        let driver = FakeAppDriver(name: "android", log: CallLog(), snapshotElements: [smallPicker])
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "swipe", direction: "up"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        let sent = try XCTUnwrap(driver.swipePaths.last ?? nil, "path なしのまま撃った = 既定の始点(輪の上)")
        XCTAssertEqual(sent.fromX, 310, "ページ 0..400 のうち輪(100..220)の右の 220..400 の中央")
        XCTAssertEqual(sent.fromY, 560)
        XCTAssertTrue(outcome.notes.contains(.swipeStartMovedOffPicker))
    }

    /// iOS は見ない(path なしの払いの始点は XCUITest が決める)
    func testExecutorLeavesIOSSwipes() async throws {
        let driver = FakeAppDriver(name: "ios", log: CallLog(), snapshotElements: [smallPicker])
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(FlowStep(action: "swipe", direction: "up"))
        XCTAssertEqual(driver.swipePaths.count, 1)
        XCTAssertNil(driver.swipePaths[0] ?? nil)
        XCTAssertFalse(outcome.notes.contains(.swipeStartMovedOffPicker))
    }

    /// 縦いっぱいの輪(どの高さから払っても x=200 は輪の上)
    private var tallPicker: [ElementInfo] {
        [element(1, "scrollView", FTRect(x: 0, y: 100, width: 400, height: 700), scrollable: true),
         element(2, "pickerWheel", FTRect(x: 100, y: 100, width: 120, height: 700), scrollable: true)]
    }

    private var smallPicker: [ElementInfo] {
        [element(1, "scrollView", FTRect(x: 0, y: 100, width: 400, height: 700), scrollable: true),
         element(2, "pickerWheel", FTRect(x: 100, y: 400, width: 120, height: 300), scrollable: true)]
    }
}
