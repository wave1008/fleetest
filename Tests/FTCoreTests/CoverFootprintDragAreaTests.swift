// 横向きの半分のシートの裏の行を探すとき、見切れの寄せ・覆いを外す送りのドラッグを覆いの行ではなく
// 覆いが属する面(シート)の枠の外から撃つ。観測値は E2EY-Flutter の A9(Pixel 10 Pro 横・容器 0,492 2856x788・シート 0,886 2856x394)。
import XCTest
@testable import FTCore

final class CoverFootprintDragAreaTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 2856, height: 1280)
    private let container = FTRect(x: 0, y: 492, width: 2856, height: 788)

    private func el(_ ref: Int, _ depth: Int, _ id: String, _ f: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: "view", identifier: id, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: f, depth: depth)
    }

    private var tree: [ElementInfo] {
        [el(1, 0, "root", screen),
         el(2, 1, "list_main", container),
         el(3, 2, "row_main_12", FTRect(x: 0, y: 1277, width: 2856, height: 3)),
         el(4, 1, "sheet", FTRect(x: 0, y: 886, width: 2856, height: 394)),
         el(5, 2, "list_queue", FTRect(x: 0, y: 1000, width: 2856, height: 280)),
         el(6, 3, "queue_row_03", FTRect(x: 0, y: 1188, width: 2856, height: 92))]
    }

    func testFootprintIsTheSheetNotTheRow() {
        let row = tree[5]
        let f = TapTargetGeometry.coverFootprint(of: row, in: tree, excluding: container, screen: screen)
        XCTAssertEqual(f, FTRect(x: 0, y: 886, width: 2856, height: 394))
    }

    func testFootprintFallsBackToTheCoverItselfWithoutAnAcceptableAncestor() {
        let row = tree[5]
        let f = TapTargetGeometry.coverFootprint(of: row, in: [row], excluding: container, screen: screen)
        XCTAssertEqual(f, row.frame)
        // 覆い自身も容器を収める(候補が空)= 覆いの枠のまま(容器や画面へ倒さない)
        let wide = el(7, 1, "scrim", FTRect(x: 0, y: 400, width: 2856, height: 880))
        XCTAssertEqual(TapTargetGeometry.coverFootprint(of: wide, in: [wide], excluding: container, screen: screen), wide.frame)
    }

    func testDragAreaStaysAboveTheSheetEvenWhenItsTopIsAtTheContainersMiddle() {
        let f = TapTargetGeometry.coverFootprint(of: tree[5], in: tree, excluding: container, screen: screen)
        guard let area = TapTargetGeometry.uncoverDragArea(container: container, cover: f) else { return XCTFail("nil") }
        XCTAssertLessThanOrEqual(area.y + area.height, 886, "指を当てる帯がシートの枠の中に入っている")
    }

    func testNoDragAreaWhenTheSheetLeavesNoRoom() {
        let tall = FTRect(x: 0, y: 560, width: 2856, height: 720)
        XCTAssertNil(TapTargetGeometry.uncoverDragArea(container: container, cover: tall))
    }

    /// 向きの案内に「maxSwipes を増やせ」を出さない(探索は見つかったで止まっており、増やしても同じ)
    func testSameDirectionAdviceDoesNotAskForMoreMaxSwipes() {
        let text = StepExecutor.uncoverRemedy(
            cover: "#queue_row_03", step: FlowStep(action: "tap", direction: "up"),
            placement: (FTRect(x: 0, y: 1277, width: 2856, height: 3), FTRect(x: 0, y: 886, width: 2856, height: 394), screen))
        XCTAssertFalse(text.contains("maxSwipes"), text)
    }
}
