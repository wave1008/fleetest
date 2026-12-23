// 申告の無い iOS の木(XCUITest)で、探索の始めにあったシートの暗幕が払いの後に消えたら、裏で見つけた要素を押さずに止める(DR-331)。
// 枠は xcuitest モードの E2EX-CMP のボトムシートで採った実物(縦: 暗幕 0,0 402x437・横: 0,0 874x402)。
// 破ると: 探索の払いがシートを閉じ、裏の対象を押して注記なしの緑(OI-786 の CMP の形)
import XCTest
@testable import FTCore

final class SheetScrimTests: XCTestCase {
    private let portrait = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let landscape = FTRect(x: 0, y: 0, width: 874, height: 402)

    private func el(_ ref: Int, _ type: String, _ id: String?, _ f: FTRect, scrollable: Bool = false) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true, frame: f, depth: 1)
        if scrollable { e.scrollable = true }
        return e
    }
    private func snap(_ elements: [ElementInfo], _ screen: FTRect) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }
    private var page: ElementInfo { el(1, "scrollView", nil, portrait, scrollable: true) }
    private var scrim: ElementInfo { el(30, "button", nil, FTRect(x: 0, y: 0, width: 402, height: 437)) }
    private var sheetRows: [ElementInfo] {
        [el(2, "button", nil, FTRect(x: 177, y: 437, width: 48, height: 48)),
         el(3, "staticText", "txt_sheet_title", FTRect(x: 16, y: 501, width: 108, height: 24)),
         el(4, "button", "row_sheet_00", FTRect(x: 16, y: 573, width: 370, height: 56))]
    }

    func testPortraitScrimAboveTheSheetIsFound() {
        XCTAssertEqual(SheetScrim.find(in: snap([page] + sheetRows + [scrim], portrait))?.ref, 30)
    }

    func testLandscapeFullScreenScrimAfterTheSheetIsFound() {
        let land = el(1, "scrollView", nil, landscape, scrollable: true)
        let rows = [el(2, "button", nil, FTRect(x: 413, y: 201, width: 48, height: 48)),
                    el(4, "button", "row_sheet_00", FTRect(x: 133, y: 337, width: 608, height: 56))]
        let full = el(30, "button", nil, landscape)
        XCTAssertEqual(SheetScrim.find(in: snap([land] + rows + [full], landscape))?.ref, 30)
    }

    /// 暗幕でない形: 上端の幅いっぱいのボタンの上に別の要素(ナビゲーションバー)・中に子・木の順で後ろに中身を持つ全面の入れ物・低いバー・送れる容器
    func testShapesThatAreNotAScrimAreNotFound() {
        let back = el(5, "button", "btn_back", FTRect(x: 16, y: 78, width: 74, height: 48))
        XCTAssertNil(SheetScrim.find(in: snap([page, back] + sheetRows + [scrim], portrait)), "暗幕の下端より上に別の要素")
        let child = el(31, "staticText", "hero_caption", FTRect(x: 16, y: 300, width: 200, height: 24))
        XCTAssertNil(SheetScrim.find(in: snap([page] + sheetRows + [scrim, child], portrait)), "枠の中に子")
        let wrapper = el(32, "button", nil, portrait)
        XCTAssertNil(SheetScrim.find(in: snap([wrapper] + sheetRows, portrait)), "全面の押せる入れ物の後ろに中身")
        let bar = el(33, "button", nil, FTRect(x: 0, y: 0, width: 402, height: 100))
        XCTAssertNil(SheetScrim.find(in: snap([page, bar] + sheetRows, portrait)), "高さが下限未満の上端のバー")
        let scroller = el(34, "button", nil, FTRect(x: 0, y: 0, width: 402, height: 437), scrollable: true)
        XCTAssertNil(SheetScrim.find(in: snap([page] + sheetRows + [scroller], portrait)), "送れる容器")
    }

    /// シートの中を送った後の木(xcuitest の E2EX-CMP で採った形): 一覧の上へ流れた行が暗幕の下端より上から始まり形A は崩れるが、同じ暗幕が残っている
    func testScrimPersistsWhileRowsScrolledAboveItsBottomStayInTheTree() {
        let start = el(30, "button", "シートを閉じる", FTRect(x: 0, y: 0, width: 402, height: 437))
        let continued = [page, el(2, "button", nil, FTRect(x: 177, y: 368, width: 48, height: 48)),
                     el(8, "button", "row_sheet_08", FTRect(x: 16, y: 319, width: 370, height: 56)),
                     el(9, "button", "row_sheet_09", FTRect(x: 16, y: 375, width: 370, height: 56)),
                     el(31, "button", "シートを閉じる", FTRect(x: 0, y: 0, width: 402, height: 368))]
        XCTAssertEqual(SheetScrim.find(in: snap(continued, portrait))?.ref, 31, "下端より下へ続く並び")
        let after = continued.filter { $0.ref != 9 }
        XCTAssertNil(SheetScrim.find(in: snap(after, portrait)), "前提: 形A は崩れる")
        XCTAssertTrue(SheetScrim.persists(start, in: snap(after, portrait)))
        let closed = [page, el(10, "button", "btn_behind", FTRect(x: 16, y: 120, width: 370, height: 44))]
        XCTAssertFalse(SheetScrim.persists(start, in: snap(closed, portrait)), "シートが閉じた")
        let unlabeled = el(30, "button", nil, FTRect(x: 0, y: 0, width: 402, height: 437))
        XCTAssertFalse(SheetScrim.persists(unlabeled, in: snap(after.filter { $0.ref != 31 } + [el(31, "button", nil, FTRect(x: 0, y: 0, width: 402, height: 368))], portrait)),
                       "ラベルの無い暗幕は形だけで見る")
    }

    /// 中を送った後に始めた探索(xcuitest の E2EX-CMP で採った形): 切り取られない行が暗幕の下端より上へはみ出していても見つける
    func testScrimIsFoundWhenARowRunPokesAboveItsBottom() {
        func row(_ ref: Int, y: Double, width: Double = 370) -> ElementInfo {
            el(ref, "button", "row_\(ref)", FTRect(x: 16, y: y, width: width, height: 56))
        }
        let cover = el(30, "button", nil, FTRect(x: 0, y: 0, width: 402, height: 368))
        let handle = el(2, "button", nil, FTRect(x: 177, y: 368, width: 48, height: 48))
        XCTAssertEqual(SheetScrim.find(in: snap([page, handle, row(12, y: 323), row(13, y: 379), cover], portrait))?.ref, 30)
        XCTAssertNil(SheetScrim.find(in: snap([page, handle, row(12, y: 323), cover], portrait)), "下へ続く行が無い")
        XCTAssertNil(SheetScrim.find(in: snap([page, handle, row(12, y: 323), row(13, y: 400), cover], portrait)), "隙間がある")
        XCTAssertNil(SheetScrim.find(in: snap([page, handle, row(12, y: 323, width: 300), row(13, y: 379), cover], portrait)), "幅が違う")
    }

    // MARK: - 探索

    private func run(_ driver: FakeAppDriver, target: String) async -> StepOutcome {
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        return await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: target), direction: "down", maxSwipes: 3,
                                               occlusionGuard: false))
    }

    /// 払いがシートを閉じ、裏に対象が現れた = 押さずに止める
    func testSheetClosedByASwipeStopsTheSearch() async {
        let behind = [page, el(10, "staticText", "txt_screen_title", FTRect(x: 90, y: 90, width: 200, height: 24)),
                      el(11, "button", "btn_behind", FTRect(x: 16, y: 500, width: 370, height: 44))]
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[page] + sheetRows + [scrim], behind])
        let outcome = await run(driver, target: "btn_behind")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("a sheet's dimmed background at"), message.description)
        XCTAssertTrue(message.description.contains("it was gone, so the search stopped"), message.description)
        XCTAssertFalse(driver.log.entries.contains { $0.hasPrefix("primary.tap") }, "裏を押した")
    }

    /// 反例: シートの中を払って暗幕が残ったまま見つけたら押す(E2EX-CMP の `tap("#row_sheet_25", scroll: .down)`)
    func testSheetThatStaysOpenKeepsTheSearchGoing() async {
        let later = [page, el(2, "button", nil, FTRect(x: 177, y: 368, width: 48, height: 48)),
                     el(25, "button", "row_sheet_25", FTRect(x: 16, y: 611, width: 370, height: 56)),
                     el(30, "button", nil, FTRect(x: 0, y: 0, width: 402, height: 368))]
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[page] + sheetRows + [scrim], later])
        let outcome = await run(driver, target: "row_sheet_25")
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(driver.log.entries.contains { $0.hasPrefix("primary.tap") })
    }
}
