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
        XCTAssertFalse(StepExecutor.declaredAtEdge(step: step, in: tree(descending: true), finger: .down),
                       "行が逆順の容器の申告だけで上端と確定した(RN の反転一覧は申告が鏡映)")
    }

    /// 探索の上端の近道(上端で払うと引っ張って更新が走る)は Android・先頭側・行が読みの順に増える容器だけ
    func testSearchStopsAtTheDeclaredTopOnlyForAscendingRowsOnAndroid() {
        let search = FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down")
        XCTAssertTrue(StepExecutor.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: tree(descending: false), finger: .down))
        XCTAssertFalse(StepExecutor.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: tree(descending: true), finger: .down),
                       "反転チャット(行が降順)")
        XCTAssertFalse(StepExecutor.searchStartsAtDeclaredTop(isAndroid: false, step: search, in: tree(descending: false), finger: .down), "iOS")
        XCTAssertFalse(StepExecutor.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: tree(descending: false), finger: .up),
                       "末尾側は払って確かめる")
        var truncated = tree(descending: false); truncated.truncatedCount = 3
        XCTAssertFalse(StepExecutor.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: truncated, finger: .down), "間引かれた木")
        var keyboard = tree(descending: false); keyboard.keyboardFrame = FTRect(x: 0, y: 1800, width: 1280, height: 1056)
        XCTAssertFalse(StepExecutor.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: keyboard, finger: .down), "キーボード")
        var twoLists = tree(descending: false)
        twoLists.elements.append(ElementInfo(ref: 99, type: "scrollView", identifier: "list_side", label: nil, value: nil, placeholder: nil,
            enabled: true, frame: FTRect(x: 0, y: 2700, width: 1280, height: 150), depth: 1, scrollable: true, scrollActions: ["down", "up"]))
        XCTAssertFalse(StepExecutor.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: twoLists, finger: .down), "同じ軸に容器が2つ")
        // 降順は declaredAtEdge が外す。順の検査が担うのは増減が混じる行と2行以下(順が分からない = 払う)
        for ys: [Double] in [[702, 1062, 882, 1242], [702, 882]] {
            var elements = [el(1, depth: 1, 0, id: "list_chat", actions: ["down"])]
            for (i, y) in ys.enumerated() { elements.append(el(10 + i, depth: 2, y)) }
            let mixed = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                         elements: elements, truncatedCount: 0)
            XCTAssertTrue(StepExecutor.declaredAtEdge(step: search, in: mixed, finger: .down), "前提: 申告では上端")
            XCTAssertFalse(StepExecutor.searchStartsAtDeclaredTop(isAndroid: true, step: search, in: mixed, finger: .down), "\(ys)")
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
            func isAppForeground(bundleID: String) async throws -> Bool { trees(max(reads, 1)).sessionBundleID == bundleID }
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
        XCTAssertTrue(reason.contains("no swipe was sent: the scroll area reports it is already at its top"), reason)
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
        let chat = Driver(tree(descending: true))
        _ = await StepExecutor(driver: chat, isAndroid: true, tunables: RunTunables()).execute(search)
        XCTAssertGreaterThan(chat.swipes, 0, "反転チャットで過去の行へ払わなかった")
    }

    func testAscendingRowsStillUseTheDeclaration() {
        XCTAssertTrue(StepExecutor.declaredAtEdge(step: step, in: tree(descending: false), finger: .down),
                      "通常の並びの容器まで近道を止めた(引っ張って更新の一覧で確かめの1本が更新に化ける)")
    }
}
