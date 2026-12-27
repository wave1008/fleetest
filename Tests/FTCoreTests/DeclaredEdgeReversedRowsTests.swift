// 行が読みの逆順(preorder で y 降順)の容器では、申告だけで「払わずに端」と確定しない(60周目 amax F2: RN の反転チャットで
// scrollToTop が1本も払わずに ✅。申告が上下鏡映)。観測した木: list_chat (0,693 1280x1983) の子が msg_59(y=2502)→ msg_58(y=2322)…

import XCTest
@testable import FTCore

final class DeclaredEdgeReversedRowsTests: XCTestCase {
    private func el(_ ref: Int, depth: Int, _ y: Double, id: String? = nil, actions: [String]? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: actions != nil ? "scrollView" : "button", identifier: id, label: nil, value: nil,
                    placeholder: nil, enabled: true,
                    frame: actions != nil ? FTRect(x: 0, y: 693, width: 1280, height: 1983)
                                          : FTRect(x: 24, y: y, width: 1232, height: 168),
                    depth: depth, scrollable: actions != nil ? true : nil, scrollActions: actions)
    }

    /// 申告は「下へだけ送れる」(= 上端) で、行の並びだけを変える
    private func tree(descending: Bool) -> SnapshotResponse {
        var elements = [el(1, depth: 1, 0, id: "list_chat", actions: ["down"])]
        let ys = (0..<5).map { 702 + Double($0) * 180 }
        for (i, y) in (descending ? Array(ys.reversed()) : ys).enumerated() {
            elements.append(el(10 + i * 2, depth: 2, y, id: "msg_\(i)"))
            // 行の中の文字(一段深い)は行の並びに数えない
            elements.append(el(11 + i * 2, depth: 3, y + 10))
        }
        return SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                elements: elements, truncatedCount: 0)
    }

    private let step = FlowStep(action: "scrollToTop")

    func testReversedRowsDoNotTrustTheDeclaration() {
        XCTAssertFalse(DeclaredScrollEdge.declaredAtEdge(step: step, in: tree(descending: true), finger: .down),
                       "行が逆順の容器の申告だけで上端と確定した(RN の反転一覧は申告が鏡映)")
    }

    /// ページの枠(DOM から作る)は逆並びも読んで申告するので、逆順でも信じる
    func testReversedRowsOfAPageScrollerTrustTheDeclaration() {
        var page = tree(descending: true)
        page.elements[0].web = true
        XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: step, in: page, finger: .down))
    }

    /// 探索の上端の近道(上端で払うと引っ張って更新が走る)は Android・先頭側・行が読みの順に増える容器だけ
    func testSearchStopsAtTheDeclaredTopOnlyForAscendingRowsOnAndroid() {
        let search = FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down")
        XCTAssertTrue(DeclaredScrollEdge.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: tree(descending: false), finger: .down))
        XCTAssertFalse(DeclaredScrollEdge.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: tree(descending: true), finger: .down),
                       "反転チャット(行が降順)")
        XCTAssertFalse(DeclaredScrollEdge.searchStartsAtDeclaredTop(isAndroid: false, step: search, in: tree(descending: false), finger: .down), "iOS")
        XCTAssertFalse(DeclaredScrollEdge.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: tree(descending: false), finger: .up),
                       "末尾側は払って確かめる")
        var truncated = tree(descending: false); truncated.truncatedCount = 3
        XCTAssertFalse(DeclaredScrollEdge.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: truncated, finger: .down), "間引かれた木")
        var keyboard = tree(descending: false); keyboard.keyboardFrame = FTRect(x: 0, y: 1800, width: 1280, height: 1056)
        XCTAssertFalse(DeclaredScrollEdge.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: keyboard, finger: .down), "キーボード")
        var twoLists = tree(descending: false)
        twoLists.elements.append(ElementInfo(ref: 99, type: "scrollView", identifier: "list_side", label: nil, value: nil, placeholder: nil,
            enabled: true, frame: FTRect(x: 0, y: 2700, width: 1280, height: 150), depth: 1, scrollable: true, scrollActions: ["down", "up"]))
        XCTAssertFalse(DeclaredScrollEdge.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: twoLists, finger: .down), "同じ軸に容器が2つ")
        // 降順は declaredAtEdge が外す。順の検査が担うのは増減が混じる行と2行以下(順が分からない = 払う)
        for ys: [Double] in [[702, 1062, 882, 1242], [702, 882]] {
            var elements = [el(1, depth: 1, 0, id: "list_chat", actions: ["down"])]
            for (i, y) in ys.enumerated() { elements.append(el(10 + i, depth: 2, y)) }
            let mixed = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                         elements: elements, truncatedCount: 0)
            XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: search, in: mixed, finger: .down), "前提: 申告では上端")
            XCTAssertFalse(DeclaredScrollEdge.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: mixed, finger: .down), "\(ys)")
        }
    }

    /// 探索の実行機の上でも、上端と申告した昇順の一覧では1本も払わず、反転チャットでは払う
    func testSearchSendsNoSwipeAtTheDeclaredTop() async {
        final class Driver: AppDriver {
            let trees: (Int) -> SnapshotResponse
            private(set) var swipes = 0, reads = 0
            init(_ tree: SnapshotResponse) { self.trees = { _ in tree } }
            init(trees: @escaping (Int) -> SnapshotResponse) { self.trees = trees }
            func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
            func install(packagePath: String) async throws -> String? { nil }
            func uninstall(bundleID: String) async throws {}
            func launch(bundleID: String) async throws {}
            // 前面は最後に返した木の持ち主で答える(別のアプリが前面に来た形を探索のループが前面の確かめで見分ける)
            var alwaysForeground = false  // 前面の照会はアプリのまま・木の持ち主だけ変わる(システムの重ね表示)
            func isAppForeground(bundleID: String) async throws -> Bool { alwaysForeground || trees(max(reads, 1)).sessionBundleID == bundleID }
            func terminate() async throws {}
            func screenshot() async throws -> Data { Data() }
            func type(ref: Int?, text: String) async throws {}
            func tap(ref: Int) async throws {}
            func tap(x: Double, y: Double) async throws {}
            func press(ref: Int, duration: Double) async throws {}
            func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1 }
            func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipes += 1 }
            func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws { swipes += 1 }
            func snapshot() async throws -> SnapshotResponse { reads += 1; return trees(reads) }
        }
        let search = FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down", maxSwipes: 4)
        let top = Driver(tree(descending: false))
        let result = await StepExecutor(driver: top, isAndroid: true, tunables: RunTunables()).execute(search)
        XCTAssertEqual(top.swipes, 0, "上端で払った(引っ張って更新が走る)")
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(reason.contains("no swipe was sent: the scroll area reports it is at its top"), reason)
        XCTAssertFalse(reason.contains("already at its top"), "縮んだヘッダの上を「既に上端」と断定した: \(reason)")
        XCTAssertTrue(reason.contains("reopen the header with scrollUp()"), reason)
        XCTAssertFalse(reason.contains("nothing moved"), "払っていないのに「何も動かなかった」と言った: \(reason)")
        // 上限1本でも払わずに止めた回として言う(上限を使い切った回に化けない)
        var once = search; once.maxSwipes = 1
        let single = await StepExecutor(driver: Driver(tree(descending: false)), isAndroid: true, tunables: RunTunables()).execute(once)
        guard case .failed(let onceReason) = single.status else { return XCTFail("\(single.status)") }
        XCTAssertTrue(onceReason.contains("no swipe was sent"), onceReason)
        // 対象が木にある(画面の外)回は上端の近道で諦めない(この形は近道より前の寄せが払う。近道の `traced == nil` は覆われた対象の段の見張りで、単体で届く形は無い)
        var aboveTree = tree(descending: false)
        aboveTree.elements.append(el(30, depth: 2, 2700, id: "above"))
        let above = Driver(aboveTree)
        _ = await StepExecutor(driver: above, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "above"), direction: "down", maxSwipes: 2))
        XCTAssertGreaterThan(above.swipes, 0, "木にある対象を払わずに諦めた")
        // 待ち(exist 等の既定の待ち)の間は払わずに読み直し、遅れて載った行を見つける
        let lateTree: (Int) -> SnapshotResponse = { [self] n in
            var t = tree(descending: false)
            if n > 6 { t.elements.append(el(30, depth: 2, 1700, id: "late")) }
            return t
        }
        let late = Driver(trees: lateTree)
        let lateResult = await StepExecutor(driver: late, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "late"), direction: "down", timeout: 5, maxSwipes: 4))
        XCTAssertEqual(late.swipes, 0, "待ちの間に払った")
        guard case .passed = lateResult.status else { return XCTFail("遅れて載った行を待たずに諦めた: \(lateResult.status)") }
        // 容器の外(ツールバー)に遅れて現れた対象も待ちの間に見つける(容器の中だけで比べると1度も解決せず赤だった)
        let toolbar = Driver(trees: { [self] n in var t = tree(descending: false); if n > 6 { t.elements.append(el(40, depth: 1, 200, id: "toolbar")) }; return t })
        let toolbarResult = await StepExecutor(driver: toolbar, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "toolbar"), direction: "down", timeout: 5, maxSwipes: 4))
        XCTAssertEqual(toolbar.swipes, 0, "待ちの間に払った")
        guard case .passed = toolbarResult.status else { return XCTFail("容器の外に現れた対象を待たずに諦めた: \(toolbarResult.status)") }
        // 代替セレクタ(fallbacks)だけが容器の外に遅れて現れた回も待ちの間に見つける(主のロケータだけ数えると見逃した)
        let fallbackDriver = Driver(trees: { [self] n in var t = tree(descending: false); if n > 6 { t.elements.append(el(40, depth: 1, 200, id: "toolbar")) }; return t })
        var fallbackStep = FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down", timeout: 5, maxSwipes: 4)
        fallbackStep.fallbacks = [FlowLocator(id: "toolbar")]
        let fallbackResult = await StepExecutor(driver: fallbackDriver, isAndroid: true, tunables: RunTunables()).execute(fallbackStep)
        XCTAssertEqual(fallbackDriver.swipes, 0, "待ちの間に払った")
        guard case .passedViaFallback = fallbackResult.status else { return XCTFail("代替セレクタに現れた対象を待たずに諦めた: \(fallbackResult.status)") }
        // 待ちの間に行が丸ごと入れ替わった(骨組みの行 → 本物の行)回は、払っていないので払いの移動・飛び越しと数えない
        let replacedRows = Driver(trees: { [self] n in
            var t = tree(descending: false)
            if n > 6 { t.elements = t.elements.map { var e = $0; if let id = e.identifier, id.hasPrefix("msg_") { e.identifier = "real_" + id } ; return e } }
            return t
        })
        let replacedResult = await StepExecutor(driver: replacedRows, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down", timeout: 3, maxSwipes: 4))
        XCTAssertEqual(replacedRows.swipes, 0)
        guard case .failed(let replacedReason) = replacedResult.status else { return XCTFail("\(replacedResult.status)") }
        XCTAssertFalse(replacedReason.contains("skipped past rows") || replacedReason.contains("content was replaced"), "払っていない木の変化を払いの入れ替わりと数えた: \(replacedReason)")
        XCTAssertTrue(replacedReason.contains("no swipe was sent"), replacedReason)
        // 上限1本でも、待ちで木が変わった回は払いの周回を使わずに読み直す(使うと変わった木を1度も解決せず上限で終わった)
        let lateOnce = Driver(trees: lateTree)
        let lateOnceResult = await StepExecutor(driver: lateOnce, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "late"), direction: "down", timeout: 5, maxSwipes: 1))
        guard case .passed = lateOnceResult.status else { return XCTFail("上限1本で遅れて載った行を読まずに諦めた: \(lateOnceResult.status)") }
        // 容器の中が読むたびに変わる(経過時間の文字)だけで対象が来ない回も、まだ払っていなければ近道を判定し直す(払うと引っ張って更新が走る)
        let ticking = Driver(trees: { [self] n in var t = tree(descending: false); t.elements.insert(el(41, depth: 3, 712, id: "tick\(n)"), at: 3); return t })
        let tickingResult = await StepExecutor(driver: ticking, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down", timeout: 3, maxSwipes: 4))
        XCTAssertEqual(ticking.swipes, 0, "容器の中の変化の後に上端で払った")
        guard case .failed(let tickingReason) = tickingResult.status else { return XCTFail("\(tickingResult.status)") }
        XCTAssertTrue(tickingReason.contains("no swipe was sent"), tickingReason)
        // 待ちの読み直しで木が間引かれたら近道の前提が外れる = 通常の探索(払って確かめる)へ戻す
        let truncatedLater = Driver(trees: { [self] n in var t = tree(descending: false); if n > 6 { t.truncatedCount = 5 }; return t })
        _ = await StepExecutor(driver: truncatedLater, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down", timeout: 3, maxSwipes: 2))
        XCTAssertGreaterThan(truncatedLater.swipes, 0, "間引かれた木で申告の上端のまま止めた")
        // 待ちの間に別のアプリが前面に来たら探索の最初の読みへ戻す(前面の扱いはループが持つ。起こしたアプリが分かっていれば始点が別のアプリとして断る)。
        // ここは起こしたアプリの記録が無いので、払わないことだけを見る
        let otherApp = Driver(trees: { [self] n in var t = tree(descending: false); if n > 6 { t.sessionBundleID = "other.app" }; return t })
        _ = await StepExecutor(driver: otherApp, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down", timeout: 3, maxSwipes: 2))
        XCTAssertEqual(otherApp.swipes, 0, "前面に来た別のアプリの画面を払った")
        XCTAssertGreaterThan(otherApp.reads, 7, "前面の交代で読み直しをやめた")
        // 前面の照会はアプリのままで木の持ち主だけが変わった回は、別の持ち主の木で申告の上端の近道を取らない(取ると持ち主の交代の事実なしに止まる)
        let overlay = Driver(trees: { [self] n in
            var t = tree(descending: false); if n > 6 { t.sessionBundleID = "other.app"; t.elements.append(el(50, depth: 2, 1900, id: "overlay")) }; return t })
        overlay.alwaysForeground = true
        let overlayResult = await StepExecutor(driver: overlay, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down", timeout: 3, maxSwipes: 2))
        guard case .failed(let overlayReason) = overlayResult.status else { return XCTFail("\(overlayResult.status)") }
        XCTAssertTrue(overlayReason.contains("the screen's owner changed to other.app"), overlayReason)
        // 起こしたアプリが分かっているとき、待ちの間に別のアプリが前面に来ても「探索の始めから別のアプリの画面だった」とは言わない
        // (待ちから戻った周回で最初の読みの準備をやり直すと、始点の断りが入れ替わった木で立った)
        let launchedApp = Driver(trees: { [self] n in var t = tree(descending: false); if n > 6 { t.sessionBundleID = "other.app" }; return t })
        let launchedExecutor = StepExecutor(driver: launchedApp, isAndroid: true, tunables: RunTunables())
        launchedExecutor.launchedBundleID = "app"
        let launchedResult = await launchedExecutor
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down", timeout: 3, maxSwipes: 2))
        XCTAssertEqual(launchedApp.swipes, 0, "前面に来た別のアプリの画面を払った")
        if case .failed(let reason) = launchedResult.status {
            XCTAssertFalse(reason.contains("the screen before the search belongs to"), "始点の断りを入れ替わった木で立てた: \(reason)")
        }
        let chat = Driver(tree(descending: true))
        _ = await StepExecutor(driver: chat, isAndroid: true, tunables: RunTunables()).execute(search)
        XCTAssertGreaterThan(chat.swipes, 0, "反転チャットで過去の行へ払わなかった")
    }

    func testAscendingRowsStillUseTheDeclaration() {
        XCTAssertTrue(DeclaredScrollEdge.declaredAtEdge(step: step, in: tree(descending: false), finger: .down),
                      "通常の並びの容器まで近道を止めた(引っ張って更新の一覧で確かめの1本が更新に化ける)")
    }
}
