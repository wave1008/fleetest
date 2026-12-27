// 払う先の容器を形で選ぶ判定: 横の棚を縦の容器に数えない・送られた容器に内側の棚を選ばない・飛び越しの切り替え先・
// 入れ替わりの数え方・払い直し先(入れ子の鎖と Android の WebView)

import XCTest
@testable import FTCore

final class ScrollContainerShapeTests: XCTestCase {
    private func el(_ ref: Int, _ frame: FTRect, depth: Int, type: String = "other", id: String? = nil,
                    scrollable: Bool? = nil, actions: [String]? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, scrollable: scrollable, scrollActions: actions)
    }

    private func snapshot(_ elements: [ElementInfo], width: Double = 874, height: Double = 402) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: width, height: height),
                         elements: elements, truncatedCount: 0)
    }

    private func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> FTRect {
        FTRect(x: x, y: y, width: w, height: h)
    }

    // MARK: - 横の棚

    private func shelf(tagY: Double = 215, tagHeight: Double = 62, count: Int = 8, type: String = "scrollView") -> SnapshotResponse {
        var elements = [el(1, rect(78, 218, 718, 56), depth: 1, type: type, id: "carousel", scrollable: true)]
        for i in 0..<count {
            elements.append(el(10 + i, rect(78 + Double(i) * 100, tagY, 90, tagHeight), depth: 2, id: "tag_\(i)"))
        }
        return snapshot(elements)
    }

    func testAShelfWhoseTagsOverflowSlightlyIsNotAVerticalContainer() {
        XCTAssertTrue(ContainerGeometry.scrollContainers(in: shelf(), vertical: true).isEmpty)
        XCTAssertNil(ContainerGeometry.uniqueListContainer(in: shelf(), vertical: true))
    }

    /// 反例: はみ出しが大きい・左右の縁を越えない・WebView は従来どおり数える
    func testShapesThatAreNotAShelfStayVertical() {
        for tree in [shelf(tagY: 213, tagHeight: 66), shelf(count: 5), shelf(type: "webView")] {
            XCTAssertEqual(ContainerGeometry.scrollContainers(in: tree, vertical: true).count, 1)
        }
    }

    /// 反例: 上下へ大きくはみ出す行を持つグリッドは、右端が切れたセルがあっても縦の容器
    func testAGridWithRowsBeyondTheEdgesStaysVertical() {
        var elements = [el(1, rect(0, 200, 400, 100), depth: 1, scrollable: true)]
        for (row, y) in [170.0, 280.0].enumerated() {
            for column in 0..<3 {
                elements.append(el(10 + row * 3 + column, rect(Double(column) * 150, y, 140, 60), depth: 2))
            }
        }
        XCTAssertEqual(ContainerGeometry.scrollContainers(in: snapshot(elements), vertical: true).count, 1)
    }

    /// 反例: 入れ子の棚のカードは外側の容器の子に数えない(最も近いスクロール祖先が内側)
    func testCardsOfAnInnerShelfDoNotMakeTheOuterContainerAShelf() {
        var elements = [el(1, rect(0, 200, 400, 100), depth: 1, id: "outer", scrollable: true),
                        el(2, rect(0, 220, 400, 60), depth: 2, id: "inner", scrollable: true, actions: ["left", "right"])]
        for i in 0..<5 { elements.append(el(10 + i, rect(Double(i) * 100, 220, 90, 60), depth: 3)) }
        XCTAssertEqual(ContainerGeometry.scrollContainers(in: snapshot(elements), vertical: true).map(\.identifier), ["outer"])
    }

    // MARK: - 送られた容器

    private let outerFrame = FTRect(x: 0, y: 100, width: 400, height: 600)

    private func list(shelfY: Double?, cards: String) -> SnapshotResponse {
        var elements = [el(1, outerFrame, depth: 1, id: "list", scrollable: true),
                        el(2, rect(0, 110, 400, 40), depth: 2, id: "row_a"),
                        el(3, rect(0, 160, 400, 40), depth: 2, id: "row_b")]
        if let shelfY {
            elements.append(el(4, rect(0, shelfY, 400, 100), depth: 2, id: "shelf", scrollable: true))
            for i in 0..<4 { elements.append(el(10 + i, rect(Double(i) * 90, shelfY + 10, 80, 80), depth: 3, id: "\(cards)_\(i)")) }
        }
        return snapshot(elements, width: 400, height: 800)
    }

    func testAShelfThatAppearedIsNotTheScrolledContainer() {
        let container = ScrollTravel.changedContentContainer(before: list(shelfY: nil, cards: "c"),
                                                             after: list(shelfY: 500, cards: "c"))
        XCTAssertEqual(container, outerFrame)
    }

    /// 反例: 枠の変わらない棚の中身が入れ替わった(横へ送った)なら棚
    func testAShelfThatStayedAndChangedItsCardsIsTheScrolledContainer() {
        let container = ScrollTravel.changedContentContainer(before: list(shelfY: 500, cards: "c"),
                                                             after: list(shelfY: 500, cards: "d"))
        XCTAssertEqual(container, rect(0, 500, 400, 100))
    }

    /// 畳まれるヘッダ: 送られた一覧は枠が変わる。件数の少ない外側(枠が同じ)を選ばない
    func testAListWhoseFrameGrewUnderACollapsingHeaderIsStillTheScrolledContainer() {
        func screen(headerY: Double, listY: Double, rowY: Double) -> SnapshotResponse {
            var elements = [el(1, rect(0, 0, 400, 800), depth: 1, id: "outer", scrollable: true),
                            el(2, rect(0, headerY, 400, 100), depth: 2, id: "header"),
                            el(3, rect(0, listY, 400, 800 - listY), depth: 2, id: "list", scrollable: true, actions: ["up", "down"])]
            for i in 0..<4 { elements.append(el(10 + i, rect(0, rowY + Double(i) * 60, 400, 50), depth: 3, id: "row_\(i)")) }
            return snapshot(elements, width: 400, height: 800)
        }
        let container = ScrollTravel.movedContentContainer(before: screen(headerY: 100, listY: 300, rowY: 320),
                                                           after: screen(headerY: 0, listY: 200, rowY: 220), vertical: true)
        XCTAssertEqual(container, rect(0, 200, 400, 600))
    }

    // MARK: - 飛び越しの切り替え先

    func testTheInnerListThatMovedIsPreferredOverTheContainerAtTheScreenCentre() {
        let outer = rect(0, 132, 874, 270), inner = rect(0, 236, 874, 166), side = rect(0, 140, 874, 50)
        let tree = snapshot([el(1, outer, depth: 1, id: "outer", scrollable: true),
                             el(2, side, depth: 2, id: "shelf", scrollable: true, actions: ["left", "right"]),
                             el(3, inner, depth: 2, id: "inner", scrollable: true, actions: ["up", "down"])])
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "x"), direction: "up")
        func picked(_ moved: FTRect?) -> String? {
            DeclaredScrollEdge.skippedSearchContainer(step: step, before: tree, in: tree, moved: moved)?.identifier
        }
        XCTAssertEqual(picked(inner), "inner")
        XCTAssertEqual(picked(nil), "outer")
        XCTAssertEqual(picked(side), "outer", "a sideways shelf is never the target of a vertical search")
    }

    /// 送って画面の中央に現れた枠は、送った容器ではない。外側の前からある容器を採り、無ければ切り替えない
    func testAContainerThatCameIntoViewIsNotTheScrolledOne() {
        let page = rect(0, 44, 382, 600), chat = rect(32, 200, 318, 264)
        func tree(chat box: FTRect?, pageScrolls: Bool = true) -> SnapshotResponse {
            snapshot([el(1, page, depth: 1, id: "page", scrollable: pageScrolls)]
                + (box.map { [el(2, $0, depth: 2, id: "chat", scrollable: true, actions: ["up", "down"])] } ?? []), width: 382, height: 678)
        }
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "x"), direction: "up")
        func picked(before: SnapshotResponse, after: SnapshotResponse) -> String? {
            DeclaredScrollEdge.skippedSearchContainer(step: step, before: before, in: after, moved: nil)?.identifier
        }
        XCTAssertEqual(picked(before: tree(chat: nil), after: tree(chat: chat)), "page")
        XCTAssertEqual(picked(before: tree(chat: rect(32, 240, 318, 200)), after: tree(chat: chat)), "chat", "前から居た枠(縦だけ変わった)")
        XCTAssertEqual(DeclaredScrollEdge.skippedSearchContainer(step: step, before: tree(chat: nil), in: tree(chat: chat), moved: chat)?.identifier, "page")
        // Web の枠は id が無く同じ幅の物が並ぶ: 縦の位置が違えば別の枠
        func web(_ y: Double) -> SnapshotResponse {
            var box = el(2, rect(32, y, 318, 264), depth: 2, id: nil, scrollable: true, actions: ["up", "down"])
            box.web = true
            return snapshot([el(1, page, depth: 1, id: "page", scrollable: true), box], width: 382, height: 678)
        }
        XCTAssertEqual(picked(before: web(80), after: web(200)), "page")
        XCTAssertNil(picked(before: tree(chat: nil, pageScrolls: false), after: tree(chat: chat, pageScrolls: false)))
    }

    // MARK: - 入れ替わり

    func testContentIsReplacedOnlyWhenAnEarlierElementLeft() {
        let region = rect(0, 0, 400, 400)
        let a = el(1, rect(0, 10, 100, 40), depth: 1, id: "a"), b = el(2, rect(0, 60, 100, 40), depth: 1, id: "b")
        let c = el(3, rect(0, 110, 100, 40), depth: 1, id: "c")
        let before = snapshot([a, b])
        XCTAssertFalse(ScrollTravel.contentReplaced(before: before, after: snapshot([a, b, c]), region: region))
        XCTAssertTrue(ScrollTravel.contentReplaced(before: before, after: snapshot([a, c]), region: region))
        var gone = b
        gone.frame = rect(0, 900, 100, 40)
        XCTAssertTrue(ScrollTravel.contentReplaced(before: before, after: snapshot([a, gone, c]), region: region))
    }

    // MARK: - 払い直し先

    private func target(_ elements: [ElementInfo], isAndroid: Bool = true) -> Int? {
        ContainerRedirect.target(in: snapshot(elements), step: FlowStep(action: "scrollTo", locator: FlowLocator(id: "x"), direction: "up"),
                                 vertical: true, alreadyTried: false, contentEverMoved: false, finger: .up, liftedModal: false,
                                 isAndroid: isAndroid)?.ref
    }

    func testASingleNestedChainIsRedirectedIntoTheInnermost() {
        let chain = [el(1, rect(0, 0, 874, 402), depth: 1, scrollable: true, actions: ["up", "down"]),
                     el(2, rect(0, 40, 874, 300), depth: 2, scrollable: true, actions: ["left", "right"]),
                     el(3, rect(0, 80, 874, 200), depth: 3, scrollable: true, actions: ["up", "down"])]
        XCTAssertEqual(target(chain), 3)
    }

    /// 反例: 並んだ別の一覧は選ばない
    func testSideBySideListsAreNotAChain() {
        let lists = [el(1, rect(0, 0, 400, 402), depth: 1, scrollable: true, actions: ["up", "down"]),
                     el(2, rect(400, 0, 400, 402), depth: 1, scrollable: true, actions: ["up", "down"])]
        XCTAssertNil(target(lists))
    }

    /// ホイール・スライダーは払うと値が変わるので払い直し先にしない(単独でも、一覧の内側でも)
    func testValueControlsAreNeverTheRedirectTarget() {
        for type in ["pickerWheel", "slider"] {
            let control = el(2, rect(0, 80, 400, 200), depth: 2, type: type, scrollable: true, actions: ["up", "down"])
            let list = el(1, rect(0, 0, 400, 402), depth: 1, type: "scrollView", scrollable: true, actions: ["up", "down"])
            XCTAssertEqual(target([list, control]), 1, type)
            XCTAssertNil(target([control]), type)
        }
    }

    func testAnUndeclaredWebViewIsTheTargetOnAndroidOnly() {
        let web = [el(1, rect(50, 100, 700, 250), depth: 1, type: "webView")]
        XCTAssertEqual(target(web), 1)
        XCTAssertNil(target(web, isAndroid: false))
        XCTAssertNil(target(web + [el(2, rect(50, 0, 700, 90), depth: 1, type: "webView")]), "two web views")
        let withList = web + [el(2, rect(0, 0, 874, 90), depth: 1, scrollable: true, actions: ["up", "down"])]
        XCTAssertEqual(target(withList), 2, "a declared container keeps priority")
    }
}
