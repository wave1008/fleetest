// Android の下端ジェスチャ帯(ホーム・アプリ切替)を避ける配線と、横の探索の枠を窓へ入れる判定

import XCTest
@testable import FTCore

final class BottomGestureBandTests: XCTestCase {

    private func element(_ ref: Int, _ id: String, _ frame: FTRect, scrollable: Bool = false) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: scrollable ? "scroll" : "button", identifier: id, label: nil,
                            value: nil, placeholder: nil, enabled: true, frame: frame, depth: 0)
        if scrollable { e.scrollable = true }
        return e
    }

    // MARK: - parse

    private static let gestureNav = """
          EdgeBackGestureHandler:
            mIsGestureHandlingEnabled=true
            mEdgeWidthLeft=78
            mEdgeWidthRight=78
          mLastReportedConfig=
        """

    /// 下端は mBottomGestureHeight が読めればその値、読めなければ呼び手のフォールバック。3ボタンは 0
    func testBottomBandUsesReportedHeightThenFallbackAndIsZeroForThreeButton() {
        let withHeight = """
              EdgeBackGestureHandler:
                mIsGestureHandlingEnabled=true
                mEdgeWidthLeft=78
                mEdgeWidthRight=78
                mBottomGestureHeight=63
            """
        XCTAssertEqual(AndroidBackGestureEdges.parse(withHeight, bottomFallback: 126)?.bottom, 63)
        XCTAssertEqual(AndroidBackGestureEdges.parse(Self.gestureNav, bottomFallback: 126)?.bottom, 126)
        let threeButton = Self.gestureNav.replacingOccurrences(of: "mIsGestureHandlingEnabled=true",
                                                               with: "mIsGestureHandlingEnabled=false")
        XCTAssertEqual(AndroidBackGestureEdges.parse(threeButton, bottomFallback: 126)?.bottom, 0)
    }

    // MARK: - ScrollGeometry

    func testClearingBottomGestureBandMovesOnlyStartsInsideTheBand() {
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        let inside = ScrollGeometry.clearingBottomGestureBand(y: 790, viewport: screen, bottom: 100)
        XCTAssertTrue(inside.moved)
        XCTAssertLessThan(inside.y, 700)
        let outside = ScrollGeometry.clearingBottomGestureBand(y: 650, viewport: screen, bottom: 100)
        XCTAssertFalse(outside.moved)
        XCTAssertEqual(outside.y, 650)
        XCTAssertFalse(ScrollGeometry.clearingBottomGestureBand(y: 790, viewport: screen, bottom: 0).moved)
    }

    /// 帯は [上端, 画面下端) = 上端ちょうども帯の中(実測: 帯 84px・y=2340 の押下がランチャーに取られた)
    func testClearingBottomGestureBandTreatsTheBandTopAsInside() {
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        let onEdge = ScrollGeometry.clearingBottomGestureBand(y: 700, viewport: screen, bottom: 100)
        XCTAssertTrue(onEdge.moved)
        XCTAssertEqual(onEdge.y, 699)
        XCTAssertFalse(ScrollGeometry.clearingBottomGestureBand(y: 699, viewport: screen, bottom: 100).moved)
    }

    /// E2EY-Flutter の #txt_mini_title(42,2312 849x56)・帯 84px(2340〜2424)の実寸
    func testTapYMovesTheMiniPlayerTitleIntoItsPartAboveTheBand() {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2424)
        let title = FTRect(x: 42, y: 2312, width: 849, height: 56)
        XCTAssertEqual(ScrollGeometry.tapYClearingBottomGestureBand(frame: title, viewport: screen, bottom: 84), 2326)
    }

    func testTapYIsNilWhenTheCentreIsAboveTheBandOrNothingIsAboveItOrNoBand() {
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        XCTAssertNil(ScrollGeometry.tapYClearingBottomGestureBand(
            frame: FTRect(x: 0, y: 600, width: 400, height: 60), viewport: screen, bottom: 100))
        XCTAssertNil(ScrollGeometry.tapYClearingBottomGestureBand(
            frame: FTRect(x: 0, y: 710, width: 400, height: 60), viewport: screen, bottom: 100))
        XCTAssertNil(ScrollGeometry.tapYClearingBottomGestureBand(
            frame: FTRect(x: 0, y: 680, width: 400, height: 40), viewport: screen, bottom: 0))
    }

    /// Pixel 9 の密度(2.625)= 帯の上限の見積り 48dp は 126px。画面は 400x800 なので 674 より下の中心だけ帯を問い合わせる
    private func bandDriver(_ elements: [ElementInfo]) -> FakeAppDriver {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements])
        driver.backGestureEdgeWidthsValue = (left: 78, right: 78, bottom: 100)
        driver.pointScaleValue = 2.625
        return driver
    }

    /// 中心が下端の 48dp より上の要素では帯を問い合わせない(dumpsys を払わない)
    func testTapFarAboveTheBottomDoesNotQueryTheBand() async throws {
        let primary = bandDriver([element(1, "row", FTRect(x: 0, y: 300, width: 400, height: 40))])
        _ = await StepExecutor(driver: primary, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "row")))
        XCTAssertEqual(primary.backGestureEdgeWidthsCalls, 0)
        XCTAssertTrue(primary.log.entries.contains("primary.tap(ref:1)"), "\(primary.log.entries)")
    }

    /// 判定そのもの(MCP・ライブ操作が直接呼ぶ口)
    func testSharedTapYRespectsPlatformAndThePrefilter() async {
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        let mini = FTRect(x: 0, y: 680, width: 400, height: 40)
        let driver = bandDriver([])
        let y = await BottomGestureBandTap.tapY(for: mini, screen: screen, isAndroid: true, driver: driver)
        XCTAssertEqual(y, 690)
        let ios = await BottomGestureBandTap.tapY(for: mini, screen: screen, isAndroid: false, driver: driver)
        XCTAssertNil(ios)
        XCTAssertEqual(BottomGestureBandTap.maxBandHeightDp, 48)
    }

    func testTapOnAnElementWhoseCentreIsInTheBandTouchesItsPartAboveTheBand() async throws {
        let primary = bandDriver([element(1, "mini", FTRect(x: 0, y: 680, width: 400, height: 40))])
        let outcome = await StepExecutor(driver: primary, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "mini")))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(primary.coordinateTaps.map(\.y), [690])
        XCTAssertFalse(primary.log.entries.contains { $0.contains("tap(ref:") }, "\(primary.log.entries)")
        XCTAssertTrue(outcome.driverFallback?.contains("above the Android bottom gesture band") == true,
                      "\(String(describing: outcome.driverFallback))")
    }

    /// 帯は 700〜(bottom 100)。丸ごと帯の中 → .entirelyInBand・一部が帯の上 → .moved・帯より上 → nil・iOS は対象外
    func testPlacementDistinguishesEntirelyInBandFromMovedFromAbove() async {
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        let driver = bandDriver([])
        let whole = FTRect(x: 0, y: 710, width: 400, height: 60)
        let wholeAt = await BottomGestureBandTap.placement(for: whole, screen: screen, isAndroid: true, driver: driver)
        XCTAssertEqual(wholeAt, .entirelyInBand(bandTopY: 700))
        let tapY = await BottomGestureBandTap.tapY(for: whole, screen: screen, isAndroid: true, driver: driver)
        XCTAssertNil(tapY)
        let partial = FTRect(x: 0, y: 680, width: 400, height: 40)
        let partialAt = await BottomGestureBandTap.placement(for: partial, screen: screen, isAndroid: true, driver: driver)
        XCTAssertEqual(partialAt, .moved(y: 690))
        let above = FTRect(x: 0, y: 600, width: 400, height: 40)
        let aboveAt = await BottomGestureBandTap.placement(for: above, screen: screen, isAndroid: true, driver: driver)
        XCTAssertNil(aboveAt)
        let iosAt = await BottomGestureBandTap.placement(for: whole, screen: screen, isAndroid: false, driver: driver)
        XCTAssertNil(iosAt)
    }

    /// 丸ごと帯の中は寄せられない = ref で押す経路(撃つ前の守り)のまま、警告の注記だけ足す
    func testTapOnAnElementEntirelyInTheBandStaysOnTheRefWithAWarningNote() async throws {
        let primary = bandDriver([element(1, "deep", FTRect(x: 0, y: 710, width: 400, height: 60))])
        let outcome = await StepExecutor(driver: primary, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "deep")))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(primary.coordinateTaps.isEmpty, "座標で押した: \(primary.coordinateTaps)")
        XCTAssertTrue(primary.log.entries.contains("primary.tap(ref:1)"), "\(primary.log.entries)")
        XCTAssertTrue(outcome.driverFallback?.contains("entirely inside the Android bottom gesture band (y >= 700 px)") == true,
                      "\(String(describing: outcome.driverFallback))")
        let ios = bandDriver([element(1, "deep", FTRect(x: 0, y: 710, width: 400, height: 60))])
        let iosOutcome = await StepExecutor(driver: ios, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "deep")))
        XCTAssertFalse(iosOutcome.driverFallback?.contains("bottom gesture band") == true)
    }

    func testTapAboveTheBandStaysOnTheRefAndIOSIsUntouched() async throws {
        let primary = bandDriver([element(1, "row", FTRect(x: 0, y: 600, width: 400, height: 40))])
        _ = await StepExecutor(driver: primary, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "row")))
        XCTAssertTrue(primary.coordinateTaps.isEmpty)
        XCTAssertTrue(primary.log.entries.contains("primary.tap(ref:1)"), "\(primary.log.entries)")
        let ios = bandDriver([element(1, "mini", FTRect(x: 0, y: 680, width: 400, height: 40))])
        _ = await StepExecutor(driver: ios, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "mini")))
        XCTAssertTrue(ios.coordinateTaps.isEmpty)
    }

    func testLongPressAndDoubleTapInTheBandTouchAboveIt() async throws {
        let mini = element(1, "mini", FTRect(x: 0, y: 680, width: 400, height: 40))
        let pressing = bandDriver([mini])
        pressing.acceptsCoordinatePress = true
        _ = await StepExecutor(driver: pressing, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "mini"), duration: 0.5))
        XCTAssertEqual(pressing.lastCoordinatePress?.y, 690)
        let doubling = bandDriver([mini])
        let outcome = await StepExecutor(driver: doubling, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "doubleTap", locator: FlowLocator(id: "mini")))
        XCTAssertEqual(doubling.lastDoubleTap?.y, 690)
        XCTAssertTrue(outcome.driverFallback?.contains("above the Android bottom gesture band") == true,
                      "\(String(describing: outcome.driverFallback))")
    }

    func testPanPathKeepsBothEndsAboveTheBottomBand() throws {
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        let path = try XCTUnwrap(ScrollGeometry.panPath(container: screen, viewport: screen,
                                                        dxRatio: 0, dyRatio: -0.9,
                                                        backGestureEdgeWidths: (0, 0, 100)))
        XCTAssertLessThanOrEqual(max(path.fromY, path.toY), 700)
    }

    /// E2EY-iOS の #shelf_9 の形: 高さ 120 のうち 47 だけ見える横の一覧 → 外側の縦の容器を送る
    func testBringIntoViewPicksTheEnclosingVerticalContainerForAMostlyOffscreenFrame() throws {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        let shelf = FTRect(x: 0, y: 827, width: 402, height: 120)
        let outer = element(1, "outer", FTRect(x: 0, y: 100, width: 402, height: 900), scrollable: true)
        let inner = element(2, "shelf", shelf, scrollable: true)
        let reach = try XCTUnwrap(ScrollGeometry.bringIntoView(frame: shelf, screen: screen,
                                                               elements: [outer, inner]))
        XCTAssertEqual(reach.outer.height, 774)  // 画面と交差させた外側
        XCTAssertGreaterThan(reach.jump, 0)      // 枠が下 = 指を上へ
    }

    /// 実物の外側(画面の下端で止まる一覧 #list_nested = 143〜873)。枠の中心 y=887 は外側の下に出ている
    func testBringIntoViewFindsTheOuterListEvenWhenTheFrameCentreIsBelowIt() throws {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        let shelf = FTRect(x: 16, y: 827, width: 370, height: 120)
        let outer = element(2, "list_nested", FTRect(x: 0, y: 143, width: 402, height: 730), scrollable: true)
        let reach = try XCTUnwrap(ScrollGeometry.bringIntoView(frame: shelf, screen: screen,
                                                               elements: [outer, element(29, "shelf_9", shelf, scrollable: true)]))
        XCTAssertEqual(reach.outer.y, 143)
        XCTAssertGreaterThan(reach.jump, 0)
    }

    /// Android の Flutter の切り詰められた枠: `#shelf_7` は本来 315 のうち、画面下端の 44 だけが枠として報告される
    func testBringIntoViewMovesAShelfWhoseClampedFrameSitsOnTheScreenBottom() throws {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2424)
        let outer = element(4, "list_nested", FTRect(x: 0, y: 426, width: 1080, height: 1998), scrollable: true)
        let shelf = FTRect(x: 0, y: 2380, width: 1080, height: 44)
        let reach = try XCTUnwrap(ScrollGeometry.bringIntoView(frame: shelf, screen: screen,
                                                               elements: [outer, element(36, "shelf_7", shelf, scrollable: true)]))
        XCTAssertGreaterThan(reach.jump, 0)   // 枠が下 = 指を上へ
    }

    /// 半開きシートを広げるドラッグの始点は Android の帯(84px)の外。iOS(帯 0)は従来どおり下端から 48 の床
    func testSheetExpandDragStartsAboveTheAndroidBottomGestureBand() throws {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2424)
        let sheetList = FTRect(x: 0, y: 1300, width: 1080, height: 1124)
        let android = try XCTUnwrap(SheetGeometry.sheetExpandDrag(container: sheetList, screen: screen, bottomGestureBand: 84))
        XCTAssertLessThan(android.fromY, 2340)
        let ios = try XCTUnwrap(SheetGeometry.sheetExpandDrag(container: sheetList, screen: screen, bottomGestureBand: 0))
        XCTAssertEqual(ios.fromY, 2424 - ScrollGeometry.bottomUncoveredBand - 1)
    }

    func testBringIntoViewIsNilWhenVisibleEnoughOrNoEnclosingContainer() {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        let outer = element(1, "outer", FTRect(x: 0, y: 100, width: 402, height: 900), scrollable: true)
        let visible = FTRect(x: 0, y: 500, width: 402, height: 120)
        XCTAssertNil(ScrollGeometry.bringIntoView(frame: visible, screen: screen, elements: [outer]))
        let shelf = FTRect(x: 0, y: 827, width: 402, height: 120)
        XCTAssertNil(ScrollGeometry.bringIntoView(frame: shelf, screen: screen,
                                                  elements: [element(2, "shelf", shelf, scrollable: true)]))
    }

    /// Compose の iOS の木は棚を見えている分へ詰める(E2EY-CMP 横向きの実物: 一覧 62,122 750x260 の下端で、高さ 120 の棚が 4)
    func testBringIntoViewMovesAShelfClampedAtTheEdgeOfTheOuterList() throws {
        let screen = FTRect(x: 0, y: 0, width: 874, height: 402)
        func reach(_ y: Double, _ height: Double, peer: Double? = 120, sent: Double? = nil, actions: [String]? = nil) -> (outer: FTRect, jump: Double)? {
            func nested(_ ref: Int, _ id: String, _ f: FTRect) -> ElementInfo {
                var e = element(ref, id, f, scrollable: true); e.depth = 1
                return e
            }
            var list = element(4, "list_nested", FTRect(x: 62, y: 122, width: 750, height: 260), scrollable: true)
            list.scrollActions = actions
            let shelf = FTRect(x: 62, y: y, width: 750, height: height)
            let others = peer.map { [nested(19, "shelf_2", FTRect(x: 62, y: 218, width: 750, height: $0))] } ?? []
            return ScrollGeometry.bringIntoView(frame: shelf, screen: screen, elements: [list] + others + [nested(32, "shelf_3", shelf)], sentHeight: sent)
        }
        XCTAssertGreaterThan(try XCTUnwrap(reach(378, 4)).jump, 0, "指を上へ")
        XCTAssertNotNil(reach(332, 50, sent: 4), "伸びたがまだ半分に満たない")
        XCTAssertNil(reach(378, 4, sent: 4), "送っても伸びなかった = 元から薄い棚")
        XCTAssertNil(reach(262, 120), "十分に見えている棚が縁に付いている")
        XCTAssertNil(reach(342, 40, peer: 60), "半分より高い")
        XCTAssertNil(reach(378, 4, peer: nil), "比べる棚が無い")
        XCTAssertNil(reach(350, 4), "縁に付いていない")
        XCTAssertNil(reach(122, 40), "上端: 先頭なら引っ張って更新になる")
        XCTAssertNil(reach(122, 40, actions: ["forward", "down"]))
        XCTAssertLessThan(try XCTUnwrap(reach(122, 40, actions: ["backward", "up", "forward"])).jump, 0)
    }

    /// 棚そのものを探す `scrollTo` も、見えている 4 へ詰められた枠で「見つかった」にせず、棚が入るまで寄せる(同じ画面の実物)
    func testScrollToAShelfClampedAtTheListEdgeBringsItIn() async {
        func tree(_ shelf: FTRect, y second: Double) -> [ElementInfo] {
            var two = element(19, "shelf_2", FTRect(x: 62, y: second, width: 750, height: 120), scrollable: true)
            var three = element(32, "shelf_3", shelf, scrollable: true)
            two.depth = 1; three.depth = 1
            return [element(4, "list_nested", FTRect(x: 62, y: 122, width: 750, height: 260), scrollable: true), two, three]
        }
        func search(_ trees: [[ElementInfo]]) async -> (StepOutcome, Int) {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: trees)
            driver.advancesOnSends = true
            driver.screenOverride = FTRect(x: 0, y: 0, width: 874, height: 402)
            let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.3))
                .execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "shelf_3"), direction: "up", maxSwipes: 8, occlusionGuard: false))
            return (outcome, driver.dragCalls.count + driver.swipePaths.count)
        }
        let clamped = tree(FTRect(x: 62, y: 378, width: 750, height: 4), y: 218)
        let (found, sent) = await search([clamped, tree(FTRect(x: 62, y: 240, width: 750, height: 120), y: 122)])
        XCTAssertTrue(found.status.isSuccess, found.status.failureMessage ?? "")
        XCTAssertEqual(sent, 1)
        XCTAssertEqual(found.resolvedElement?.frame.height, 120)
        // 押せる厚み(44pt)が見えていると、縁に付いた薄い要素の寄せは働かない = 詰められた枠の推定だけが寄せる
        let (apart, moved) = await search([tree(FTRect(x: 62, y: 332, width: 750, height: 50), y: 172),
                                           tree(FTRect(x: 62, y: 240, width: 750, height: 120), y: 122)])
        XCTAssertEqual(apart.resolvedElement?.frame.height, 120)
        XCTAssertEqual(moved, 1)
        let (still, tries) = await search([clamped])
        XCTAssertTrue(still.status.isSuccess, "動かない末尾の薄い棚は今までどおり見つかった")
        XCTAssertLessThan(tries, 8, "本数を使い切らない")
    }

    // MARK: - StepExecutor(画面は FakeAppDriver の 400x800)

    func testPointToPointStartInsideTheBottomGestureBandIsMovedAboveIt() async throws {
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]])
        primary.backGestureEdgeWidthsValue = (left: 78, right: 78, bottom: 100)
        let outcome = await StepExecutor(driver: primary, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "swipePointToPoint", x: 200, y: 780, toX: 200, toY: 300))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        let args = try XCTUnwrap(primary.lastDragArgs)
        XCTAssertLessThan(args.fromY, 700)
        XCTAssertEqual(args.toY, 300)
        XCTAssertTrue(outcome.driverFallback?.contains("bottom gesture band") == true,
                      "\(String(describing: outcome.driverFallback))")
    }

    func testPointToPointStartOutsideTheBandIsUntouched() async throws {
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]])
        primary.backGestureEdgeWidthsValue = (left: 78, right: 78, bottom: 100)
        let outcome = await StepExecutor(driver: primary, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "swipePointToPoint", x: 200, y: 600, toX: 200, toY: 300))
        XCTAssertEqual(primary.lastDragArgs?.fromY, 600)
        XCTAssertNil(outcome.driverFallback)
    }

    /// E2EY の画面最下端のミニプレーヤーから上へ払う形
    func testSwipeElementToElementStartInsideTheBottomBandIsMovedAboveIt() async throws {
        let from = element(1, "mini", FTRect(x: 0, y: 700, width: 400, height: 100))
        let to = element(2, "state", FTRect(x: 0, y: 100, width: 400, height: 40))
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[from, to]])
        primary.backGestureEdgeWidthsValue = (left: 78, right: 78, bottom: 100)
        let outcome = await StepExecutor(driver: primary, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(action: "swipeElementToElement", locator: FlowLocator(id: "mini"),
                              endLocator: FlowLocator(id: "state")))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        let args = try XCTUnwrap(primary.lastDragArgs)
        XCTAssertLessThan(args.fromY, 700)
        XCTAssertEqual(args.toY, 120)
    }
}
