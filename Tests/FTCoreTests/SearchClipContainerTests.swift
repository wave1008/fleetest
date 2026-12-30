// 探索の見切れの枠(`ContainerGeometry.searchClipContainer`): 推定した枠と対象が重ならず、対象が申告したスクロール容器の上に浮く物
// (`ContainerGeometry.isFloatingOverDeclaredScroller`)のときだけ、申告した容器を使う

import XCTest
@testable import FTCore

final class SearchClipContainerTests: XCTestCase {
    private func el(_ ref: Int, _ type: String, id: String?, _ r: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: r, depth: depth, scrollable: scrollable)
    }

    /// 実機 iPhone 13・CMP の xcuitest の木(ページの末尾の文字 y=794.6 がタブ列の裏)
    func testTheLastTextBehindTheTabBarIsClippedByThePage() {
        var ref = 0
        func e(_ type: String, _ label: String?, _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ depth: Int, scrollable: Bool? = nil) -> ElementInfo {
            ref += 1
            return ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: x, y: y, width: w, height: h), depth: depth, scrollable: scrollable)
        }
        var tree = [e("scrollView", nil, 0, 0, 390, 844, 7, scrollable: true), e("button", "戻る", 16, 63, 74, 48, 10),
                    e("staticText", "WebView", 90, 75, 283, 24, 10), e("other", nil, 0, 127, 390, 635, 10), e("webView", nil, 0, 127, 390, 635, 13)]
        for (i, y) in [-18.0, 54, 127, 201, 274, 347, 420, 493, 566, 639, 712].enumerated() { tree.append(e("staticText", "行\(20 + i)", 16, y, 116, 23, 19)) }
        let last = e("staticText", "画面外テキスト", 16, 794.6, 187, 23, 19)
        tree += [last, e("button", "固定ボタン", 284, 712, 99, 44, 18), e("button", "ホーム", 0, 762, 130, 48, 10), e("staticText", "ホーム", 45, 776, 39, 20, 11)]
        let page = FTRect(x: 0, y: 127, width: 390, height: 635)
        XCTAssertEqual(ContainerGeometry.clippingContainer(of: last, in: tree, inferring: true), page, "前提: 推定はページ")
        XCTAssertEqual(ContainerGeometry.searchClipContainer(of: last, in: tree, inferring: true), page)
        // 上へ出た物は寄せない(先頭のページを引っ張る)
        let above = tree.map { element -> ElementInfo in
            var moved = element
            if element.ref == last.ref { moved.frame.y = 90 }
            return moved
        }
        XCTAssertEqual(ContainerGeometry.clippingContainer(of: above.first { $0.ref == last.ref }!, in: above, inferring: true), page, "前提")
        XCTAssertNotEqual(ContainerGeometry.searchClipContainer(of: above.first { $0.ref == last.ref }!, in: above, inferring: true), page)
        // 木の本物の親子でなければ(ページの直後に並ぶネイティブの部品)従来どおり
        let outside = tree.map { element -> ElementInfo in
            var kept = element
            kept.keptDepth = element.ref == last.ref || element.type != "staticText" ? 1 : 2
            return kept
        }
        let native = outside.first { $0.ref == last.ref }!
        XCTAssertNotEqual(ContainerGeometry.searchClipContainer(of: native, in: outside, inferring: true), page)
    }

    /// RN の隠れるバーの画面: FAB が上のバーの子に並ぶ(バーの枠と重ならない)。中心は申告した一覧の中
    func testFloatingButtonUsesTheDeclaredListInsteadOfTheBar() {
        let list = el(1, "other", id: nil, FTRect(x: 0, y: 168, width: 402, height: 706), depth: 1, scrollable: true)
        let row1 = el(2, "button", id: "row_h_01", FTRect(x: 8, y: 180, width: 386, height: 48), depth: 2)
        let row2 = el(3, "button", id: "row_h_02", FTRect(x: 8, y: 232, width: 386, height: 48), depth: 2)
        let bar = el(4, "other", id: "bar_top_hiding", FTRect(x: 0, y: 168, width: 402, height: 56), depth: 1)
        let title = el(5, "staticText", id: "txt_inbox", FTRect(x: 12, y: 185, width: 84, height: 21), depth: 2)
        let action = el(6, "button", id: "btn_top_action", FTRect(x: 301, y: 174, width: 88, height: 44), depth: 2)
        let fab = el(7, "button", id: "fab_hiding", FTRect(x: 330, y: 746, width: 56, height: 56), depth: 2)
        let elements = [list, row1, row2, bar, title, action, fab]
        let inferred = ContainerGeometry.clippingContainer(of: fab, in: elements, inferring: true)
        XCTAssertEqual(inferred, bar.frame, "前提: 容器推定はバーを選ぶ")
        XCTAssertEqual(ContainerGeometry.searchClipContainer(of: fab, in: elements, inferring: true), list.frame)
    }

    /// in-app の CMP の容器の外の行: 推定した容器が scroll を申告している = 従来どおり(本物の見切れ)
    func testDeclaredInferredContainerIsKept() {
        let list = el(1, "other", id: nil, FTRect(x: 0, y: 192, width: 402, height: 648), depth: 1, scrollable: true)
        let row1 = el(2, "button", id: "row_h_12", FTRect(x: 0, y: 0, width: 402, height: 56), depth: 2)
        let row2 = el(3, "button", id: "row_h_13", FTRect(x: 0, y: 55, width: 402, height: 55), depth: 2)
        let row3 = el(4, "button", id: "row_h_14", FTRect(x: 0, y: 200, width: 402, height: 56), depth: 2)
        let elements = [list, row1, row2, row3]
        XCTAssertEqual(ContainerGeometry.searchClipContainer(of: row1, in: elements, inferring: true),
                       ContainerGeometry.clippingContainer(of: row1, in: elements, inferring: true))
    }

    /// 申告した容器が木に無い(xcuitest の CMP)= 従来どおり
    func testWithoutAnyDeclaredContainerTheInferenceIsKept() {
        let list = el(1, "other", id: nil, FTRect(x: 0, y: 192, width: 402, height: 648), depth: 1)
        let row1 = el(2, "button", id: "row_h_12", FTRect(x: 0, y: 0, width: 402, height: 56), depth: 2)
        let row2 = el(3, "button", id: "row_h_13", FTRect(x: 0, y: 200, width: 402, height: 55), depth: 2)
        let row3 = el(4, "button", id: "row_h_14", FTRect(x: 0, y: 260, width: 402, height: 56), depth: 2)
        let elements = [list, row1, row2, row3]
        XCTAssertEqual(ContainerGeometry.searchClipContainer(of: row1, in: elements, inferring: true),
                       ContainerGeometry.clippingContainer(of: row1, in: elements, inferring: true))
    }

    /// 本物の容器の外の行(同じ型・x・幅の仲間が並ぶ)は、中心が外側の申告容器の中にあっても浮く物にしない = 推定のまま
    func testGhostRowWithPeersInsideAnOuterDeclaredScrollerKeepsTheInference() {
        let page = el(1, "other", id: nil, FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true)
        let list = el(2, "other", id: "list_rows", FTRect(x: 0, y: 230, width: 402, height: 462), depth: 2)
        let row1 = el(3, "cell", id: "row_28", FTRect(x: 16, y: 300, width: 370, height: 56), depth: 3)
        let row2 = el(4, "cell", id: "row_29", FTRect(x: 16, y: 360, width: 370, height: 56), depth: 3)
        let ghost = el(5, "cell", id: "row_30", FTRect(x: 16, y: 783, width: 370, height: 56), depth: 3)
        let elements = [page, list, row1, row2, ghost]
        XCTAssertEqual(ContainerGeometry.searchClipContainer(of: ghost, in: elements, inferring: true),
                       ContainerGeometry.clippingContainer(of: ghost, in: elements, inferring: true))
    }

    /// 仲間の居ない要素でも、推定した枠と重なる(縁で見切れた本物の中身)なら推定のまま = 見切れの戻しを残す
    func testUniqueElementOverlappingTheInferredFrameKeepsTheInference() {
        let page = el(1, "other", id: nil, FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true)
        let list = el(2, "other", id: "list_rows", FTRect(x: 0, y: 230, width: 402, height: 462), depth: 2)
        let row1 = el(3, "cell", id: "row_28", FTRect(x: 16, y: 300, width: 370, height: 56), depth: 3)
        let row2 = el(4, "cell", id: "row_29", FTRect(x: 16, y: 360, width: 370, height: 56), depth: 3)
        let more = el(5, "button", id: "btn_more", FTRect(x: 100, y: 670, width: 200, height: 56), depth: 3)
        let elements = [page, list, row1, row2, more]
        XCTAssertEqual(ContainerGeometry.searchClipContainer(of: more, in: elements, inferring: true),
                       ContainerGeometry.clippingContainer(of: more, in: elements, inferring: true))
    }

    /// E2EZ-CMP(Android)で観測した木: 宿のカードは WebView の下端(2784)より下(3112)まで続き、中の文字は下端で切れている。
    /// カードを容器と読むと「収まっている」になり、送らずに止まった。アプリの部品の箱は従来のまま
    func testPagePartsAreCutByTheWebViewAndDeclaredFramesOnly() {
        func tree(web: Bool?, list: FTRect? = nil) -> [ElementInfo] {
            func e(_ ref: Int, _ type: String, _ r: FTRect, _ depth: Int, web: Bool?, scrollable: Bool? = nil) -> ElementInfo {
                ElementInfo(ref: ref, type: type, identifier: nil, label: "x", value: nil, placeholder: nil, enabled: true, frame: r, depth: depth,
                            web: web, scrollable: scrollable)
            }
            return [e(1, "webView", FTRect(x: 0, y: 300, width: 1280, height: 2484), 1, web: nil)]
                + (list.map { [e(5, "other", $0, 2, web: web, scrollable: true)] } ?? [])
                + [e(2, "button", FTRect(x: 48, y: 2132, width: 1184, height: 980), 3, web: web),
                   e(3, "image", FTRect(x: 48, y: 2132, width: 1184, height: 592), 4, web: web),
                   e(4, "staticText", FTRect(x: 96, y: 2760, width: 1088, height: 88), 4, web: web)]
        }
        func container(_ t: [ElementInfo]) -> FTRect? { ContainerGeometry.searchClipContainer(of: t[t.count - 1], in: t, inferring: true) }
        let page = tree(web: true)
        XCTAssertEqual(container(page), page[0].frame)
        XCTAssertTrue(TapTargetGeometry.isClippedByViewport(page[3], screen: page[0].frame))
        XCTAssertEqual(container(tree(web: true, list: FTRect(x: 0, y: 1000, width: 1280, height: 1800))),
                       FTRect(x: 0, y: 1000, width: 1280, height: 1784), "ページの中の送れる枠でも切る")
        XCTAssertEqual(container(tree(web: true, list: FTRect(x: 0, y: 2740, width: 1280, height: 200))), page[0].frame,
                       "WebView の縁で低くなった窓を返すと、見切れの判定が免除される")
        let low = FTRect(x: 0, y: 2700, width: 1280, height: 60)
        XCTAssertEqual(container(tree(web: true, list: low)), low, "もともと部品より低い枠は、送っても収まらない = 寄せない")
        XCTAssertNil(container(Array(page.dropFirst())), "WebView が木に無い回もカードを容器と読まない")
        let app = tree(web: nil)
        XCTAssertEqual(container(app), app[1].frame)
    }

    /// 直前に並ぶ別の枝の一覧(チップの列・裏の一覧)は、素の depth では WebView の親に見える
    func testAListBesideTheWebViewIsNotItsWindow() {
        func e(_ ref: Int, _ type: String, _ y: Double, _ h: Double, _ depth: Int, kept: Int?, web: Bool? = nil, scrollable: Bool? = nil) -> ElementInfo {
            var info = ElementInfo(ref: ref, type: type, identifier: nil, label: "x", value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: y, width: 400, height: h), depth: depth, web: web, scrollable: scrollable)
            info.keptDepth = kept
            return info
        }
        let page = FTRect(x: 0, y: 400, width: 400, height: 400)
        for (list, kept) in [((0.0, 600.0), true), ((0.0, 48.0), false)] {
            let tree = [e(1, "other", list.0, list.1, 5, kept: kept ? 1 : nil, scrollable: true),
                        e(2, "webView", 400, 400, 6, kept: kept ? 1 : nil),
                        e(3, "staticText", 700, 40, 7, kept: kept ? 2 : nil, web: true)]
            XCTAssertEqual(ContainerGeometry.searchClipContainer(of: tree[2], in: tree, inferring: true), page)
        }
        // 本物の親の一覧(下端 420)から WebView が 20 だけ見えている: 高さ 40 の部品は見切れ = 一覧を送る
        let list = FTRect(x: 0, y: 0, width: 400, height: 420)
        let peek = [e(1, "other", 0, 420, 5, kept: 1, scrollable: true), e(2, "webView", 400, 400, 6, kept: 2), e(3, "staticText", 410, 40, 7, kept: 3, web: true)]
        XCTAssertEqual(ContainerGeometry.searchClipContainer(of: peek[2], in: peek, inferring: true), list)
        // 部品より低い WebView: 部品は一覧の中に丸ごと入るが、切っているのは WebView
        let low = [e(1, "other", 0, 800, 5, kept: 1, scrollable: true), e(2, "webView", 100, 60, 6, kept: 2), e(3, "staticText", 150, 80, 7, kept: 3, web: true)]
        XCTAssertEqual(ContainerGeometry.searchClipContainer(of: low[2], in: low, inferring: true), low[1].frame)
    }
}
