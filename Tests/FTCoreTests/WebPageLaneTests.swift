// ページの真ん中の払いが部品に取られたときの、縁からの払い直し(`WebPageLane`)と、枠の中身の並び(`WebViewDOM.nesting`)

import XCTest
@testable import FTCore

final class WebPageLaneTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)

    private func snapshot(directions: [String]?, frame: FTRect = FTRect(x: 0, y: 100, width: 400, height: 700), pages: Int = 1) -> SnapshotResponse {
        var page = ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 0)
        if let directions { page.declareScroll(directions) }
        let all = (0..<pages).map { index -> ElementInfo in var copy = page; copy.ref = index + 1; return copy }
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: all, truncatedCount: 0)
    }

    private func paths(_ snapshot: SnapshotResponse, finger: FTSwipeDirection = .up, step: FlowStep = FlowStep(action: "scrollTo")) -> [FTSwipePath] {
        WebPageLane.paths(in: snapshot, step: step, finger: finger, pointScale: 1, isAndroid: false, liftedModal: false)
    }

    func testSwipesFromBothEdgesWhenThePageSaysItCanGoOn() {
        let found = paths(snapshot(directions: ["up", "down"]))
        XCTAssertEqual(found.map(\.fromX), [8, 392])
        XCTAssertEqual(found.map(\.fromY), [625, 625])
        XCTAssertEqual(found.map(\.toY), [275, 275])
        XCTAssertEqual(paths(snapshot(directions: ["up"]), finger: .down).map(\.fromY), [275, 275])
    }

    /// ページを短く寄せるドラッグは余白から。内側の枠・ネイティブの一覧には使わない
    func testShortNudgeStartsInThePageMargin() {
        let tree = snapshot(directions: nil), page = tree.elements[0].frame
        XCTAssertEqual(WebPageLane.margin(of: page, in: tree, pointScale: 1, right: false), FTRect(x: 0, y: 100, width: 16, height: 700))
        let above = FTRect(x: 0, y: 100, width: 400, height: 300)
        XCTAssertEqual(WebPageLane.margin(of: above, in: tree, pointScale: 1, right: true), FTRect(x: 384, y: 100, width: 16, height: 300))
        XCTAssertNil(WebPageLane.margin(of: FTRect(x: 20, y: 200, width: 360, height: 200), in: tree, pointScale: 1, right: false))
        // 同じ幅のバナーの WebView を中に持つネイティブの一覧(縦はページより広い)
        let banner = snapshot(directions: nil, frame: FTRect(x: 0, y: 300, width: 400, height: 100))
        XCTAssertNil(WebPageLane.margin(of: page, in: banner, pointScale: 1, right: false))
        XCTAssertNil(WebPageLane.margin(of: page, in: snapshot(directions: nil, pages: 0), pointScale: 1, right: false))
    }

    /// 根拠(ページの答え)が無い・端に居る・別の場所の話のときは払い直さない
    func testDoesNothingWithoutThePagesOwnAnswer() {
        XCTAssertEqual(paths(snapshot(directions: nil)), [])
        XCTAssertEqual(paths(snapshot(directions: ["up"])), [])
        XCTAssertEqual(paths(snapshot(directions: ["down"]), finger: .left), [])
        XCTAssertEqual(paths(snapshot(directions: ["down"], pages: 2)), [])
        XCTAssertEqual(paths(snapshot(directions: ["down"], frame: FTRect(x: 0, y: 500, width: 400, height: 300))), [])
        XCTAssertEqual(paths(snapshot(directions: ["down"]), step: FlowStep(action: "scrollTo", scrollFrame: FlowLocator(id: "list"))), [])
    }

    /// 前面の面を外して背面を送る探索と、開いた面(OS のメニュー)がある画面では払い直さない(始点が幕に乗って面を閉じる)
    func testDoesNothingBehindAnOpenSurface() {
        let page = snapshot(directions: ["down"])
        func count(_ s: SnapshotResponse, isAndroid: Bool = false, lifted: Bool = false) -> Int {
            WebPageLane.paths(in: s, step: FlowStep(action: "scrollTo"), finger: .up, pointScale: 1, isAndroid: isAndroid, liftedModal: lifted).count
        }
        XCTAssertEqual(count(page), 2)
        XCTAssertEqual(count(page, lifted: true), 0)
        // 幅の広い画面の引き出し(左に面・右に幕)。左の縁は面の上、右の縁は幕の上
        func part(_ ref: Int, _ id: String?, _ frame: FTRect) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 1)
        }
        var web = page.elements[0]
        web.frame = FTRect(x: 0, y: 96, width: 1032, height: 1260)
        let drawer = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1032, height: 1376), elements: [
            web, part(3, nil, FTRect(x: 360, y: 96, width: 672, height: 1260)), part(4, "drawer_item_inbox", FTRect(x: 0, y: 152, width: 360, height: 56)),
            part(5, "drawer_item_sent", FTRect(x: 0, y: 208, width: 360, height: 56)),
        ], truncatedCount: 0)
        XCTAssertNotNil(SheetScrim.openPanelRegion(in: drawer, finger: .up), "手本の画面が引き出しと読まれる")
        XCTAssertEqual(count(drawer), 0)
        XCTAssertEqual(count(drawer, isAndroid: true), 2, "Android はダイアログの関所が別にある")
    }

    /// ページの中の一覧だけが動いた回を、ページが動いた回・何も動かない回と見分ける
    func testTellsWhenOnlyTheInnerListMoved() {
        func page(row: Int, title: Double = 130, count: Int = 20) -> SnapshotResponse {
            func web(_ ref: Int, _ type: String, _ label: String?, _ y: Double, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
                var e = ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 30, y: y, width: 340, height: 40), depth: depth, scrollable: scrollable)
                e.web = true
                return e
            }
            let top = ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                  frame: FTRect(x: 0, y: 100, width: 400, height: 700), depth: 0)
            var counter = web(6, "staticText", "全\(count)件", 700, depth: 1)
            counter.identifier = "txt_count"
            return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [
                top, web(2, "staticText", "一覧", title, depth: 1), web(3, "other", nil, title + 50, depth: 1, scrollable: true),
                web(4, "button", "\(row)号室", title + 50, depth: 2), web(5, "button", "\(row + 1)号室", title + 90, depth: 2), counter,
            ], truncatedCount: 0)
        }
        XCTAssertTrue(WebPageLane.tookByInnerArea(before: page(row: 1), after: page(row: 6)))
        XCTAssertTrue(WebPageLane.tookByInnerArea(before: page(row: 1), after: page(row: 6, count: 40)), "読み足しで、枠の外の件数の文字だけが変わった")
        XCTAssertFalse(WebPageLane.tookByInnerArea(before: page(row: 1), after: page(row: 1)), "何も動いていない")
        XCTAssertFalse(WebPageLane.tookByInnerArea(before: page(row: 1), after: page(row: 1, title: 90)), "ページが動いた")
        XCTAssertFalse(WebPageLane.tookByInnerArea(before: snapshot(directions: ["down"]), after: snapshot(directions: ["down"])), "内側の枠が無い")
    }

    /// 一覧が本数の手前で端に着き、最後の1本だけページが動いた探索でも、一覧に取られた分をページの縁から払い直す
    /// (直前の1本だけを見ると「本数を使い切った」で終わる)
    func testSearchGivesBackTheSwipesTheInnerListTook() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [])
        driver.screenOverride = screen
        var row = 0, page = 0.0
        func web(_ ref: Int, _ type: String, _ label: String?, _ frame: FTRect, depth: Int = 1) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true, frame: frame, depth: depth)
            e.web = true
            return e
        }
        func tree() -> [ElementInfo] {
            var top = ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                  frame: FTRect(x: 0, y: 100, width: 400, height: 700), depth: 0)
            top.declareScroll(["up", "down"])
            var out = [top]
            for i in 0..<30 {   // ページの中身。一覧は 300〜500
                let y = 200 + Double(i) * 320 - page
                if y > 100, y < 760 { out.append(web(10 + i, "staticText", i == 6 ? "対象" : "見出し\(i)", FTRect(x: 30, y: y, width: 340, height: 40))) }
            }
            let list = FTRect(x: 30, y: 300 - page, width: 340, height: 180)
            if list.y > 100 {
                var area = web(50, "other", nil, list)
                area.declareScroll(row < 6 ? ["up", "down"] : ["up"])
                out.append(area)
                for i in 0..<4 { out.append(web(60 + i, "button", "\(row + i + 1)号室", FTRect(x: 30, y: list.y + Double(i) * 45, width: 340, height: 45), depth: 2)) }
            }
            return out
        }
        driver.snapshotElements = [tree()]
        driver.onSwipe = { [unowned driver] path in
            if row < 6, path.map({ $0.fromX > 16 }) ?? true { row += 2 } else { page += 300 }
            driver.snapshotElements = [tree()]
        }
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(defaultTimeout: 0.3))
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(label: "対象"), direction: "up", maxSwipes: 4, occlusionGuard: false))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(driver.swipePaths)") }
        XCTAssertEqual(driver.swipePaths.compactMap { $0?.fromX }.last, 8, "ページの縁から払い直した")
    }

    /// 答えの無い経路(iOS)でも払うのは、頼まれた回だけ。「もう送れない」と答えたページは払わない
    func testSwipesWithoutAnAnswerOnlyWhenAsked() {
        func asked(_ s: SnapshotResponse) -> Int {
            WebPageLane.paths(in: s, step: FlowStep(action: "scrollTo"), finger: .up, pointScale: 1, isAndroid: false, liftedModal: false, needsAnswer: false).count
        }
        XCTAssertEqual(asked(snapshot(directions: nil)), 2)
        XCTAssertEqual(asked(snapshot(directions: ["down"])), 2)
        XCTAssertEqual(asked(snapshot(directions: ["up"])), 0)
    }

    /// 枠の中身は枠の直後に並び、枠に属さない固定の要素は後ろへ出る。親は中に含む要素、無ければ枠
    func testNestingPutsTheContentsRightAfterTheirArea() throws {
        let json = """
        {"readyState":"complete","nodes":[
          {"role":"scroller","x":0,"y":0,"width":10,"height":10},
          {"role":"button","label":"固定","x":0,"y":0,"width":10,"height":10},
          {"role":"button","label":"行","x":0,"y":0,"width":10,"height":10,"within":0},
          {"role":"staticText","label":"行の文字","x":0,"y":0,"width":10,"height":10,"within":0,"host":2}]}
        """
        let nodes = try XCTUnwrap(WebViewDOM.decode(json).nodes)
        func shape(_ kept: [Int]) -> [String] { WebViewDOM.nesting(nodes, kept: kept).map { "\($0.node)<\($0.parent.map(String.init) ?? "-")" } }
        XCTAssertEqual(shape([0, 1, 2, 3]), ["0<-", "2<0", "3<1", "1<-"])
        XCTAssertEqual(shape([1, 2, 3]), ["1<-", "2<-", "3<1"])   // 載らなかった枠の中身は枠の外として残す
    }

    /// 枠の中身の下に描かれた固定の物(`under`)は枠の前。属する外側の枠の中には留まる。印の無い固定の帯(反例)は中身の後ろのまま
    func testNestingPutsWhatIsDrawnUnderTheContentsBeforeTheirArea() throws {
        func shape(_ under: String, kept: [Int] = [0, 1, 2, 3]) throws -> [String] {
            let json = """
            {"readyState":"complete","nodes":[
              {"role":"scroller","x":0,"y":0,"width":10,"height":10},
              {"role":"scroller","x":0,"y":0,"width":10,"height":10,"within":0},
              {"role":"image","label":"背景","x":0,"y":0,"width":10,"height":10,"within":0\(under)},
              {"role":"button","label":"行","x":0,"y":0,"width":10,"height":10,"within":1}]}
            """
            return WebViewDOM.nesting(try XCTUnwrap(WebViewDOM.decode(json).nodes), kept: kept).map { "\($0.node)<\($0.parent.map(String.init) ?? "-")" }
        }
        XCTAssertEqual(try shape(",\"under\":1"), ["0<-", "2<0", "1<0", "3<2"])
        XCTAssertEqual(try shape(""), ["0<-", "1<0", "3<1", "2<0"])
        XCTAssertEqual(try shape(",\"under\":1", kept: [0, 2, 3]).count, 3, "枠が載らない回も落とさない")
    }
}
