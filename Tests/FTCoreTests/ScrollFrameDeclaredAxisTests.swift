// 名指しの容器(scrollFrame:)がブリッジの申告(Android の scrollAxis)で別の軸にしか動かないなら、1本も払わずに断る(
// 縦の払いが横のカルーセルの項目を選んだ。木の形は E2E-Android の `#carousel_tags` 48,2355 1184x180 の実測)
import XCTest
@testable import FTCore

final class ScrollFrameDeclaredAxisTests: XCTestCase {
    private func el(_ ref: Int, depth: Int, _ frame: FTRect, id: String? = nil, scrollable: Bool? = nil, axis: String? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: scrollable == true ? "scrollView" : "button", identifier: id, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: depth, scrollable: scrollable,
                    scrollActions: scrollable == true ? ["forward"] : nil, scrollAxis: axis)
    }

    private func tree(axis: String?, innerAxis: String?? = .none) -> SnapshotResponse {
        var elements = [el(1, depth: 1, FTRect(x: 48, y: 2355, width: 1184, height: 180), id: "carousel_tags", scrollable: true, axis: axis)]
        for i in 0..<3 { elements.append(el(10 + i, depth: 2, FTRect(x: 48 + Double(i) * 360, y: 2355, width: 360, height: 168), id: "tag_0\(i)")) }
        if case .some(let inner) = innerAxis {
            elements.append(el(20, depth: 2, FTRect(x: 900, y: 2355, width: 300, height: 180), scrollable: true, axis: inner))
        }
        return SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                elements: elements, truncatedCount: 0)
    }

    /// DR-283: 1行目は事実(軸の申告)だけ・対処(軸に沿って探す・別の領域を名指す)は次の行
    func testRefusalStatesTheFactFirstAndTheRemedyOnTheNextLine() throws {
        let horizontal = tree(axis: "horizontal")
        let step = FlowStep(action: "scroll", direction: "up", scrollFrame: FlowLocator(id: "carousel_tags"))
        let text = try XCTUnwrap(StepExecutor.declaredOtherAxisRefusal(step: step, in: horizontal, vertical: true))
        let lines = text.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2, text)
        XCTAssertTrue(lines[0].contains("reports it scrolls only horizontally"), text)
        XCTAssertFalse(lines[0].contains("scrollFrame:"), "対処は次の行: \(text)")
        XCTAssertTrue(lines[1].contains("name the area that scrolls vertically with scrollFrame:"), text)
    }

    func testJudgment() {
        let horizontal = tree(axis: "horizontal")
        XCTAssertTrue(ContainerGeometry.declaresOnlyOtherAxis(horizontal.elements[0], in: horizontal.elements, vertical: true))
        XCTAssertFalse(ContainerGeometry.declaresOnlyOtherAxis(horizontal.elements[0], in: horizontal.elements, vertical: false), "同じ軸")
        var truncated = tree(axis: "horizontal"); truncated.truncatedCount = 3
        XCTAssertNil(DeclaredScrollEdge.namedContainerOnOtherAxis(step: FlowStep(action: "scroll", direction: "up", scrollFrame: carousel),
                                                                  in: truncated, vertical: true), "間引かれた木は中の容器を落としうる")
        XCTAssertNotNil(DeclaredScrollEdge.namedContainerOnOtherAxis(step: FlowStep(action: "scroll", direction: "up", scrollFrame: carousel),
                                                                     in: horizontal, vertical: true))
        var page = tree(axis: "horizontal"); page.elements[0].type = "webView"
        XCTAssertNil(DeclaredScrollEdge.namedContainerOnOtherAxis(step: FlowStep(action: "scroll", direction: "up", scrollFrame: carousel),
                                                                  in: page, vertical: true), "WebView の中身は自前のタッチで動きうる")
        let undeclared = tree(axis: nil)
        XCTAssertFalse(ContainerGeometry.declaresOnlyOtherAxis(undeclared.elements[0], in: undeclared.elements, vertical: true),
                       "申告の無い容器は並びから推さない")
        let nestedVertical = tree(axis: "horizontal", innerAxis: "vertical")
        XCTAssertFalse(ContainerGeometry.declaresOnlyOtherAxis(nestedVertical.elements[0], in: nestedVertical.elements, vertical: true),
                       "中に縦の容器がある")
        let nestedUnknown = tree(axis: "horizontal", innerAxis: .some(nil))
        XCTAssertFalse(ContainerGeometry.declaresOnlyOtherAxis(nestedUnknown.elements[0], in: nestedUnknown.elements, vertical: true),
                       "中に軸の分からない容器がある")
    }

    final class Driver: AppDriver {
        let tree: SnapshotResponse
        private(set) var swipes = 0
        init(_ tree: SnapshotResponse) { self.tree = tree }
        func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func terminate() async throws {}
        func screenshot() async throws -> Data { Data() }
        func type(ref: Int?, text: String) async throws {}
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1 }
        func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipes += 1 }
        func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws { swipes += 1 }
        func snapshot() async throws -> SnapshotResponse { tree }
    }

    private let carousel = FlowLocator(id: "carousel_tags")

    func testSearchExistAndNotExistRefuseWithoutSwiping() async {
        for step in [FlowStep(action: "scrollTo", locator: FlowLocator(id: "tag_19"), direction: "down", maxSwipes: 4, scrollFrame: carousel),
                     FlowStep(assert: "notExists", locator: FlowLocator(id: "tag_19"), direction: "down", timeout: 0, maxSwipes: 4, scrollFrame: carousel)] {
            let driver = Driver(tree(axis: "horizontal"))
            let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step)
            XCTAssertEqual(driver.swipes, 0, "横と申告した容器を縦に払った: \(step.assert ?? step.action ?? "")")
            guard case .failed(let reason) = result.status else { XCTFail("\(result.status)"); continue }
            XCTAssertTrue(reason.contains("reports it scrolls only horizontally"), reason)
            XCTAssertTrue(reason.contains(step.action == "scrollTo" ? "direction: .left / .right" : "scroll: .left / .right"), reason)
        }
        // 申告の無い容器(iOS・旧ブリッジ)は従来どおり払う
        let undeclared = Driver(tree(axis: nil))
        _ = await StepExecutor(driver: undeclared, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "tag_19"), direction: "down", maxSwipes: 2, scrollFrame: carousel))
        XCTAssertGreaterThan(undeclared.swipes, 0)
        // 同じ軸(横)の探索は払う
        let along = Driver(tree(axis: "horizontal"))
        _ = await StepExecutor(driver: along, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "tag_19"), direction: "left", maxSwipes: 2, scrollFrame: carousel))
        XCTAssertGreaterThan(along.swipes, 0)
    }

    /// 対象が容器の縁で見切れていても、別の軸と申告した容器へ寄せ(見切れの戻し・縁の押し込み)を撃たない
    func testClippedTargetGetsNoRecoverySwipe() async {
        var clipped = tree(axis: "horizontal")
        clipped.elements.append(el(30, depth: 2, FTRect(x: 48, y: 2470, width: 360, height: 168), id: "tag_clipped"))
        // 縁に付いた薄い項目(見えている厚みが押せる大きさ未満 = 縁の押し込みの対象)。上下どちらの縁も
        clipped.elements.append(el(31, depth: 2, FTRect(x: 408, y: 2355, width: 360, height: 40), id: "tag_edge_top"))
        clipped.elements.append(el(32, depth: 2, FTRect(x: 768, y: 2495, width: 360, height: 40), id: "tag_edge_bottom"))
        for id in ["tag_clipped", "tag_edge_top", "tag_edge_bottom"] {
            let driver = Driver(clipped)
            _ = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
                .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: id), direction: "down", maxSwipes: 4, scrollFrame: carousel))
            XCTAssertEqual(driver.swipes, 0, "横と申告した容器へ縦の寄せを撃った: \(id)")
        }
    }

    /// 端送り(scrollToTop)も撃たずに断る(申告の端の近道が横の容器の forward だけの申告を縦の上端と読んで緑にしない)
    func testScrollToEdgeRefusesWithoutSwiping() async {
        let driver = Driver(tree(axis: "horizontal"))
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scrollToEdge", direction: "down", maxSwipes: 3, scrollFrame: carousel))
        XCTAssertEqual(driver.swipes, 0)
        guard case .failed(let reason) = result.status else { return XCTFail("横の容器の縦の端送りが通った: \(result.status)") }
        XCTAssertTrue(reason.hasPrefix("swipe not sent: the scrollFrame"), reason)
    }

    /// 枠なしの端の容器の解決も Android の申告(`scrollAxis`)で別の軸の容器を外す(汎用の forward だけの横の RecyclerView が画面中央にある)
    func testUnframedContainerSkipsTheOtherAxisByScrollAxis() {
        let list = el(1, depth: 1, FTRect(x: 0, y: 200, width: 1280, height: 2400), id: "list", scrollable: true, axis: "vertical")
        let chips = el(2, depth: 2, FTRect(x: 0, y: 1300, width: 1280, height: 200), id: "chips", scrollable: true, axis: "horizontal")
        let snapshot = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                        elements: [list, chips], truncatedCount: 0)
        let step = FlowStep(action: "scrollToTop")
        XCTAssertEqual(DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: true)?.ref, 1)
        XCTAssertEqual(DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: false)?.ref, 2)
    }

    /// scrollDown(scrollFrame:)・ft_swipe(scrollFrame:)の直接の送りも撃たずに断る
    func testDirectScrollRefusesWithoutSwiping() async {
        let driver = Driver(tree(axis: "horizontal"))
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "scroll", direction: "up", maxSwipes: 1, scrollFrame: carousel))
        XCTAssertEqual(driver.swipes, 0)
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(reason.hasPrefix("swipe not sent: the scrollFrame"), reason)
        XCTAssertTrue(reason.contains("\nSwipe it horizontally"), reason)
    }

    /// 断りは対象を探していない: select は空要素の skipped(緑)にせず失敗にする
    func testSelectFailsInsteadOfReturningAnEmptyElement() async {
        let driver = Driver(tree(axis: "horizontal"))
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "select", locator: FlowLocator(id: "tag_19"), direction: "down", timeout: 0, maxSwipes: 2, scrollFrame: carousel))
        XCTAssertEqual(driver.swipes, 0)
        guard case .failed(let reason) = result.status else { return XCTFail("断りが select の空要素(緑)になった: \(result.status)") }
        XCTAssertTrue(reason.contains("reports it scrolls only horizontally"), reason)
    }

    /// flick*(scrollFrame:)も撃たずに断る
    func testFlickRefusesWithoutSwiping() async {
        let driver = Driver(tree(axis: "horizontal"))
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "flick", direction: "bottomToTop", maxSwipes: 1, scrollFrame: carousel))
        XCTAssertEqual(driver.swipes, 0)
        guard case .failed(let reason) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(reason.hasPrefix("flick not sent: the scrollFrame"), reason)
    }

    /// 枠で名指した容器(scrollFrameRect)に同じ枠の容器が複数(横のページャと縦の一覧)あれば、払う軸を申告する方を採る
    func testRectResolutionPrefersTheSameFrameOnTheSwipeAxis() {
        let frame = FTRect(x: 0, y: 400, width: 1280, height: 2000)
        let pager = el(1, depth: 1, frame, scrollable: true, axis: "horizontal")
        let list = el(2, depth: 2, frame, scrollable: true, axis: "vertical")
        let snapshot = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                        elements: [pager, list], truncatedCount: 0)
        var step = FlowStep(action: "scroll", direction: "up")
        step.scrollFrameRect = frame
        XCTAssertEqual(DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: true)?.ref, 2)
        XCTAssertEqual(DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: false)?.ref, 1)
        XCTAssertEqual(DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot)?.ref, 1, "軸の無い呼び手は先頭")
    }

    /// 横のカルーセルの項目を scrollFrame に渡した縦の探索は、項目を包む Android の申告で横の容器ではなく外側の縦の一覧へ切り替える
    func testEnclosingScrollableSkipsTheOtherAxisByScrollAxis() {
        let list = el(1, depth: 1, FTRect(x: 0, y: 200, width: 1280, height: 2400), id: "list", scrollable: true, axis: "vertical")
        let carousel = el(2, depth: 2, FTRect(x: 0, y: 1200, width: 1280, height: 220), id: "carousel", scrollable: true, axis: "horizontal")
        let item = el(3, depth: 3, FTRect(x: 24, y: 1210, width: 360, height: 200), id: "item")
        XCTAssertEqual(ScrollFrameResolution.enclosingScrollable(of: item, in: [list, carousel, item], vertical: true)?.ref, 1)
    }

    /// 枠なしの端送りの比べる領域も Android の申告で別の軸の容器を外す(端の判定 `declaredAtEdge` と同じ容器を比べる)
    func testEdgeContentRegionSkipsTheOtherAxisByScrollAxis() {
        let list = el(1, depth: 1, FTRect(x: 0, y: 200, width: 1280, height: 2400), id: "list", scrollable: true, axis: "vertical")
        let chips = el(2, depth: 2, FTRect(x: 0, y: 1300, width: 1280, height: 200), id: "chips", scrollable: true, axis: "horizontal")
        let snapshot = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                        elements: [list, chips], truncatedCount: 0)
        let executor = StepExecutor(driver: Driver(snapshot), isAndroid: true, tunables: RunTunables())
        XCTAssertEqual(executor.edgeContentRegion(step: FlowStep(action: "scrollToEdge", direction: "up"), in: snapshot), list.frame)
        XCTAssertEqual(executor.edgeContentRegion(step: FlowStep(action: "scrollToEdge", direction: "left"), in: snapshot), chips.frame)
    }

    /// 同じ指定が複数に当たる(汎用の forward だけの RecyclerView が並ぶ)とき、先頭が別の軸と申告し、払う軸と申告する一致があればそちらを採る
    func testResolutionMovesToTheMatchDeclaringTheSwipeAxis() {
        let first = el(1, depth: 1, FTRect(x: 0, y: 200, width: 1280, height: 160), id: "recycler_view", scrollable: true, axis: "horizontal")
        let second = el(2, depth: 1, FTRect(x: 0, y: 400, width: 1280, height: 2000), id: "recycler_view", scrollable: true, axis: "vertical")
        let snapshot = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                        elements: [first, second], truncatedCount: 0)
        XCTAssertEqual(ScrollFrameResolution.resolve(FlowLocator(id: "recycler_view"), in: snapshot, vertical: true)?.ref, 2)
        XCTAssertEqual(ScrollFrameResolution.resolve(FlowLocator(id: "recycler_view"), in: snapshot, vertical: false)?.ref, 1)
    }
}
