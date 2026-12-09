import XCTest
@testable import FTCore

/// 探索の失敗文の添え書き(横の棚・同じ軸の容器が複数・幕の上から払った回)が、事実と食い違う案内を出さないこと
final class SearchFailureTextHintsTests: XCTestCase {
    private func result(moved: Bool = true) -> StepExecutor.ScrollSearchResult {
        StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0,
                                        swipes: 2, stoppedUnmoving: true, contentEverMoved: moved)
    }

    private let step = FlowStep(action: "tap", locator: FlowLocator(id: "card_5_04"), direction: "up")

    private func message(_ r: StepExecutor.ScrollSearchResult) -> String {
        StepExecutor.scrollNotFoundMessage(step, r, defaultMaxSwipes: 8)
    }

    // MARK: 横の棚の案内(縦の探索)

    func testVerticalSearchFailureNamesTheShelves() {
        var r = result()
        r.horizontalShelves = ["#shelf_0", "#shelf_1"]
        let text = message(r)
        XCTAssertTrue(text.contains("withScrollRight(scrollFrame: <that shelf>)"), text)
        XCTAssertTrue(text.contains("#shelf_0"), text)
    }

    /// 縦の探索の終わりの読みで、子が縁をまたぐ横の棚を結果へ載せる(`recordSameAxisAreas`)。横の探索では載せない
    func testVerticalSearchEndRecordsTheOverflowingShelves() {
        func el(_ ref: Int, _ id: String, _ frame: FTRect, scrollable: Bool = false, depth: Int) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: "view", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true, frame: frame, depth: depth)
            if scrollable { e.scrollable = true }
            return e
        }
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        let tree = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [
            el(1, "list_nested", FTRect(x: 0, y: 100, width: 400, height: 700), scrollable: true, depth: 0),
            el(2, "shelf_0", FTRect(x: 16, y: 200, width: 370, height: 120), scrollable: true, depth: 1),
            el(3, "card_0_00", FTRect(x: 16, y: 200, width: 140, height: 120), depth: 2),
            el(4, "card_0_02", FTRect(x: 312, y: 200, width: 140, height: 120), depth: 2),
        ], truncatedCount: 0)
        let executor = StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog(), snapshotElements: []), releasesScrollTouch: true,
                                    isAndroid: false, tunables: RunTunables())
        var vertical = result()
        executor.recordSameAxisAreas(&vertical, step: step, snapshot: tree, vertical: true, swept: nil)
        XCTAssertEqual(vertical.horizontalShelves, ["#shelf_0"])
        var horizontal = result()
        executor.recordSameAxisAreas(&horizontal, step: step, snapshot: tree, vertical: false, swept: nil)
        XCTAssertEqual(horizontal.horizontalShelves, [])
    }

    func testShelfHintIsSilentWhenThereIsNoShelfOrACoverOrAnotherAxis() {
        XCTAssertFalse(message(result()).contains("withScrollRight"))
        var r = result()
        r.horizontalShelves = ["#shelf_0"]
        r.coverHint = " — a modal is open"
        XCTAssertFalse(message(r).contains("shelf that scrolls sideways"), "覆いが開いている回は覆いの案内だけ")
        r.coverHint = nil
        r.scrollFrameOtherAxis = true
        XCTAssertFalse(message(r).contains("shelf that scrolls sideways"), "横の容器を渡した回は軸の案内が言う")
        r.scrollFrameOtherAxis = false
        r.searchedVertically = false
        XCTAssertFalse(message(r).contains("shelf that scrolls sideways"), "横の探索には言わない")
    }

    // MARK: 縦の一覧の案内(横の探索)

    private func horizontalMiss(list: Bool = true) -> StepExecutor.ScrollSearchResult {
        var r = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 2,
                                                stoppedUnmoving: true, contentEverMoved: false)
        r.searchedVertically = false
        r.verticalListOverflows = list
        r.verticalListSelector = list ? "#list_rows" : nil
        return r
    }

    private let rowStep = FlowStep(action: "tap", locator: FlowLocator(id: "row_30"), direction: "left")

    func testHorizontalSearchFailureNamesTheOverflowingVerticalList() {
        let text = StepExecutor.scrollNotFoundMessage(rowStep, horizontalMiss(), defaultMaxSwipes: 8)
        XCTAssertTrue(text.contains("row of the vertical list (\"#list_rows\"), search with scroll: .down (or .up)"), text)
    }

    func testVerticalListHintIsSilentWhenTheListFitsOrOtherFactsApply() {
        func text(_ r: StepExecutor.ScrollSearchResult) -> String { StepExecutor.scrollNotFoundMessage(rowStep, r, defaultMaxSwipes: 8) }
        XCTAssertFalse(text(horizontalMiss(list: false)).contains("vertical list"), "収まる一覧には言わない")
        var vertical = horizontalMiss()
        vertical.searchedVertically = true
        XCTAssertFalse(text(vertical).contains("vertical list"), "縦の探索には言わない")
        var covered = horizontalMiss()
        covered.coverHint = " — a modal is open"
        XCTAssertFalse(text(covered).contains("vertical list"), "覆いの案内がある回は言わない")
        var moved = horizontalMiss()
        moved.contentEverMoved = true
        XCTAssertFalse(text(moved).contains("vertical list"), "横へ動いた回は言わない")
    }

    /// 横の探索の終わりの読みで、縁をはみ出す縦の一覧を結果へ載せる。縦の探索では載せない
    func testHorizontalSearchEndRecordsTheOverflowingVerticalList() {
        var list = el(1, FTRect(x: 0, y: 100, width: 400, height: 600), id: "list_rows", scrollable: true, depth: 0)
        list.scrollActions = ["down"]
        let tree = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: [list, el(2, FTRect(x: 0, y: 100, width: 400, height: 50), id: "row_01", depth: 1)],
                                    truncatedCount: 0)
        let executor = StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog(), snapshotElements: []), releasesScrollTouch: true,
                                    isAndroid: false, tunables: RunTunables())
        var horizontal = result()
        executor.recordSameAxisAreas(&horizontal, step: rowStep, snapshot: tree, vertical: false, swept: nil)
        XCTAssertTrue(horizontal.verticalListOverflows)
        XCTAssertEqual(horizontal.verticalListSelector, "#list_rows")
        var vertical = result()
        executor.recordSameAxisAreas(&vertical, step: rowStep, snapshot: tree, vertical: true, swept: nil)
        XCTAssertFalse(vertical.verticalListOverflows)
    }

    private func el(_ ref: Int, _ f: FTRect, id: String, scrollable: Bool = false, depth: Int) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "other", identifier: id, label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: f, depth: depth)
        e.scrollable = scrollable ? true : nil
        return e
    }

    /// 横向きの縦の一覧(幅 > 高さで縦横比が横と読む)は、中に横の棚が居るなら棚として挙げない
    func testOuterVerticalListIsNotNamedAsAShelfWhenAnInnerShelfQualifies() {
        var outer = el(1, FTRect(x: 0, y: 50, width: 874, height: 260), id: "list_nested", scrollable: true, depth: 0)
        outer.scrollExtent = ScrollExtent(offsetX: 0, offsetY: 0, contentWidth: 1000, contentHeight: 900, visibleWidth: 874, visibleHeight: 260)
        let shelf = el(2, FTRect(x: 16, y: 80, width: 370, height: 150), id: "shelf_1", scrollable: true, depth: 1)
        let cardA = el(3, FTRect(x: 16, y: 80, width: 150, height: 150), id: "card_1_00", depth: 2)
        let cardB = el(4, FTRect(x: 180, y: 100, width: 260, height: 150), id: "card_1_01", depth: 2)
        let snap = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402),
                                    elements: [outer, shelf, cardA, cardB], truncatedCount: 0)
        XCTAssertEqual(StepExecutor.horizontalOverflowingShelves(in: snap), ["#shelf_1"])
        // 内側の棚が縁をまたがなければ、外側も縁をまたがない限り何も挙げない(従来どおり)
        var plain = snap
        plain.elements[3].frame = FTRect(x: 180, y: 100, width: 100, height: 150)
        plain.elements[0].scrollExtent?.contentWidth = 874
        XCTAssertEqual(StepExecutor.horizontalOverflowingShelves(in: plain), [])
    }

    // MARK: 同じ軸の容器が複数

    func testMultiAreaHintDoesNotContradictNothingMovedNorPointAtAModal() {
        var r = result(moved: false)
        r.sameAxisAreas = 2
        let text = StepExecutor.multiAreaHint(r, takesScrollFrame: false, withScrollBlock: "withScrollDown") ?? ""
        XCTAssertTrue(text.contains("no swipe moved any of them"), text)
        XCTAssertFalse(text.contains("moved only one"), text)
        r.contentEverMoved = true
        XCTAssertTrue((StepExecutor.multiAreaHint(r, takesScrollFrame: false, withScrollBlock: "withScrollDown") ?? "").contains("moved only one"))
        r.coverHint = " — a modal view is open"
        XCTAssertNil(StepExecutor.multiAreaHint(r, takesScrollFrame: false, withScrollBlock: "withScrollDown"),
                     "前面のモーダルの申告がある木では、中の容器の名指しを案内しない")
    }

    // MARK: 幕の上から払った探索

    func testScrimStartDoesNotSayDismissedWhileTheScrimIsStillOnScreen() {
        var r = result()
        r.startedOnScrim = "clickable \"Dismiss\""
        XCTAssertTrue(message(r).contains("may have dismissed a sheet or dialog"))
        r.scrimStillOnScreen = true
        let text = message(r)
        XCTAssertFalse(text.contains("may have dismissed"), text)
        XCTAssertFalse(text.contains("reopen"), text)
        XCTAssertTrue(text.contains("nothing was dismissed"), text)
        XCTAssertTrue(text.contains("close the sheet or dialog first"), text)
    }
}
