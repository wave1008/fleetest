// 焦点を立てる操作(type / clearInput)の前に、欄の中心が容器の下端の外なら、容器を送って中へ入れる
// (中心を叩くと容器の外 = キーボード等に当たり焦点が立たない)。枠は E2EX-RN・横向き・キーボード表示中の実測
// (容器 (16,228.3 842x157.7) = 下端 386・下端の欄 (16,368 842x56) = 中心 396)

import XCTest
@testable import FTCore

final class BottomEdgeCentreLiftTests: XCTestCase {

    private let container = FTRect(x: 16, y: 228.3, width: 842, height: 157.7)

    private func field(_ ref: Int, _ id: String, y: Double, height: Double = 56) -> ElementInfo {
        ElementInfo(ref: ref, type: "textField", identifier: id, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 16, y: y, width: 842, height: height), depth: 2)
    }

    private func form(bottomY: Double, declared: Bool = true) -> [ElementInfo] {
        [ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil,
                     enabled: true, frame: container, depth: 1, scrollable: declared ? true : nil),
         field(2, "field_second", y: bottomY - 128), field(3, "field_auto", y: bottomY - 64),
         field(4, "field_bottom", y: bottomY)]
    }

    private func run(_ action: String, _ trees: [[ElementInfo]]) async -> (StepOutcome, FakeAppDriver, CallLog) {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: trees)
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: action, locator: FlowLocator(id: "field_bottom"),
                                                      text: action == "type" ? "4" : nil))
        return (outcome, primary, log)
    }

    func testCentreBelowTheContainerBottomIsLifted() throws {
        let jump = try XCTUnwrap(TapTargetGeometry.bottomEdgeCentreLift(field(4, "a", y: 368), container: container))
        XCTAssertGreaterThanOrEqual(jump, 368 + 56 - 386, "下端を越えた分以上は上へ送る(正)")
    }

    func testCentreInsideWhollyOutsideOrTallerThanTheContainerIsNotLifted() {
        XCTAssertNil(TapTargetGeometry.bottomEdgeCentreLift(field(4, "a", y: 350), container: container), "中心は中")
        XCTAssertNil(TapTargetGeometry.bottomEdgeCentreLift(field(4, "b", y: 390), container: container), "出きっている")
        XCTAssertNil(TapTargetGeometry.bottomEdgeCentreLift(field(4, "c", y: 380, height: 300), container: container), "収まらない")
        XCTAssertNil(TapTargetGeometry.bottomEdgeCentreLift(field(4, "d", y: 200), container: container), "上端側")
    }

    func testTypeSendsTheContainerBeforeTappingAFieldBelowTheBottomEdge() async throws {
        let (outcome, primary, log) = await run("type", [form(bottomY: 368), form(bottomY: 314)])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertGreaterThan(primary.dragCalls.count, 0, "下端の外を叩いた: \(log.entries)")
        XCTAssertTrue((outcome.driverFallback ?? "").contains("bottom edge of its scroll container"), outcome.driverFallback ?? "")
        let typeIndex = try XCTUnwrap(log.entries.firstIndex { $0.hasPrefix("primary.type(") }, "\(log.entries)")
        XCTAssertFalse(log.entries[typeIndex...].contains { $0.contains("drag") }, "送りは打つ前")
    }

    /// 指を置けるのは欄と欄の 8pt の隙間だけ(すぐ上の候補が領域の端にちょうど乗る)。端数で置き場を失わない
    func testDragStartsInTheGapBetweenTheFields() throws {
        for shift in [0.0, 0.1, 0.3, 0.7] {
            let tree = form(bottomY: 368 + shift)
            let area = try XCTUnwrap(TapTargetGeometry.uncoverDragArea(
                container: container, cover: FTRect(x: 16, y: 368 + shift, width: 842, height: 18 - shift)))
            let start = TapTargetGeometry.dragStartAvoidingTextInputs(fromY: 347, x: 437, distance: 54, fingerUp: true,
                                                                      area: area, elements: tree)
            XCTAssertEqual(try XCTUnwrap(start), 364 + shift, accuracy: 0.05)
        }
    }

    func testClearInputSendsTheContainerToo() async {
        let (_, primary, log) = await run("clearInput", [form(bottomY: 368), form(bottomY: 314)])
        XCTAssertGreaterThan(primary.dragCalls.count, 0, "\(log.entries)")
    }

    func testTypeDoesNotSendWhenTheCentreIsInsideOrTheContainerIsOnlyInferred() async {
        for tree in [form(bottomY: 314), form(bottomY: 368, declared: false)] {
            let (_, primary, log) = await run("type", [tree])
            XCTAssertEqual(primary.dragCalls.count, 0, "\(log.entries)")
        }
    }
}
