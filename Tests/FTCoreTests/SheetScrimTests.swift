// 申告の無い iOS の木(XCUITest)で、探索の始めにあったシートの暗幕が払いの後に消えたら、裏で見つけた要素を押さずに止める(DR-331)。
// 枠は xcuitest モードの E2EX-CMP のボトムシートで採った実物(縦: 暗幕 0,0 402x437・横: 0,0 874x402)。
// 破ると: 探索の払いがシートを閉じ、裏の対象を押して注記なしの緑(CMP の形)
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

    // MARK: - 払いの始点

    private let tablet = FTRect(x: 0, y: 0, width: 1032, height: 1376)
    /// iPad Pro 13 の E2EX-CMP のシート(in-app・xcuitest とも同じ枠)
    private var tabletSheet: [ElementInfo] {
        [el(1, "scrollView", nil, tablet, scrollable: true),
         el(2, "button", nil, FTRect(x: 492, y: 884, width: 48, height: 48)),
         el(3, "staticText", "txt_sheet_title", FTRect(x: 212, y: 948, width: 108, height: 24)),
         el(4, "button", "row_sheet_00", FTRect(x: 212, y: 1020, width: 608, height: 56)),
         el(5, "button", "row_sheet_06", FTRect(x: 212, y: 1356, width: 608, height: 56)),
         el(30, "button", nil, tablet)]
    }
    /// 同じくドロワー
    private var tabletDrawer: [ElementInfo] {
        [el(1, "scrollView", nil, tablet, scrollable: true),
         el(2, "button", "btn_back", FTRect(x: 4, y: 40, width: 48, height: 48)),
         el(3, "button", nil, FTRect(x: 360, y: 96, width: 672, height: 1260)),
         el(4, "button", "drawer_item_inbox", FTRect(x: 0, y: 152, width: 360, height: 56))]
    }

    func testTheSwipeStartsInsideThePanelWhenTheDefaultStartIsOnItsScrim() {
        XCTAssertEqual(SheetScrim.openPanelRegion(in: snap(tabletSheet, tablet), finger: .up), FTRect(x: 212, y: 884, width: 608, height: 492))
        XCTAssertEqual(SheetScrim.openPanelRegion(in: snap(tabletDrawer, tablet), finger: .up), FTRect(x: 0, y: 96, width: 360, height: 1260))
        XCTAssertNil(SheetScrim.openPanelRegion(in: snap(tabletSheet, tablet), finger: .left), "横の払い")
    }

    func testTheDefaultSwipeStaysWhenItAlreadyStartsOnThePanelOrThereIsNoRoom() {
        XCTAssertNil(SheetScrim.openPanelRegion(in: snap([page] + sheetRows + [el(30, "button", nil, FTRect(x: 0, y: 0, width: 402, height: 368)),
                                                                               el(31, "button", "row_x", FTRect(x: 16, y: 380, width: 370, height: 480))], portrait), finger: .up),
                     "電話の幅のシートは画面の中心が面の上")
        let phoneDrawer = [el(3, "button", nil, FTRect(x: 360, y: 96, width: 42, height: 744)),
                           el(4, "button", "drawer_item_inbox", FTRect(x: 0, y: 152, width: 360, height: 56))]
        XCTAssertNil(SheetScrim.openPanelRegion(in: snap(phoneDrawer, portrait), finger: .up), "電話のドロワー")
        let canvas = [el(1, "button", nil, FTRect(x: 0, y: 0, width: 402, height: 790)), el(2, "button", "tab", FTRect(x: 0, y: 790, width: 402, height: 84))]
        XCTAssertNil(SheetScrim.openPanelRegion(in: snap(canvas, portrait), finger: .up), "全面のキャンバスと下のタブバー")
    }

    /// 画面全体の暗幕はシートの行の手前と数えない(空打ちを省くと、慣性の残る一覧がタップを吸って行が選ばれない)。別の手前の要素は数える
    func testTheScrimDoesNotSuppressTheEmptyDragOnASheetRow() {
        let row = tabletSheet[3]
        XCTAssertTrue(EmptyDragGeometry.emptyDragIsSafe(x: 516, y: 1048, of: row, in: tabletSheet, screen: tablet))
        let floating = el(20, "button", "fab", FTRect(x: 490, y: 1020, width: 56, height: 56))
        XCTAssertFalse(EmptyDragGeometry.emptyDragIsSafe(x: 516, y: 1048, of: row, in: Array(tabletSheet.dropLast()) + [floating, tabletSheet[5]], screen: tablet))
        func suppressed(_ elements: [ElementInfo]) -> Bool {
            EmptyDragGeometry.endsInSamePressable(from: (516, 1048), to: (824, 1048), of: row, vertical: true, alongAxisMinTravel: 22,
                                                  in: elements, screen: tablet)
        }
        XCTAssertFalse(suppressed(tabletSheet), "行の外で離す空打ちは暗幕のクリックにならない")
        let bar = el(21, "button", "bar", FTRect(x: 0, y: 1020, width: 1032, height: 56))
        XCTAssertTrue(suppressed(Array(tabletSheet.dropLast()) + [bar, tabletSheet[5]]), "手前の全幅のボタン")
    }

    func testAStripWithContentOnBothSidesIsNotASideScrim() {
        let header = el(9, "staticText", "title", FTRect(x: 400, y: 50, width: 200, height: 28))
        XCTAssertNil(SheetScrim.sideScrim(in: snap(tabletDrawer + [header], tablet)), "帯の上に別の要素")
        XCTAssertNotNil(SheetScrim.sideScrim(in: snap(tabletDrawer, tablet)))
    }

    /// 動かないドロワーの中を払った後、画面いっぱいの入れ物の中央(= 外の幕)で払い直さない。電話の幅では従来どおり払い直す
    func testTheRedirectDoesNotStartOnTheScrimOfAnOpenPanel() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "up")
        func target(_ snapshot: SnapshotResponse) -> ElementInfo? {
            ContainerRedirect.target(in: snapshot, step: step, vertical: true, alreadyTried: false, contentEverMoved: false,
                                     finger: .up, liftedModal: false)
        }
        XCTAssertNil(target(snap(tabletDrawer, tablet)))
        let phone = [page, el(3, "button", nil, FTRect(x: 360, y: 96, width: 42, height: 744)),
                     el(4, "button", "drawer_item_inbox", FTRect(x: 0, y: 152, width: 360, height: 56))]
        XCTAssertEqual(target(snap(phone, portrait))?.ref, 1)
    }

    /// 配線: 端送りの払いも面の中の座標で撃たれる
    func testTheEdgeSendSwipesInsideTheSheet() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tabletSheet])
        driver.screenOverride = tablet
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        _ = await executor.execute(FlowStep(action: "scrollToEdge", direction: "up", maxSwipes: 2))
        let paths = driver.swipePaths
        XCTAssertFalse(paths.isEmpty)
        XCTAssertTrue(paths.allSatisfy { ($0?.fromY ?? 0) > 884 }, "\(paths)")
    }

    /// 配線: 下端に少しだけ出た対象の寄せも面の中から掴む(xcuitest の E2EX-CMP で採った形: 画面いっぱいの枠の中央付近 y816 から掴み、シートが閉じた)
    func testTheLeadingEdgeNudgeStartsInsideTheSheet() async {
        // 高さ 56 = 画面の下へはみ出す(見切れの寄せ)/ 20 = 見えている部分へ切り詰められる(縁の寄せ)。寄せの経路が別
        for height in [56.0, 20.0] {
            let moved = tabletSheet.filter { $0.ref != 5 && $0.ref != 4 }
                + [el(4, "button", "row_sheet_00", FTRect(x: 212, y: 990, width: 608, height: 56)),
                   el(25, "button", "row_sheet_25", FTRect(x: 212, y: 1356, width: 608, height: height))]
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tabletSheet, moved.sorted { $0.ref < $1.ref }])
            driver.screenOverride = tablet
            _ = await run(driver, target: "row_sheet_25", direction: "up")
            XCTAssertFalse(driver.dragCalls.isEmpty, "\(height): \(driver.log.entries)")
            XCTAssertTrue(driver.dragCalls.allSatisfy { $0.fromY > 884 && $0.toY > 884 }, "\(height): \(driver.dragCalls)")
        }
    }

    /// 配線: 探索の払いが面の中の座標で撃たれる
    func testTheSearchSwipesInsideTheSheet() async {
        let found = tabletSheet + [el(25, "button", "row_sheet_25", FTRect(x: 212, y: 1100, width: 608, height: 56))]
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tabletSheet, found.sorted { $0.ref < $1.ref }])
        driver.screenOverride = tablet
        _ = await run(driver, target: "row_sheet_25")
        let paths = driver.swipePaths.compactMap { $0 }
        XCTAssertFalse(paths.isEmpty)
        XCTAssertTrue(paths.allSatisfy { $0.fromY > 884 && $0.fromX > 212 && $0.fromX < 820 }, "\(paths)")
    }

    // MARK: - 探索

    private func run(_ driver: FakeAppDriver, target: String, direction: String = "down") async -> StepOutcome {
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        return await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: target), direction: direction, maxSwipes: 3,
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

    // MARK: - 幕の無い島(CMP のダイアログ・xcuitest の木)

    /// 実測の木(iPhone 18 Pro・E2E-CMP のダイアログ)
    private var dialog: [ElementInfo] {
        [el(0, "scrollView", nil, FTRect(x: 0, y: 0, width: 402, height: 874), scrollable: true),
         el(1, "staticText", "txt_dialog_title", FTRect(x: 85, y: 403, width: 232, height: 24)),
         el(2, "button", "btn_dialog_cancel", FTRect(x: 126, y: 451, width: 114, height: 48)),
         el(3, "button", "btn_dialog_ok", FTRect(x: 248, y: 451, width: 68, height: 48))]
    }

    func testTheSearchSwipesStartInsideADialogWithoutAScrim() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [dialog])
        driver.screenOverride = FTRect(x: 0, y: 0, width: 402, height: 874)
        _ = await run(driver, target: "tab_about")
        XCTAssertFalse(driver.swipePaths.isEmpty)
        XCTAssertTrue(driver.swipePaths.allSatisfy { $0?.fromX == 201 && $0?.fromY == 437 }, "\(driver.swipePaths)")
    }

    /// in-app の払いは要素への送り。軌跡を渡すと本物の指の払いに替わり、中身の少ない画面の引っ張って更新が走る
    func testTheInAppSwipeKeepsItsOwnFormOnAnIsland() {
        let tree = snap(dialog, FTRect(x: 0, y: 0, width: 402, height: 874))
        for inApp in [false, true] {
            let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog()), primaryCaptureOmitsSystemUI: inApp,
                                        isAndroid: false, tunables: RunTunables())
            let path = executor.unframedSwipeInsideOpenPanel(step: FlowStep(action: "scrollToTop", direction: "down"), intent: .edge, in: tree)
            XCTAssertEqual(path == nil, inApp)
        }
    }

    func testAnIslandKeepsTheDefaultSwipeWhenItReachesAnEdgeOrCouldBeReleasedOn() {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        XCTAssertNil(SheetScrim.contentIsland(in: snap(dialog + [el(4, "other", "tabbar", FTRect(x: 0, y: 800, width: 402, height: 74))], screen)))
        let full = FTSwipePath(fromX: 201, fromY: 700, toX: 201, toY: 200)
        XCTAssertNotNil(SheetScrim.startingInsideIsland(full, island: FTRect(x: 85, y: 403, width: 232, height: 96), screen: screen))
        XCTAssertNil(SheetScrim.startingInsideIsland(full, island: FTRect(x: 16, y: 162, width: 250, height: 146), screen: screen), "端のメニュー")
        XCTAssertNil(SheetScrim.startingInsideIsland(full, island: FTRect(x: 85, y: 150, width: 232, height: 400), screen: screen), "項目の上で離す")
        XCTAssertNil(SheetScrim.startingInsideIsland(full, island: FTRect(x: 16, y: 300, width: 370, height: 500), screen: screen), "大きな島")
    }

    // MARK: - 端に付くメニュー(CMP の DropdownMenu・xcuitest の木)

    /// 実測の木(iPhone 18 Pro・E2EX-CMP のメニュー)
    private var edgeMenu: [ElementInfo] {
        [el(0, "scrollView", nil, FTRect(x: 0, y: 0, width: 402, height: 874), scrollable: true)]
            + (0..<3).map { el($0 + 1, "button", "menu_\($0)", FTRect(x: 16, y: 198 + Double($0) * 52, width: 112, height: 48)) }
    }

    func testTheSearchSwipesStartOnAnItemOfAMenuAttachedToAnEdge() async {
        for finger in ["up", "down"] {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [edgeMenu])
            driver.screenOverride = FTRect(x: 0, y: 0, width: 402, height: 874)
            _ = await run(driver, target: "field_fruit", direction: finger)
            XCTAssertFalse(driver.swipePaths.isEmpty)
            XCTAssertTrue(driver.swipePaths.allSatisfy { p in
                guard let p else { return false }
                let onItem = edgeMenu.dropFirst().contains { $0.frame.containsClosed(x: p.fromX, y: p.fromY) }
                return onItem && (finger == "up" ? p.toY < 198 : p.toY > 350)
            }, "\(finger): \(driver.swipePaths)")
        }
    }

    func testAScreenWithTextThatIsNotAnItemIsNotAnEdgeMenu() {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        XCTAssertNotNil(SheetScrim.edgeMenuItems(in: snap(edgeMenu, screen)))
        XCTAssertNil(SheetScrim.edgeMenuItems(in: snap(edgeMenu + [el(9, "staticText", "title", FTRect(x: 16, y: 120, width: 90, height: 24))], screen)))
        XCTAssertNil(SheetScrim.edgeMenuItems(in: snap(dialog, screen)), "中央のダイアログは別の判定")
    }

    /// Flutter の iOS のボトムシートの暗幕は押せない文字表示で出る。前後の木に共通の要素が残らないときだけ、払いが閉じたと読む
    func testUnmarkedScrimCountsAsClosedOnlyWhenTheWholeTreeIsReplaced() {
        let unmarked = el(1, "staticText", "Scrim", FTRect(x: 0, y: 0, width: 402, height: 262))
        let rows = (5...9).map { el($0, "button", "row_sheet_0\($0)", FTRect(x: 0, y: Double($0 - 5) * 56 + 300, width: 402, height: 56)) }
        let page = [el(20, "button", "btn_back", FTRect(x: 4, y: 62, width: 48, height: 48)),
                    el(21, "staticText", "txt_sheet_result", FTRect(x: 16, y: 142, width: 200, height: 20))]
        let open = snap([unmarked] + rows, portrait)
        XCTAssertNil(SheetScrim.find(in: open), "押せない要素は暗幕と控えない(払いの始点・断りの材料にしない)")
        XCTAssertEqual(SheetScrim.unmarkedScrimClosed(before: open, after: snap(page, portrait))?.identifier, "Scrim")
        XCTAssertNil(SheetScrim.unmarkedScrimClosed(before: open, after: snap([unmarked] + page, portrait)), "暗幕が残っている")
        XCTAssertNil(SheetScrim.unmarkedScrimClosed(before: open, after: snap([rows[4]] + page, portrait)), "見出しを送った画面 = 行が残る")
        XCTAssertNil(SheetScrim.unmarkedScrimClosed(before: snap(rows, portrait), after: snap(page, portrait)), "暗幕の形が無い")
    }

    /// RN のボトムシートの暗幕は画面全体の押せる面で、後ろに中身が並ぶ(`find` の形B に当たらない)。払いの後に消えたら閉じたと読む
    func testFullScreenBackdropBeforeTheSheetContentCountsAsClosedWhenGone() {
        let backdrop = el(1, "button", "Bottom sheet backdrop", portrait)
        let row = el(2, "button", "row_sheet_05", FTRect(x: 0, y: 500, width: 402, height: 56))
        let behind = el(20, "button", "btn_open_sheet", FTRect(x: 16, y: 142, width: 200, height: 48))
        let open = snap([backdrop, row, behind], portrait)
        XCTAssertNil(SheetScrim.find(in: open))
        XCTAssertEqual(SheetScrim.unmarkedScrimClosed(before: open, after: snap([behind], portrait))?.ref, 1)
        XCTAssertNil(SheetScrim.unmarkedScrimClosed(before: open, after: snap([backdrop, behind], portrait)), "暗幕が残っている")
        var child = behind; child.depth = 2
        XCTAssertNil(SheetScrim.unmarkedScrimClosed(before: snap([backdrop, child], portrait), after: snap([behind], portrait)),
                     "子を持つ全面の押せる面は画面の入れ物")
    }

    /// 送れる容器の中の全面のページ・別の位置へ流れた同じ名前の面は、暗幕が閉じたのではない
    func testAFullScreenPageThatScrolledAwayIsNotAClosedSheet() {
        var pager = el(1, "other", "pager", portrait); pager.scrollable = true
        var page = el(2, "button", "page_1", portrait); page.depth = 2
        var smaller = el(3, "button", "page_2", FTRect(x: 0, y: 0, width: 402, height: 500)); smaller.depth = 2
        XCTAssertNil(SheetScrim.unmarkedScrimClosed(before: snap([pager, page], portrait), after: snap([pager, smaller], portrait)))
        let face = el(4, "button", "face", portrait)
        let flowed = el(4, "button", "face", FTRect(x: 0, y: -300, width: 402, height: 874))
        let other = el(5, "button", "btn", FTRect(x: 16, y: 700, width: 200, height: 48))
        XCTAssertNil(SheetScrim.unmarkedScrimClosed(before: snap([face, other], portrait), after: snap([flowed, other], portrait)))
        XCTAssertNotNil(SheetScrim.unmarkedScrimClosed(before: snap([face, other], portrait), after: snap([other], portrait)), "名前ごと消えた = 閉じた")
    }

    /// 電話の幅のシート: 既定の払いの始点は面の上なので移さないが、戻しの遅いドラッグの領域は暗幕を含まない(縁の近くから掴む)
    func testRecoveryDragsStayOffTheScrimOfAPhoneSheet() async throws {
        // 送った行が暗幕の下端より上から始まって木に残る形
        let scrolled = [page, el(8, "button", "row_08", FTRect(x: 16, y: 401, width: 370, height: 56)),
                        el(9, "button", "row_09", FTRect(x: 16, y: 457, width: 370, height: 56)),
                        el(15, "button", "row_15", FTRect(x: 16, y: 793, width: 370, height: 56)), scrim]
        for tree in [[page] + sheetRows + [scrim], scrolled] {
            let region = try XCTUnwrap(SheetScrim.panelRegion(in: snap(tree, portrait), finger: .down))
            XCTAssertGreaterThanOrEqual(region.y, 437)
        }
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [scrolled])
        driver.screenOverride = portrait
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        XCTAssertEqual(executor.insideOpenPanel(portrait, in: snap([page], portrait), finger: .down), portrait, "暗幕の無い画面")
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await executor.reverseSweep(step: FlowStep(action: "tap", locator: FlowLocator(id: "absent"), direction: "up"),
                                            container: portrait, searching: .up, start: nil, maxDrags: 1, phase: &phase)
        XCTAssertFalse(driver.dragCalls.isEmpty)
        XCTAssertTrue(driver.dragCalls.allSatisfy { $0.fromY > 525 }, "見出し(501〜525)の上から始めると一覧でなくシートが動いて閉じる \(driver.dragCalls)")
    }

    /// 送った後の木で形だけの判定が崩れても、探索の始めに控えた暗幕と同じ要素が残っていれば、戻し・寄せのドラッグを面の側から始める
    func testDragsStayOffTheScrimRecordedAtTheSearchStartWhenItsShapeNoLongerMatches() {
        let start = el(30, "button", "シートを閉じる", FTRect(x: 0, y: 0, width: 402, height: 437))
        let still = el(31, "button", "シートを閉じる", FTRect(x: 0, y: 0, width: 402, height: 437))
        let cut = el(8, "button", "row_sheet_08", FTRect(x: 16, y: 314, width: 370, height: 56))  // 下へ続く並びが途切れた行
        let rows = [cut, el(12, "button", "row_sheet_12", FTRect(x: 16, y: 514, width: 370, height: 56)),
                    el(13, "button", "row_sheet_13", FTRect(x: 16, y: 570, width: 370, height: 304))]
        let tree = snap([page] + rows + [still], portrait)
        XCTAssertNil(SheetScrim.panelRegion(in: tree, finger: .down), "前提: 形だけでは暗幕と言えない")
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[page]])
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables(), uiFramework: .compose)
        executor.recordSheetScrimAtSearchStart(snap([page] + sheetRows + [start], portrait))
        XCTAssertGreaterThan(executor.insideOpenPanel(portrait, in: tree, finger: .down).y, 437)
        XCTAssertEqual(executor.insideOpenPanel(portrait, in: tree, finger: .up).y, 437)
        // 反例: 閉じた後の木・名前の違う上端の絵・全面の幕では狭めない
        XCTAssertEqual(executor.insideOpenPanel(portrait, in: snap([page] + rows, portrait), finger: .down), portrait, "暗幕が残っていない")
        let picture = el(31, "button", "hero", still.frame)
        XCTAssertEqual(executor.insideOpenPanel(portrait, in: snap([page] + rows + [picture], portrait), finger: .down), portrait, "別の要素")
        let full = el(31, "button", "シートを閉じる", portrait)
        XCTAssertNil(SheetScrim.panelRegion(in: snap([page, full] + rows, portrait), finger: .down, knownScrim: start), "全面の幕は面の側を言えない")
    }

    /// 配線: 見つけた後の戻しのドラッグも同じ領域を通る(DSL の1回の探索では流れの再現が要るのでソースで見る)
    func testTheSettleBackDragUsesThePanel() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let source = try String(contentsOf: url.appendingPathComponent("Sources/FTCore/StepExecutor+Settle.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("keyboardFreeDragArea(insideOpenPanel(SearchContentRegion.region(step, in: snapshot) ?? snapshot.screen"))
    }
}
