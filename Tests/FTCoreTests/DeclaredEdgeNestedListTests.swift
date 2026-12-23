// 端と申告した外側の容器の内側に、同じ列でその向きへ送れる一覧があれば端と言わない(11/4 の探索 = 12周目の所見 ⑧: 横向きで
// バーが戻った後、指の点を含む外側の ScrollView は [forward] だけだが、内側の一覧は backward を持つ)。

import XCTest
@testable import FTCore

final class DeclaredEdgeNestedListTests: XCTestCase {
    private func el(_ ref: Int, _ type: String, depth: Int, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                    id: String? = nil, actions: [String]? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: w, height: h), depth: depth,
                    scrollable: actions != nil ? true : nil, scrollActions: actions)
    }

    /// 観測した形: 外側 ScrollView (0,0 2856x1280) [forward]・内側 list_hiding (156,654 2700x554) [backward,forward]・行が縦に積む
    private func tree(innerActions: [String]?) -> SnapshotResponse {
        var elements = [el(1, "scrollView", depth: 1, 0, 0, 2856, 1280, actions: ["forward"]),
                        el(2, "other", depth: 2, 156, 486, 2700, 168, id: "bar_top_hiding"),
                        el(3, "recyclerView", depth: 2, 156, 654, 2700, 554, id: "list_hiding", actions: innerActions)]
        for i in 0..<4 {
            elements.append(el(10 + i, "clickable", depth: 3, 156, 654 + Double(i) * 140, 2700, 140, id: "row_h_0\(i + 2)"))
        }
        // 一覧の上に浮かぶ FAB(一覧の兄弟・枠は一覧の中)。枠の中の全要素で並びを見ると列が揃わず軸が決まらなかった
        elements.append(el(30, "button", depth: 2, 2640, 824, 168, 168, id: "fab_hiding"))
        return SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 2856, height: 1280),
                                elements: elements, truncatedCount: 0)
    }

    private let step = FlowStep(action: "scrollToTop")

    func testNestedListThatCanMoveUpMeansNotAtEdge() {
        XCTAssertFalse(DeclaredScrollEdge.declaredAtEdge(step: step, in: tree(innerActions: ["backward", "forward"]), finger: .down),
                       "内側の一覧がまだ上へ送れるのに、外側の申告だけで上端と確定した")
    }

    func testWithoutAMovableNestedListTheOuterDeclarationStillDecides() {
        XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: step, in: tree(innerActions: ["forward"]), finger: .down))
        XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: step, in: tree(innerActions: nil), finger: .down),
                      "申告の無い内側を「送れる」の根拠にした")
    }

    /// 横向きの E2EY-Flutter の形: 画面の中央は外側だけ(末尾に着いた)・中の一覧は下の方に2行だけ = 軸が決まらず、汎用の forward だけ
    private func unknownAxisTree(innerActions: [String], innerType: String = "scrollView") -> SnapshotResponse {
        let elements = [el(1, "scrollView", depth: 1, 0, 552, 2856, 728, actions: ["backward"]),
                        el(2, innerType, depth: 2, 0, 864, 2856, 416, actions: innerActions),
                        el(3, "other", depth: 3, 0, 864, 2856, 200),
                        el(4, "other", depth: 3, 0, 1064, 2856, 200)]
        return SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 2856, height: 1280),
                                elements: elements, truncatedCount: 0)
    }

    func testUnknownAxisForwardListBelowCentreMeansNotAtBottom() {
        XCTAssertFalse(DeclaredScrollEdge.declaredAtEdge(step: FlowStep(action: "scrollToBottom"),
                                                         in: unknownAxisTree(innerActions: ["forward"]), finger: .up))
    }

    /// 頁が1つだけ見えるページャは、縦の一覧の末尾で「まだ送れる」に数えない(中を縦に払うと項目を押しうる)
    func testASinglePagePagerDoesNotOverrideTheDeclaration() {
        let elements = [el(1, "scrollView", depth: 1, 0, 0, 1080, 2400, actions: ["backward"]),
                        el(2, "other", depth: 2, 0, 1500, 1080, 720, actions: ["forward"]),
                        el(3, "other", depth: 3, 0, 1500, 1080, 720)]
        let tree = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 1080, height: 2400),
                                    elements: elements, truncatedCount: 0)
        XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: FlowStep(action: "scrollToBottom"), in: tree, finger: .up))
    }

    /// 実物の形: 一覧の後ろに並ぶタブは行より浅く、深さだけなら一覧の子に見える(枠は一覧の外)
    func testTabsListedAfterTheRowsAreNotTheRows() {
        let elements = [el(6, "scrollView", depth: 10, 0, 552, 2856, 728, actions: ["backward"]),
                        el(7, "other", depth: 12, 0, 864, 2856, 416, actions: ["forward"]),
                        el(8, "button", depth: 17, 0, 864, 2856, 18), el(9, "button", depth: 17, 0, 882, 2856, 168),
                        el(10, "button", depth: 17, 0, 1050, 2856, 168), el(11, "button", depth: 17, 0, 1218, 2856, 62),
                        el(12, "button", depth: 13, 156, 720, 900, 144), el(13, "button", depth: 13, 1056, 720, 900, 144),
                        el(14, "button", depth: 13, 1956, 720, 900, 144), el(15, "button", depth: 13, 1271, 552, 314, 66)]
        let tree = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 2856, height: 1280),
                                    elements: elements, truncatedCount: 0)
        XCTAssertFalse(DeclaredScrollEdge.declaredAtEdge(step: FlowStep(action: "scrollToBottom"), in: tree, finger: .up))
    }

    /// 低い行が1つだけ見える一覧(行が容器を満たさない)は端と言わない
    func testAListShowingOneShortRowMeansNotAtBottom() {
        var tree = unknownAxisTree(innerActions: ["forward"])
        tree = SnapshotResponse(sessionBundleID: "app", screen: tree.screen, elements: Array(tree.elements.dropLast()), truncatedCount: 0)
        XCTAssertFalse(DeclaredScrollEdge.declaredAtEdge(step: FlowStep(action: "scrollToBottom"), in: tree, finger: .up))
    }

    func testUnknownAxisListDoesNotOverrideTheDeclaration() {
        let bottom = FlowStep(action: "scrollToBottom")
        XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: bottom, in: unknownAxisTree(innerActions: ["backward"]), finger: .up),
                      "内側も末尾なら端")
        XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: bottom, in: unknownAxisTree(innerActions: ["forward"], innerType: "pickerWheel"),
                                                        finger: .up), "ピッカーは数えない")
        XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: bottom, in: unknownAxisTree(innerActions: ["down", "forward"], innerType: "pickerWheel"),
                                                        finger: .up), "縦と名乗るピッカーも数えない(払うと日付が変わる)")
        XCTAssertFalse(DeclaredScrollEdge.declaredAtEdge(step: bottom, in: unknownAxisTree(innerActions: ["down", "forward"]),
                                                         finger: .up), "同じ申告の一覧は数える")
        XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: bottom, in: unknownAxisTree(innerActions: ["forward", "right"]),
                                                        finger: .up), "横と申告する内側は数えない")
        let top = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 2856, height: 1280),
                                   elements: [el(1, "scrollView", depth: 1, 0, 0, 2856, 1280, actions: ["forward"]),
                                              el(2, "scrollView", depth: 2, 0, 864, 2856, 416, actions: ["backward"])],
                                   truncatedCount: 0)
        XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: step, in: top, finger: .down), "先頭側は例外にしない")
    }
}
