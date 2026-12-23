// 探索の入口の2つの判定: 払う前の断り(id を素のラベルで書いた)と scrollFrame の行 → 容器の切り替え

import XCTest
@testable import FTCore

final class ScrollSearchPreflightTests: XCTestCase {

    private func el(_ ref: Int, id: String?, label: String? = nil, x: Double = 0, y: Double, w: Double = 400, h: Double,
                    depth: Int = 1, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: "other", identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: w, height: h), depth: depth, scrollable: scrollable)
    }

    func testRefusalFiresForAPlainLabelEqualToAnOnScreenId() {
        let elements = [el(1, id: "nav_search", label: "Search", y: 0, h: 50)]
        let text = LocatorResolver.idWrittenAsLabelRefusal(for: FlowLocator(label: "nav_search"), fallbacks: nil, in: elements)
        XCTAssertTrue(text?.hasPrefix("\"nav_search\" is read as a label; an element with that id is on screen — write #nav_search") == true, text ?? "nil")
        XCTAssertTrue(text?.contains("nothing was scrolled") == true, text ?? "nil")
    }

    func testRefusalStaysSilentOutsideThatShape() {
        let elements = [el(1, id: "nav_search", label: "Search", y: 0, h: 50)]
        // # で書いた・部分一致・型付き・||・ラベルが実在・id が画面に無い
        XCTAssertNil(LocatorResolver.idWrittenAsLabelRefusal(for: FlowLocator(id: "nav_search"), fallbacks: nil, in: elements))
        XCTAssertNil(LocatorResolver.idWrittenAsLabelRefusal(for: FlowLocator(label: "nav_search", labelMatch: .contains), fallbacks: nil, in: elements))
        XCTAssertNil(LocatorResolver.idWrittenAsLabelRefusal(for: FlowLocator(label: "nav_search", type: "other"), fallbacks: nil, in: elements))
        XCTAssertNil(LocatorResolver.idWrittenAsLabelRefusal(for: FlowLocator(label: "nav_search"),
                                                             fallbacks: [FlowLocator(label: "x")], in: elements))
        XCTAssertNil(LocatorResolver.idWrittenAsLabelRefusal(for: FlowLocator(label: "nav_search"), fallbacks: nil,
                                                             in: elements + [el(2, id: nil, label: "nav_search", y: 60, h: 50)]))
        XCTAssertNil(LocatorResolver.idWrittenAsLabelRefusal(for: FlowLocator(label: "nav_other"), fallbacks: nil, in: elements))
    }

    func testRefusalIsTheSearchResultMessage() {
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 0)
        result.immediateRefusal = "refused"
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(label: "x"))
        XCTAssertEqual(StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8), "refused")
    }

    // MARK: scrollFrame の行 → 容器

    func testRowInsideAContainerGivesWayToTheNearestScrollableAncestor() {
        let elements = [el(1, id: nil, y: 300, h: 500, depth: 1, scrollable: true),
                        el(2, id: "nav_pager", y: 310, h: 60, depth: 2)]
        XCTAssertEqual(ScrollFrameResolution.enclosingScrollable(of: elements[1], in: elements, vertical: true)?.ref, 1)
        // 祖先でない小さな容器も行を収めるときも、木の祖先を選ぶ(最小を選ぶのは祖先が無いときだけ)
        let withOverlay = [el(1, id: nil, y: 300, h: 500, depth: 1, scrollable: true),
                           el(2, id: "nav_pager", y: 310, h: 60, depth: 2),
                           el(3, id: "overlay", y: 305, h: 100, depth: 1, scrollable: true)]
        XCTAssertEqual(ScrollFrameResolution.enclosingScrollable(of: withOverlay[1], in: withOverlay, vertical: true)?.ref, 1)
    }

    /// 申告の無い横の列(CMP iOS のタブ列)が縦の一覧の中にある形: 横に探すなら列のまま(縦の一覧へ切り替えない)。縦なら切り替える
    func testHorizontalRowInsideAVerticalListIsKeptWhenSearchingSideways() {
        let elements = [el(1, id: nil, y: 0, w: 402, h: 800, depth: 1, scrollable: true),
                        el(2, id: "stab_row", y: 198, w: 402, h: 48, depth: 2)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: elements[1], in: elements, vertical: false))
        XCTAssertEqual(ScrollFrameResolution.enclosingScrollable(of: elements[1], in: elements, vertical: true)?.ref, 1)
    }

    func testRowFallsBackToTheSmallestContainingScrollable() {
        // 兄弟として並ぶ(祖先でない)容器。大小2つのうち小さいほう
        let elements = [el(1, id: "nav_pager", y: 310, h: 60, depth: 1),
                        el(2, id: "big", y: 0, h: 800, depth: 1, scrollable: true),
                        el(3, id: "small", y: 300, h: 200, depth: 1, scrollable: true)]
        XCTAssertEqual(ScrollFrameResolution.enclosingScrollable(of: elements[0], in: elements, vertical: true)?.ref, 3)
    }

    func testEnclosingScrollableLeavesTheOtherShapesAlone() {
        // 自身が scrollable
        let scroller = [el(1, id: "list", y: 0, h: 800, scrollable: true)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: scroller[0], in: scroller, vertical: true))
        // 収める容器が無い(申告の無い Android の一覧)・枠が行を収めない
        let none = [el(1, id: "row", y: 0, h: 60)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: none[0], in: none, vertical: true))
        let partial = [el(1, id: nil, y: 0, h: 100, depth: 1, scrollable: true), el(2, id: "row", y: 80, h: 60, depth: 2)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: partial[1], in: partial, vertical: true))
        // 子孫に scrollable がある(`resolve` の領分)
        let withInner = [el(1, id: nil, y: 0, h: 800, depth: 1, scrollable: true), el(2, id: "wrap", y: 100, h: 400, depth: 2),
                         el(3, id: "inner", y: 110, h: 300, depth: 3, scrollable: true)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: withInner[1], in: withInner, vertical: true))
    }

    /// XCUITest の木の CMP(回帰で実測): 一覧 `#list_rows` は scrollable を申告せず、行が枠の外へはみ出す = 行ではなく一覧。
    /// 画面全体の容器へ切り替えると何も動かず赤になった
    func testUndeclaredListWhoseRowsOverflowIsNotTreatedAsARow() {
        let elements = [el(1, id: nil, y: 0, w: 402, h: 874, depth: 1, scrollable: true),
                        el(2, id: "list_rows", x: 16, y: 230, w: 370, h: 462, depth: 2),
                        el(3, id: "row_20", x: 16, y: 206, w: 370, h: 39, depth: 3),
                        el(4, id: "row_21", x: 16, y: 245, w: 370, h: 56, depth: 3),
                        el(5, id: "row_29", x: 16, y: 692, w: 370, h: 56, depth: 3)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: elements[1], in: elements, vertical: true))
    }

    /// 縁の行を枠で切って載せる一覧(XCUITest の CMP の実測の形。規則は `enclosingScrollable` の doc)
    func testUndeclaredListWhoseEdgeRowIsClippedIsNotTreatedAsARow() {
        let elements = [el(1, id: nil, y: 0, w: 402, h: 874, depth: 1, scrollable: true),
                        el(2, id: "list_rows", x: 16, y: 230, w: 370, h: 462, depth: 2),
                        el(3, id: "row_08", x: 16, y: 622, w: 370, h: 56, depth: 3),
                        el(4, id: "row_09", x: 16, y: 678, w: 370, h: 14, depth: 3),
                        el(5, id: nil, x: 183, y: 696, w: 35, h: 20, depth: 4),
                        el(6, id: "row_10", x: 16, y: 734, w: 370, h: 56, depth: 3),
                        el(7, id: "carousel_tags", x: 16, y: 692, w: 370, h: 60, depth: 2)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: elements[1], in: elements, vertical: true))
        // 行(子が枠に収まる)は従来どおり容器へ切り替える
        let row = [el(1, id: nil, y: 0, w: 402, h: 874, depth: 1, scrollable: true),
                   el(2, id: "row_02", x: 16, y: 286, w: 370, h: 56, depth: 2),
                   el(3, id: nil, x: 183, y: 304, w: 35, h: 20, depth: 3)]
        XCTAssertEqual(ScrollFrameResolution.enclosingScrollable(of: row[1], in: row, vertical: true)?.ref, 1)
        // 上端: 下へ送った後、上の縁の行が上端 230 で切られ、その子の文字は枠の上に丸ごと出る(跨ぐと既存の判定が先に拾い、この経路を通らない)
        let top = [el(1, id: nil, y: 0, w: 402, h: 874, depth: 1, scrollable: true),
                   el(2, id: "list_rows", x: 16, y: 230, w: 370, h: 462, depth: 2),
                   el(3, id: "row_05", x: 16, y: 230, w: 370, h: 20, depth: 3),
                   el(4, id: nil, x: 183, y: 206, w: 35, h: 20, depth: 4),
                   el(5, id: "row_06", x: 16, y: 250, w: 370, h: 56, depth: 3)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: top[1], in: top, vertical: true))
    }

    /// 浅く切られた縁の行(文字は枠の中)。iPhone SE で一覧の外の行を「見つかった」にした形
    private func shallowlyClipped(last: ElementInfo) -> [ElementInfo] {
        [el(1, id: nil, y: 0, w: 375, h: 667, depth: 1, scrollable: true),
         el(2, id: "list_rows", x: 16, y: 230, w: 343, h: 281, depth: 2),
         el(3, id: "row_01", x: 16, y: 300, w: 343, h: 56, depth: 3), el(4, id: "row_02", x: 16, y: 356, w: 343, h: 56, depth: 3),
         el(5, id: "row_03", x: 16, y: 412, w: 343, h: 56, depth: 3), last,
         el(7, id: nil, x: 170, y: 486, w: 35, h: 20, depth: 4)]
    }

    func testUndeclaredListWhoseEdgeRowIsShallowlyClippedIsNotTreatedAsARow() {
        let clipped = shallowlyClipped(last: el(6, id: "row_04", x: 16, y: 468, w: 343, h: 43, depth: 3))
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: clipped[1], in: clipped, vertical: true))
        XCTAssertTrue(ScrollFrameResolution.contentContinuesPastFrame(of: clipped[1], in: clipped, vertical: true))
        // 上端で切られた形
        let top = [el(1, id: nil, y: 0, w: 375, h: 667, depth: 1, scrollable: true),
                   el(2, id: "list_rows", x: 16, y: 230, w: 343, h: 281, depth: 2),
                   el(3, id: "row_05", x: 16, y: 230, w: 343, h: 43, depth: 3), el(4, id: "row_06", x: 16, y: 273, w: 343, h: 56, depth: 3),
                   el(5, id: "row_07", x: 16, y: 329, w: 343, h: 56, depth: 3)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: top[1], in: top, vertical: true))
        // 見えているのが 1pt だけの縁の行(縁の行自身を隣と数えない)
        let sliver = shallowlyClipped(last: el(6, id: "row_04", x: 16, y: 468, w: 343, h: 1, depth: 3))
            .map { $0.ref == 2 ? el(2, id: "list_rows", x: 16, y: 230, w: 343, h: 239, depth: 2) : $0 }.filter { $0.ref != 7 }
        XCTAssertTrue(ScrollFrameResolution.edgeRowIsShorterThanItsStack(Array(sliver.dropFirst(2)), of: sliver[1], vertical: true))
        // 行どうしが同じ id なのに縁の子だけ違う id = 見出し
        let header = [el(1, id: nil, y: 0, w: 375, h: 667, depth: 1, scrollable: true), el(2, id: "card", x: 16, y: 230, w: 343, h: 200, depth: 2),
                      el(3, id: "header", x: 16, y: 230, w: 343, h: 43, depth: 3), el(4, id: "row", x: 16, y: 273, w: 343, h: 56, depth: 3),
                      el(5, id: "row", x: 16, y: 329, w: 343, h: 56, depth: 3)]
        XCTAssertEqual(ScrollFrameResolution.enclosingScrollable(of: header[1], in: header, vertical: true)?.ref, 1)
        // 縁に接しない・間隔が揃わない・長さが同じなら従来どおり容器へ切り替える
        for last in [el(6, id: "row_04", x: 16, y: 468, w: 343, h: 30, depth: 3), el(6, id: "row_04", x: 16, y: 480, w: 343, h: 31, depth: 3)] {
            let tree = shallowlyClipped(last: last)
            XCTAssertEqual(ScrollFrameResolution.enclosingScrollable(of: tree[1], in: tree, vertical: true)?.ref, 1)
        }
    }

    /// 実アプリの木で、行の切り替えを新しく止めるのは何件か(増えたら1件ずつ見てから変える)
    func testRealAppCorpusRarelyReadsARowAsAClippedStack() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        XCTAssertGreaterThan(files.count, 40, "コーパスに届いていない")
        var fired: [String] = []
        for file in files {
            let elements = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file)).elements
            for e in elements where e.scrollable != true {
                let inside = LocatorResolver.descendants(of: e, in: elements)
                for vertical in [true, false] where !inside.contains(where: { $0.scrollable == true })
                    && !ViewportCount.contentContinuesPastEdge(of: e, in: elements)
                    && !ScrollFrameResolution.clippedEdgeChildContinues(inside, of: e, vertical: vertical)
                    && ScrollFrameResolution.edgeRowIsShorterThanItsStack(inside, of: e, vertical: vertical) {
                    fired.append("\(file.lastPathComponent) [\(e.ref)] \(e.type) \(e.identifier ?? "-") \(e.label ?? "-") \(e.frame) vertical=\(vertical)")
                }
            }
        }
        // 5件は Android の設定の本物の一覧(recycler_view とそれを包む4つ。最後の行 231 → 140 が画面の下端で切れている)= 真の一覧
        XCTAssertEqual(fired.count, 5, fired.joined(separator: "\n"))
        XCTAssertEqual(fired.filter { !$0.hasPrefix("and-settings_root.json ") }, [])
    }

    /// 横の棚を横に探す: 右の縁のタイルが棚の右端 386 で切られ、その子の文字は枠の外 → 横へ動く容器へ切り替えない
    func testUndeclaredShelfWhoseEdgeTileIsClippedIsNotTreatedAsARow() {
        let container = ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 0, y: 280, width: 402, height: 160), depth: 1, scrollable: true,
                                    scrollActions: ["left", "right"])
        let elements = [container,
                        el(2, id: "shelf", x: 16, y: 300, w: 370, h: 120, depth: 2),
                        el(3, id: "tile_03", x: 266, y: 300, w: 120, h: 120, depth: 3),
                        el(4, id: nil, x: 390, y: 350, w: 40, h: 20, depth: 4)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: elements[1], in: elements, vertical: false))
        // タイルの子が枠に収まる棚は従来どおり容器へ切り替える(横へ動くと申告した容器)
        var inside = elements
        inside[3] = el(4, id: nil, x: 300, y: 350, w: 40, h: 20, depth: 4)
        XCTAssertEqual(ScrollFrameResolution.enclosingScrollable(of: inside[1], in: inside, vertical: false)?.ref, 1)
    }

    /// 横のページャ `#pager_main`(子は枠の中)を横に探す: 画面全体の縦の容器(子は縦に並ぶ・向きの申告なし)へは切り替えない(DR-190 と同じ)
    func testHorizontalSearchDoesNotSwitchToAContainerThatOnlyStacksVertically() {
        let elements = [el(1, id: nil, y: 0, w: 402, h: 874, depth: 1, scrollable: true),
                        el(2, id: "btn_back", x: 4, y: 70, w: 48, h: 48, depth: 2),
                        el(3, id: "pager_main", x: 16, y: 142, w: 370, h: 240, depth: 2),
                        el(4, id: "txt_page_2", x: 32, y: 158, w: 61, h: 24, depth: 3),
                        el(5, id: "txt_pager_state", x: 16, y: 390, w: 60, h: 24, depth: 2),
                        el(6, id: "btn_pager_next", x: 16, y: 454, w: 114, h: 48, depth: 2)]
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: elements[2], in: elements, vertical: false))
    }

    /// 横へ動くと申告した容器の中の行を横に探す形は切り替える。縦の探索で、申告が横だけの容器へは切り替えない
    func testContainerMustMoveAlongTheSearchAxis() {
        func declared(_ ref: Int, x: Double, y: Double, w: Double, h: Double, actions: [String]) -> ElementInfo {
            ElementInfo(ref: ref, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: y, width: w, height: h), depth: 1, scrollable: true, scrollActions: actions)
        }
        let sideways = [declared(1, x: 0, y: 300, w: 402, h: 80, actions: ["left", "right"]),
                        el(2, id: "chip_01", x: 10, y: 310, w: 100, h: 60, depth: 2)]
        XCTAssertEqual(ScrollFrameResolution.enclosingScrollable(of: sideways[1], in: sideways, vertical: false)?.ref, 1)
        XCTAssertNil(ScrollFrameResolution.enclosingScrollable(of: sideways[1], in: sideways, vertical: true))
    }

    /// MCP の ft_scroll_to は注記の見分けの鍵で差し替えを拾う。文言を変えて鍵が外れると MCP だけ黙る
    func testSwitchNoteCarriesTheMarkerMCPLooksFor() {
        let container = el(1, id: nil, y: 0, h: 800, depth: 1, scrollable: true)
        let note = ScrollFrameResolution.enclosingScrollableNote(frame: "#nav_pager", container: container)
        XCTAssertTrue(note.contains(ScrollFrameResolution.enclosingScrollableMarker), note)
    }
}
