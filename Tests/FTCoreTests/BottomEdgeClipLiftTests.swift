// iOS: 容器の下端で見切れた要素は、撃つ前に全体が見えるまで上へ送る(中心が描かれていない所に落ちて焦点が立たない)。
// 木は E2EX-CMP「入力の種類」の実物の枠(`#field_bottom` だけ高さ 46・他の欄は 64)

import XCTest
@testable import FTCore

final class BottomEdgeClipLiftTests: XCTestCase {

    private func field(_ ref: Int, _ id: String, y: Double, h: Double = 64) -> ElementInfo {
        ElementInfo(ref: ref, type: "textView", identifier: id, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 16, y: y, width: 370, height: h), depth: 2)
    }

    private var tree: [ElementInfo] {
        [ElementInfo(ref: 1, type: "scrollView", identifier: nil, label: nil, value: nil, placeholder: nil,
                     enabled: true, frame: FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
         field(2, "field_number", y: 322), field(3, "field_password", y: 398), field(4, "field_first", y: 598),
         field(5, "field_second", y: 675), field(6, "field_auto", y: 751), field(7, "field_bottom", y: 827, h: 46)]
    }

    func testFieldCutOffAtTheBottomEdgeIsLifted() throws {
        let bottom = tree.first { $0.identifier == "field_bottom" }!
        let jump = try XCTUnwrap(TapTargetGeometry.bottomEdgeClipLift(bottom, in: tree))
        XCTAssertGreaterThanOrEqual(jump, 64 - 46, "欠けた高さ以上は送る")
    }

    func testFullyDrawnFieldIsNotLifted() {
        let auto = tree.first { $0.identifier == "field_auto" }!
        XCTAssertNil(TapTargetGeometry.bottomEdgeClipLift(auto, in: tree))
    }
}

/// Android も下端で見切れた行は撃つ前に送る: 細い帯(DR-231 の床)なら続く exist が「無い」と読み、床以上でも見えている部分の
/// 中心が容器の送られない余白に落ちて何も押さなかった(OI-502・DR-231 の追補)。見切れていない行は送らない
final class AndroidSliverEdgeLiftTests: XCTestCase {
    private func row(_ ref: Int, _ id: String, y: Double, h: Double = 168) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: id, label: id, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 48, y: y, width: 1184, height: h), depth: 2)
    }

    private func tree(lastRowHeight: Double) -> [ElementInfo] {
        [ElementInfo(ref: 1, type: "scrollView", identifier: "list_rows", label: nil, value: nil, placeholder: nil,
                     enabled: true, frame: FTRect(x: 48, y: 745, width: 1184, height: 1561), depth: 1, scrollable: true),
         row(2, "row_19", y: 1930), row(3, "row_20", y: 2104),
         row(4, "row_21", y: 2306 - lastRowHeight, h: lastRowHeight)]
    }

    private func run(lastRowHeight: Double) async -> FakeAppDriver {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree(lastRowHeight: lastRowHeight)])
        _ = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(defaultTimeout: 0.2))
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_21")))
        return driver
    }

    /// 床は `minimumVisibleTapExtent`(8)× 偽ドライバの pointScale(1)
    func testSliverAtTheBottomEdgeIsLiftedOnAndroid() async {
        let driver = await run(lastRowHeight: TapTargetGeometry.minimumVisibleTapExtent / 2)
        XCTAssertFalse(driver.dragCalls.isEmpty, "床より細い帯で止まった行を送らなかった")
    }

    func testPartlyVisibleRowIsLiftedOnAndroid() async {
        let driver = await run(lastRowHeight: TapTargetGeometry.minimumVisibleTapExtent * 4)
        XCTAssertFalse(driver.dragCalls.isEmpty, "床以上の見切れた行を送らずに見えている部分を押した")
    }

    /// 送った後の木でまだ見切れていれば(動いた = 高さが伸びたが縁に付いたまま)もう1回送る。Android でも送った後の再判定に
    /// 下端の見切れを数える(数えないと1回目の後に見切れたまま撃つ)。送る前の撮影の回数は1回目の実行で数えて合わせる
    func testRowStillClippedAfterTheFirstLiftIsLiftedAgainOnAndroid() async {
        let probe = await run(lastRowHeight: 32)
        let log = probe.log.entries
        guard let firstDrag = log.firstIndex(where: { $0.contains("drag") }) else { return XCTFail("前提: 1回目の送りが無い: \(log)") }
        let before = log[..<firstDrag].filter { $0.hasSuffix(".snapshot") }.count
        let driver = FakeAppDriver(name: "primary", log: CallLog(),
                                   snapshotElements: Array(repeating: tree(lastRowHeight: 32), count: before)
                                       + [tree(lastRowHeight: 100), tree(lastRowHeight: 168)])
        _ = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(defaultTimeout: 0.2))
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_21")))
        XCTAssertEqual(driver.dragCalls.count, 2, "送った後もまだ見切れた行をもう1回送らなかった: \(driver.log.entries)")
    }

    func testFullyDrawnRowIsNotLiftedOnAndroid() async {
        let driver = await run(lastRowHeight: 168)
        XCTAssertTrue(driver.dragCalls.isEmpty, "見切れていない行まで送った: \(driver.dragCalls)")
    }
}
