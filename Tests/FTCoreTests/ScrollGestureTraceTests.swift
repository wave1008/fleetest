// 素の送り(scroll* / scrollToEdge)・探索の払いの記録に、払いごとの経路・容器・既定の払いの座標・飛び越しの材料・
// rotateTo の整定が載ることを固定する(測る口。判定には使わない)

import XCTest
@testable import FTCore

final class ScrollGestureTraceTests: XCTestCase {
    private func row(_ ref: Int, _ id: String, y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "cell", identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 400, height: 60), depth: 1)
    }

    private func lines(_ outcome: StepOutcome, stage: StepTraceStage) -> [String] {
        guard let entry = outcome.trace.last(where: { $0.stage == stage.rawValue }) else { return [] }
        return entry.facts.sorted { $0.key < $1.key }.map(\.value)
    }

    func testPlainScrollTracesTheBridgeDefaultSwipeWithSpanAndCoordinatesOnAndroid() async {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [
            [row(1, "row_00", y: 100), row(2, "row_01", y: 200)],
            [row(1, "row_00", y: -100), row(2, "row_01", y: 0)],
        ])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)
        let outcome = await executor.execute(FlowStep(action: "scroll", direction: "up", maxSwipes: 1))
        let gestures = lines(outcome, stage: .scrollGestures)
        XCTAssertTrue(gestures.contains { $0.hasPrefix("read s0 ") }, "\(gestures)")
        let swipe = gestures.first { $0.hasPrefix("swipe-up bridge-default") }
        XCTAssertNotNil(swipe, "\(gestures)")
        // 画面 400x800・縦の既定 0.4 → 中心 x=200・y 560 → 240
        XCTAssertTrue(swipe?.contains(" screen=0,0 400x800 span=0.4 ~200,560>200,240") == true, "\(gestures)")
        XCTAssertTrue(gestures.contains { $0.hasPrefix("read s1 ") }, "\(gestures)")
    }

    func testSearchGestureWithAFrameTracesLengthAndTheContainerItSwipedIn() {
        let region = FTRect(x: 0, y: 100, width: 400, height: 300)
        let facts = ScrollSearchEvidence.pathFacts(FTSwipePath(fromX: 200, fromY: 350, toX: 200, toY: 150, region: region))
        XCTAssertEqual(facts, " len=200 in=0,100 400x300")
        XCTAssertEqual(ScrollSearchEvidence.pathFacts(FTSwipePath(fromX: 10, fromY: 20, toX: 90, toY: 25)), " len=80")
    }

    func testDefaultSwipeFactsFollowTheBridgeFormulaAndTheEdgeStroke() {
        let screen = FTRect(x: 0, y: 0, width: 1000, height: 2000)
        XCTAssertEqual(ScrollSearchEvidence.androidDefaultSpan(direction: .up), 0.4)
        XCTAssertEqual(ScrollSearchEvidence.androidDefaultSpan(direction: .left), 0.6)
        // AndroidRunner の handleSwipe: left は x 0.5+half → 0.5-half(half = span / 2)
        let left = ScrollSearchEvidence.androidDefaultPath(direction: .left, screen: screen, span: 0.6)
        XCTAssertEqual([left.fromX, left.fromY, left.toX, left.toY].map { $0.rounded() }, [800, 1000, 200, 1000])
        let down = ScrollSearchEvidence.androidDefaultPath(direction: .down, screen: screen, span: 0.4)
        XCTAssertEqual([down.fromX, down.fromY, down.toX, down.toY].map { $0.rounded() }, [500, 600, 500, 1400])
        // span は 0.05〜0.9 に丸める
        let wide = ScrollSearchEvidence.androidDefaultPath(direction: .up, screen: screen, span: 5)
        XCTAssertEqual(wide.fromY, 1900, accuracy: 0.001)
        XCTAssertEqual(ScrollSearchEvidence.defaultSwipeFacts(direction: .up, screen: nil, isAndroid: true, edge: false), "")
        XCTAssertEqual(ScrollSearchEvidence.defaultSwipeFacts(direction: .up, screen: screen, isAndroid: false, edge: false),
                       " screen=0,0 1000x2000")
        XCTAssertTrue(ScrollSearchEvidence.defaultSwipeFacts(direction: .up, screen: screen, isAndroid: true, edge: false)
            .hasSuffix(" span=0.4 ~500,1400>500,600"))
        XCTAssertTrue(ScrollSearchEvidence.defaultSwipeFacts(direction: .up, screen: screen, isAndroid: true, edge: true)
            .contains(" edge-stroke ~"))
    }

    func testMovedRootSeparatesAxisMotionFromDisplayChange() {
        func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: elements, truncatedCount: 0)
        }
        func el(_ id: String, x: Double = 0, y: Double) -> ElementInfo {
            ElementInfo(ref: 1, type: "cell", identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: y, width: 100, height: 50), depth: 1)
        }
        let before = snap([el("a", y: 100), el("b", y: 200)])
        XCTAssertEqual(ScrollSearchEvidence.movedRoot(before: before, after: snap([el("a", y: 50), el("b", y: 150)]), vertical: true),
                       "axis moved=2 other=0 common=2")
        XCTAssertEqual(ScrollSearchEvidence.movedRoot(before: before, after: snap([el("a", x: 80, y: 100), el("b", y: 200)]), vertical: true),
                       "other-axis moved=0 other=1 common=2")
        // 共通の要素は動かず、要素が増えただけ(押した表示の変化)
        XCTAssertEqual(ScrollSearchEvidence.movedRoot(before: before, after: snap([el("a", y: 100), el("b", y: 200), el("c", y: 300)]), vertical: true),
                       "display-change moved=0 other=0 common=2")
    }

    func testSkipFactsCountIdentifiersOfBothReads() {
        func snap(_ ids: [String]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: ids.enumerated().map { index, id in
                                 ElementInfo(ref: index, type: "cell", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                                             frame: FTRect(x: 0, y: Double(index) * 50, width: 100, height: 50), depth: 1)
                             }, truncatedCount: 0)
        }
        XCTAssertEqual(ScrollSearchEvidence.skipFacts(label: "r3", before: snap(["a", "b", "c"]), after: snap(["c", "d"]), by: "replaced"),
                       "skip r3 ids before=3 after=2 common=1 by=replaced")
    }

    func testSearchEndCarriesTheDirectionAndWhatMovedTheContent() async {
        var list = ElementInfo(ref: 100, type: "other", identifier: "list", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 0, width: 400, height: 800), depth: 0)
        list.scrollable = true
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [list, row(1, "row_01", y: 100), row(2, "row_02", y: 200)],
            [list, row(1, "row_01", y: 100), row(2, "row_02", y: 200)],
            [list, row(1, "row_01", y: -300), row(2, "row_02", y: -200), row(3, "row_target", y: 300)],
        ])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_target"),
                                                      direction: "up", maxSwipes: 3, occlusionGuard: false))
        let end = outcome.trace.last { $0.stage == StepTraceStage.scrollSearchEnd.rawValue }
        XCTAssertEqual(end?.facts["direction"], "up", "\(outcome.trace)")
        XCTAssertTrue(end?.facts["contentMovedRoot"]?.contains(" axis moved=") == true, "\(outcome.trace)")
    }

    func testRotateToTracesWhatCameBackAndTheNextStepTracesTheElapsedTime() async {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[row(1, "row_00", y: 100)]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let rotated = await executor.execute(FlowStep(action: "rotateTo", direction: "landscape"))
        let settled = rotated.trace.last { $0.stage == StepTraceStage.rotateSettled.rawValue }
        XCTAssertEqual(settled?.facts["orientation"], "landscape", "\(rotated.trace)")
        XCTAssertEqual(settled?.facts["matched"], "true", "\(rotated.trace)")
        XCTAssertEqual(settled?.facts["requests"], "1", "\(rotated.trace)")
        XCTAssertNotNil(Int(settled?.facts["reads"] ?? ""), "\(rotated.trace)")
        for key in ["rotateMs", "verifyMs", "settleMs", "totalMs"] { XCTAssertNotNil(settled?.facts[key], "\(key) \(rotated.trace)") }
        let next = await executor.execute(FlowStep(action: "swipe", direction: "up"))
        let after = next.trace.last { $0.stage == StepTraceStage.afterRotate.rawValue }
        XCTAssertNotNil(Int(after?.facts["sinceRotateMs"] ?? ""), "\(next.trace)")
        XCTAssertEqual(after?.facts["orientation"], "landscape")
        // 控えは使って捨てる: その次のステップには付かない
        let third = await executor.execute(FlowStep(action: "swipe", direction: "up"))
        XCTAssertNil(third.trace.first { $0.stage == StepTraceStage.afterRotate.rawValue }, "\(third.trace)")
    }
}
