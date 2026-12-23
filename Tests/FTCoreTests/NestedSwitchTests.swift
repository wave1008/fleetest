// iOS の行の幅いっぱいのスイッチ(switch の中に switch が1つ)は、中のスイッチを押す(NestedSwitch と StepExecutor の配線)

import XCTest
@testable import FTCore

final class NestedSwitchTests: XCTestCase {

    private func el(_ ref: Int, _ type: String = "switch", id: String? = nil, value: String? = "0", enabled: Bool = true,
                    depth: Int = 1, _ frame: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: value, placeholder: nil, enabled: enabled,
                    frame: frame, depth: depth)
    }

    private let outerFrame = FTRect(x: 36, y: 621, width: 330, height: 28)
    /// 外側より上へ 1pt・右へ 2pt はみ出る(観測した形)
    private let innerFrame = FTRect(x: 305, y: 620, width: 63, height: 28)

    private var row: [ElementInfo] { [el(1, id: "sw_all_day", outerFrame), el(2, depth: 2, innerFrame)] }

    private func inner(_ elements: [ElementInfo], isAndroid: Bool = false) -> Int? {
        NestedSwitch.inner(of: elements[0], in: elements, isAndroid: isAndroid)?.ref
    }

    func testTheOnlySwitchInsideASwitchWithTheSameValueIsTheTarget() {
        XCTAssertEqual(inner(row), 2)
        XCTAssertEqual(inner([el(1, "toggle", outerFrame), el(9, "staticText", depth: 2, outerFrame),
                              el(2, depth: 3, innerFrame)]), 2)
    }

    func testOtherShapesKeepTheNamedElement() {
        let outer = row[0]
        XCTAssertNil(inner(row, isAndroid: true))
        XCTAssertNil(inner([outer]), "中にスイッチが無い")
        XCTAssertNil(inner([outer, el(2, depth: 2, innerFrame), el(3, depth: 2, innerFrame)]), "2つ")
        XCTAssertNil(inner([outer, el(2, depth: 1, innerFrame)]), "兄弟は中ではない")
        XCTAssertNil(inner([outer, el(2, value: "1", depth: 2, innerFrame)]), "値が違う")
        XCTAssertNil(inner([el(1, value: nil, outerFrame), el(2, value: nil, depth: 2, innerFrame)]), "値が無い")
        XCTAssertNil(inner([outer, el(2, enabled: false, depth: 2, innerFrame)]))
        XCTAssertNil(inner([el(1, enabled: false, outerFrame), row[1]]))
        XCTAssertNil(inner([el(1, "cell", outerFrame), row[1]]), "外側がスイッチでない")
        XCTAssertNil(inner([outer, el(2, depth: 2, FTRect(x: 305, y: 700, width: 63, height: 28))]), "中心が外側の外")
        XCTAssertNil(inner([outer, el(2, depth: 2, FTRect(x: 305, y: 620, width: 0, height: 28))]))
    }

    private func execute(_ step: FlowStep, isAndroid: Bool = false) async -> (StepOutcome, CallLog) {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [row])
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: isAndroid, tunables: RunTunables())
        return (await executor.execute(step), log)
    }

    func testTapAimsAtTheInnerSwitch() async {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "sw_all_day"))
        let (outcome, log) = await execute(step)
        XCTAssertTrue(log.entries.contains("primary.tap(ref:2)"), "\(log.entries)")
        XCTAssertFalse(log.entries.contains("primary.tap(ref:1)"), "\(log.entries)")
        XCTAssertTrue(outcome.driverFallback?.contains("touched the switch control inside") == true,
                      "\(outcome.driverFallback ?? "nil")")
        let (_, androidLog) = await execute(step, isAndroid: true)
        XCTAssertTrue(androidLog.entries.contains("primary.tap(ref:1)"), "\(androidLog.entries)")
    }

    /// 押した先が別の view だった疑いは、名指した行の手に控える(次の検証の失敗文が使う)
    func testACoverOverTheInnerSwitchIsKeptForTheNamedRow() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [row])
        driver.hitAreaMissAnswer = TapHitAreaMiss(x: 336, y: 634, receiver: "Banner")
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables())
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "sw_all_day")))
        XCTAssertEqual(executor.lastInteraction?.target.ref, 1)
        XCTAssertEqual(executor.lastInteraction?.coverSuspect, "another view (Banner)")
    }

    func testLongPressAimsAtTheInnerSwitch() async {
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "sw_all_day"))
        step.duration = 1
        let (outcome, log) = await execute(step)
        XCTAssertTrue(log.entries.contains { $0.hasPrefix("primary.press(ref:2") }, "\(log.entries)")
        XCTAssertTrue(outcome.driverFallback?.contains("touched the switch control inside") == true,
                      "\(outcome.driverFallback ?? "nil")")
    }

    func testDoubleTapAndHoldAimAtTheInnerSwitch() async {
        for action in ["doubleTap", "holdStart"] {
            for (isAndroid, x) in [(false, 336.5), (true, 201.0)] {
                let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [row])
                let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: isAndroid, tunables: RunTunables())
                let outcome = await executor.execute(FlowStep(action: action, locator: FlowLocator(id: "sw_all_day")))
                XCTAssertEqual(action == "doubleTap" ? driver.lastDoubleTap?.x : driver.lastHold?.x, x, "\(action) android=\(isAndroid)")
                XCTAssertEqual(outcome.driverFallback?.contains("touched the switch control inside") == true, !isAndroid,
                               "\(action): \(outcome.driverFallback ?? "nil")")
            }
        }
    }
}
