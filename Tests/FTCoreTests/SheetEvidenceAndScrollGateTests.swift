// シートの材料(SheetGeometry.hasSheetEvidence)・sheet-collapsed の条件の一本化(ScrollSearchVerdict.sheetCollapsed)・
// 幕の上から払った探索の見出し・モーダルの外から払う探索の門。
// 破ると: シートの無い画面の一覧に「シートを広げろ」と sheet-collapsed が付く / 横の探索に付く / 幕に落ちて閉じたシートを「端」と言う /
// モーダルを開いたまま背面の要素を押す(誤った成功)

import XCTest
@testable import FTCore

final class SheetEvidenceAndScrollGateTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func list(y: Double = 300, height: Double = 574) -> ElementInfo {
        ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 402, height: height), depth: 2, scrollable: true)
    }

    private func snapshot(_ elements: [ElementInfo], modalScope: ModalScopeCover? = nil) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0, modalScope: modalScope)
    }

    private func touchable(ref: Int, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: "view", identifier: "touch_outside", label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: screen, depth: 1, scrollable: scrollable, clickable: true)
    }

    // MARK: - 材料

    /// 下端まで伸びて上端が画面の上 25% より下の一覧は、材料が木に無ければシートと読まない(幾何は合う)
    func testGeometryAloneIsNotASheet() {
        let tree = snapshot([list()])
        XCTAssertTrue(SheetGeometry.looksLikeBottomSheet(frame: list().frame, screen: screen))
        XCTAssertFalse(SheetGeometry.isPlausibleSheet(frame: list().frame, in: tree))
        XCTAssertFalse(SheetGeometry.declaredSheetExists(in: tree))
    }

    func testEachMaterialMakesTheGeometryASheet() {
        let grabber = ElementInfo(ref: 2, type: "other", identifier: "sheet_grabber", label: nil, value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 171, y: 292, width: 60, height: 8), depth: 2)
        let modal = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 0, width: 402, height: 824)])
        for (name, tree) in [("grabber", snapshot([list(), grabber])),
                             ("modalScope", snapshot([list()], modalScope: modal)),
                             ("scrim", snapshot([touchable(ref: 3), list()]))] {
            XCTAssertTrue(SheetGeometry.hasSheetEvidence(in: tree), name)
            XCTAssertTrue(SheetGeometry.declaredSheetExists(in: tree), name)
        }
    }

    /// 幾何が合わなければ材料があってもシートではない(全画面の一覧 + 暗幕)
    func testMaterialWithoutGeometryIsNotASheet() {
        let tree = snapshot([touchable(ref: 3), list(y: 0, height: 874)])
        XCTAssertTrue(SheetGeometry.hasSheetEvidence(in: tree))
        XCTAssertFalse(SheetGeometry.declaredSheetExists(in: tree))
    }

    /// scrollable な全面の要素(全画面の ViewPager 等)は暗幕ではない
    func testScrollableFullScreenElementIsNotAScrim() {
        XCTAssertFalse(ScrollStartCover.hasFullScreenTouchable(in: snapshot([touchable(ref: 3, scrollable: true)])))
        XCTAssertTrue(ScrollStartCover.hasFullScreenTouchable(in: snapshot([touchable(ref: 3)])))
    }

    // MARK: - sheet-collapsed の条件(注記側と文言側で共有)

    func testSheetCollapsedNeedsEveryCondition() {
        func v(stopped: Bool = true, partial: Bool = true, found: Bool = false, vertical: Bool = true, covered: Bool = false) -> Bool {
            ScrollSearchVerdict.sheetCollapsed(stoppedUnmoving: stopped, containerIsPartialHeight: partial, found: found,
                                               vertical: vertical, targetStayedCovered: covered)
        }
        XCTAssertTrue(v())
        XCTAssertFalse(v(stopped: false))
        XCTAssertFalse(v(partial: false))
        XCTAssertFalse(v(found: true))
        XCTAssertFalse(v(vertical: false), "横の探索にシートは無い")
        XCTAssertFalse(v(covered: true))
    }

    /// 注記側(recordedScrollSearchNote)は縦の条件も見る(文言側と同じ関数)
    func testSheetCollapsedNoteIsNotSetForAHorizontalSearch() {
        let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog()), isAndroid: false, tunables: RunTunables())
        var stopped = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0)
        stopped.stoppedUnmoving = true
        stopped.containerIsPartialHeight = true
        stopped.searchedVertically = false
        _ = executor.recordedScrollSearchNote(stopped)
        XCTAssertFalse(executor.noteCodesThisStep.contains(.sheetCollapsed))
        stopped.searchedVertically = true
        _ = executor.recordedScrollSearchNote(stopped)
        XCTAssertTrue(executor.noteCodesThisStep.contains(.sheetCollapsed))
    }

    // MARK: - 幕の上から払った探索の見出し

    func testScrimStartHeadlineDoesNotClaimTheEnd() {
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0,
                                                     swipes: 1, stoppedUnmoving: true, contentEverMoved: true)
        result.startedOnScrim = "#touch_outside"
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "row_sheet_03"), direction: "up")
        let message = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
        XCTAssertFalse(message.contains("reached its end"), message)
        XCTAssertTrue(message.contains("may have dismissed a sheet or dialog"), message)
        XCTAssertTrue(message.contains("#touch_outside"), message)

        result.startedOnScrim = nil
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8).contains("reached its end"))
    }

    func testScrimStartNameFollowsTheNoteGate() {
        let tree = snapshot([touchable(ref: 3)])
        func name(android: Bool = true, path: FTSwipePath? = nil, framed: Bool = false) -> String? {
            ScrollSearchVerdict.scrimStartName(isAndroid: android, path: path, hasScrollFrame: framed, in: tree,
                                               finger: .up, intent: .search)
        }
        XCTAssertNotNil(name())
        XCTAssertNil(name(android: false))
        XCTAssertNil(name(path: FTSwipePath(fromX: 1, fromY: 2, toX: 3, toY: 4)))
        XCTAssertNil(name(framed: true))
    }

    // MARK: - モーダルの外を送る探索の門・送りでモーダルが閉じた探索

    func testStartOutsideTheModalFrameIsGated() {
        let dialog = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 85, y: 403, width: 232, height: 96)])
        XCTAssertTrue(ScrollSearchVerdict.startsOutsideModalScope(dialog, at: (x: 200, y: 250)))
        XCTAssertFalse(ScrollSearchVerdict.startsOutsideModalScope(dialog, at: (x: 200, y: 450)))
    }

    /// 枠が画面全体のシートなら始点は枠の中 = 門は掛からない(シートの中の一覧を探す探索を止めない)
    func testFullScreenModalFrameNeverGates() {
        let sheet = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 0, width: 402, height: 824)])
        XCTAssertFalse(ScrollSearchVerdict.startsOutsideModalScope(sheet, at: (x: 201, y: 437)))
        XCTAssertFalse(ScrollSearchVerdict.startsOutsideModalScope(sheet, at: (x: 16, y: 158)))
    }

    /// 枠の申告が無い(frames 空)・外した物が無い(droppedCount 0)なら言えない = 掛けない
    func testNoFramesOrNothingDroppedNeverGates() {
        XCTAssertFalse(ScrollSearchVerdict.startsOutsideModalScope(ModalScopeCover(droppedCount: 1, frames: []), at: (x: 1, y: 1)))
        XCTAssertFalse(ScrollSearchVerdict.startsOutsideModalScope(
            ModalScopeCover(droppedCount: 0, frames: [FTRect(x: 85, y: 403, width: 232, height: 96)]), at: (x: 1, y: 1)))
    }

    func testRefusalSaysNothingWasSwipedAndKeepsTheModalHint() {
        // ダイアログの中身を1つ持たせる(要素0個の木は別の文 = `ModalScopeAttributionTests`)
        let button = ElementInfo(ref: 1, type: "button", identifier: "btn_ok", label: "OK", value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 100, y: 440, width: 100, height: 44), depth: 2)
        let tree = snapshot([button], modalScope: ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 85, y: 403, width: 232, height: 96)]))
        let text = ScrollSearchVerdict.modalStartRefusal(headline: "element not found", locator: "#btn", container: nil, scrollables: [],
                                                         modalHint: StepExecutor.modalScopeHint(tree) ?? "", remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up))
        XCTAssertTrue(text.contains("nothing was swiped"), text)
        XCTAssertTrue(text.contains("close the modal"), text)
        XCTAssertTrue(text.contains("nothing inside the open modal is reported as a scroll area (if a list inside it scrolls, name it with scrollFrame:)"), text)
        let named = ScrollSearchVerdict.modalStartRefusal(headline: "element not found", locator: "#btn", container: FTRect(x: 16, y: 158, width: 370, height: 618),
                                                          scrollables: [], modalHint: "", remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up))
        XCTAssertTrue(named.contains("(16,158 370x618)"), named)
        let behind = ScrollSearchVerdict.modalStartRefusal(headline: "element not found", locator: "#btn", container: nil,
                                                           scrollables: [FTRect(x: 16, y: 158, width: 370, height: 618)], modalHint: "", remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up))
        XCTAssertTrue(behind.contains("the scroll areas on the screen ((16,158 370x618)) are outside"), behind)
    }

    /// 送る容器で見る: E2E-CMP のダイアログ (85,403 232x96) の裏の一覧 (16,158 370x618) は、中央 (201,467) がダイアログの枠に入るが
    /// 容器はダイアログに収まらない = 掛かる。画面全体のシートの中の一覧は掛からない
    func testContainerBehindADialogIsGatedEvenWhenItsCentreFallsInsideTheDialog() {
        let dialog = ModalScopeCover(droppedCount: 3, frames: [FTRect(x: 85, y: 403, width: 232, height: 96)])
        let list = FTRect(x: 16, y: 158, width: 370, height: 618)
        XCTAssertTrue(ScrollSearchVerdict.searchesOutsideModalScope(dialog, container: list, scrollables: [], screen: screen))
        let sheet = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 0, width: 402, height: 824)])
        XCTAssertFalse(ScrollSearchVerdict.searchesOutsideModalScope(sheet, container: list, scrollables: [], screen: screen))
        XCTAssertFalse(ScrollSearchVerdict.searchesOutsideModalScope(ModalScopeCover(droppedCount: 0, frames: dialog.frames),
                                                                     container: list, scrollables: [], screen: screen))
        // 容器を名指さない探索は木の申告された容器で見る: 裏の一覧だけなら掛かり、枠の中の一覧があれば掛からない
        XCTAssertTrue(ScrollSearchVerdict.searchesOutsideModalScope(dialog, container: nil, scrollables: [list], screen: screen))
        let inSheet = FTRect(x: 0, y: 400, width: 402, height: 400)
        XCTAssertFalse(ScrollSearchVerdict.searchesOutsideModalScope(sheet, container: nil, scrollables: [list, inSheet], screen: screen))
    }

    /// 画面の下へはみ出して申告されたメニューの一覧(16,132 250x874 = 下端 1006・画面 874)は、画面で切れば枠(全画面)に収まる = 掛けない。
    /// 切っても枠に収まらない裏の一覧・全く画面の外の容器は従来どおり掛ける(陽性対照)
    func testListOverflowingTheScreenBottomIsClippedBeforeTheContainmentCheck() {
        let menu = ModalScopeCover(droppedCount: 3, frames: [FTRect(x: 0, y: 0, width: 402, height: 874)])
        let overflowing = FTRect(x: 16, y: 132, width: 250, height: 874)
        XCTAssertFalse(ScrollSearchVerdict.searchesOutsideModalScope(menu, container: nil, scrollables: [overflowing], screen: screen))
        XCTAssertFalse(ScrollSearchVerdict.searchesOutsideModalScope(menu, container: overflowing, scrollables: [], screen: screen))
        let dialog = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 85, y: 403, width: 232, height: 96)])
        XCTAssertTrue(ScrollSearchVerdict.searchesOutsideModalScope(dialog, container: nil, scrollables: [overflowing], screen: screen))
        XCTAssertTrue(ScrollSearchVerdict.searchesOutsideModalScope(menu, container: FTRect(x: 0, y: 900, width: 402, height: 200), scrollables: [], screen: screen),
                      "画面と交わらない名指しの容器は送れない = 外")
        XCTAssertEqual(ScrollSearchVerdict.clippedToScreen([overflowing], screen: screen), [FTRect(x: 16, y: 132, width: 250, height: 742)])
    }

    /// 申告された容器が1つも無い = モーダルの中に送れる物が無い = 掛ける(E2E-CMP のダイアログの実測: `scrollables` 空・画面中央はダイアログの中でも、
    /// 送りは裏の一覧へ届いてモーダルを閉じる)。反例 = E2EX-CMP のシート(枠 0,0 402x893・中の一覧 16,573 370x301)は掛けない
    func testNoDeclaredScrollAreaInsideTheModalIsGated() {
        let dialog = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 85, y: 403, width: 232, height: 96)])
        XCTAssertTrue(ScrollSearchVerdict.searchesOutsideModalScope(dialog, container: nil, scrollables: [], screen: screen))
        let sheet = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 0, width: 402, height: 893)])
        XCTAssertFalse(ScrollSearchVerdict.searchesOutsideModalScope(sheet, container: nil, scrollables: [FTRect(x: 16, y: 573, width: 370, height: 301)], screen: screen))
    }

    /// 配線: 対象が木に無くモーダルが開いていて、申告された送れる容器がどれも申告の枠に収まらなければ、1本も払わずに断る。
    /// 枠が容器を含めば払う(陽性対照)
    func testSearchDoesNotSwipeFromOutsideTheOpenModal() async {
        func run(_ frames: [FTRect]) async -> (StepOutcome, FakeAppDriver) {
            let row = ElementInfo(ref: 1, type: "button", identifier: "btn_ok", label: "OK", value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 100, y: 120, width: 100, height: 40), depth: 1)
            var list = ElementInfo(ref: 2, type: "other", identifier: "list", label: nil, value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 16, y: 158, width: 370, height: 618), depth: 0)
            list.scrollable = true
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[list, row]])
            driver.modalScope = ModalScopeCover(droppedCount: 3, frames: frames)
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"),
                                                          direction: "down", maxSwipes: 2, occlusionGuard: false))
            return (outcome, driver)
        }
        let (refused, gated) = await run([FTRect(x: 85, y: 350, width: 232, height: 100)])  // 画面の中央 (200,400) は枠の中でも、送れる容器 list は枠の外
        guard case .failed(let message) = refused.status else { return XCTFail("\(refused.status)") }
        XCTAssertTrue(message.description.contains("scroll search not started"), message.description)
        XCTAssertTrue(gated.swipeDirections.isEmpty && gated.dragCalls.isEmpty, "払っていないこと: \(gated.swipeDirections) \(gated.dragCalls)")

        let (_, swiped) = await run([FTRect(x: 0, y: 0, width: 400, height: 800)])
        XCTAssertFalse(swiped.swipeDirections.isEmpty && swiped.dragCalls.isEmpty, "枠の中の始点は払う(陽性対照)")
    }

    /// 配線: 対象が木に居て、見切れている(寄せのドラッグ)か進む先の縁に薄く見えている(縁の寄せ)ときも、
    /// 寄せる前に関所を通す。モーダルが開いていて送る先がモーダルの外なら1本も撃たずに断る。全画面のモーダルなら寄せる(陽性対照)
    func testRecoveryDragsOnAFoundTargetPassTheModalGate() async {
        func run(_ row: FTRect, modal: FTRect) async -> (StepOutcome, FakeAppDriver) {
            let target = ElementInfo(ref: 1, type: "button", identifier: "row_ov_00", label: "はみ出し 00", value: nil, placeholder: nil,
                                     enabled: true, frame: row, depth: 1)
            var list = ElementInfo(ref: 2, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 0, y: 0, width: 400, height: 800), depth: 0)
            list.scrollable = true
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[list, target]])
            driver.modalScope = ModalScopeCover(droppedCount: 3, frames: [modal])
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_ov_00"),
                                                          direction: "down", maxSwipes: 2, occlusionGuard: false))
            return (outcome, driver)
        }
        let sheet = FTRect(x: 0, y: 60, width: 400, height: 740)
        for (name, row) in [("見切れ", FTRect(x: 0, y: -30, width: 400, height: 60)), ("縁の薄い片", FTRect(x: 0, y: 0, width: 400, height: 20))] {
            let (refused, gated) = await run(row, modal: sheet)
            guard case .failed(let message) = refused.status else { XCTFail("\(name): \(refused.status)"); continue }
            XCTAssertTrue(message.description.contains("scroll search not started"), "\(name): \(message.description)")
            XCTAssertTrue(gated.swipeDirections.isEmpty && gated.dragCalls.isEmpty, "\(name): 寄せた \(gated.swipeDirections) \(gated.dragCalls)")

            let (_, nudged) = await run(row, modal: FTRect(x: 0, y: 0, width: 400, height: 800))
            XCTAssertFalse(nudged.swipeDirections.isEmpty && nudged.dragCalls.isEmpty, "\(name): 全画面のモーダルなら寄せる(陽性対照)")
        }
    }

    /// 関所が断る前に、背面の容器のモーダルの外の点で届く先を聞く。実測の A9(畳んだシート 28,790.9 346x55・背面の一覧 0,163 402x711)は
    /// 背面の一覧に届く → 外して払う。届かない(アラート・CMP のダイアログ = lands [])・分からない(unresolved)・xcuitest モード(主が in-app でない)・
    /// 自前描画・フレームワーク不明・モーダルの中の要素にも届く(区別できない答え)・キーボード表示中は断るまま。外した探索は聞いた容器へ固定する
    func testGateIsLiftedOnlyWhenTheTouchReachesTheContainerBehind() async {
        var lastExecutor: StepExecutor?
        func run(lands: TouchLandsResponse?, inApp: Bool = true, framework: AppUIFramework? = .swiftUI,
                 modal: FTRect = FTRect(x: 28, y: 790.9, width: 346, height: 55.1), extra: [ElementInfo] = [],
                 keyboard: FTRect? = nil) async -> (StepOutcome, FakeAppDriver) {
            var list = ElementInfo(ref: 3, type: "collectionView", identifier: "list_main", label: nil, value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 0, y: 163, width: 402, height: 711), depth: 1)
            list.scrollable = true
            let row = ElementInfo(ref: 4, type: "button", identifier: "row_main_10", label: "行 10", value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 0, y: 200, width: 402, height: 56), depth: 2)
            // 木の親子: row は list の子・extra は既定で根の兄弟(keptDepth を持つものはそのまま = list の子として並べられる)
            var elements = [list, row] + extra
            for i in elements.indices where elements[i].keptDepth == nil { elements[i].keptDepth = i == 1 ? 1 : 0 }
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements])
            driver.modalScope = ModalScopeCover(droppedCount: 1, frames: [modal])
            driver.touchLandsAnswer = lands
            driver.keyboardFrame = keyboard
            let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: inApp, isAndroid: false, tunables: RunTunables(),
                                        uiFramework: framework)
            lastExecutor = executor
            let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_main_33"),
                                                          direction: "down", maxSwipes: 2, occlusionGuard: false))
            return (outcome, driver)
        }
        let reaches = TouchLandsResponse(receiver: "CellHostingView", lands: [3], unresolved: [])
        // モーダルの中の要素(ref 6)も同じ照会に載せる
        let mini = ElementInfo(ref: 6, type: "button", identifier: "btn_mini_play", label: "再生", value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 300, y: 792, width: 44, height: 8), depth: 1)  // 偽ドライバの画面は 400x800
        // シートの下に続く一覧の行(list の子)は載せない・枠から少しはみ出すシートの中身(グラバー)は載せる
        var underSheet = ElementInfo(ref: 8, type: "button", identifier: "row_main_11", label: "行 11", value: nil, placeholder: nil,
                                     enabled: true, frame: FTRect(x: 0, y: 792, width: 402, height: 8), depth: 2)
        underSheet.keptDepth = 1
        let grabber = ElementInfo(ref: 9, type: "other", identifier: "grabber", label: nil, value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 180, y: 786, width: 40, height: 6), depth: 1)
        let (_, lifted) = await run(lands: reaches, extra: [underSheet, mini, grabber])
        XCTAssertEqual(lastExecutor?.liftedModalFramesThisStep, [FTRect(x: 28, y: 790.9, width: 346, height: 55.1)], "外した枠を記録する")
        XCTAssertFalse(lifted.swipeDirections.isEmpty && lifted.dragCalls.isEmpty, "背面に届くなら払う")
        XCTAssertEqual(lifted.touchLandsAsked.first?.refs, [3, 6, 9])
        // 外した探索は聞いた容器へ固定する = 払いの始点は背面の一覧の中(枠なしの nil の道筋では in-app が窓の中央の容器を選ぶ)
        XCTAssertFalse(lifted.swipePaths.isEmpty)
        for path in lifted.swipePaths {
            guard let path else { XCTFail("枠なしで払った"); continue }
            XCTAssertTrue(FTRect(x: 0, y: 163, width: 402, height: 711).containsClosed(x: path.fromX, y: path.fromY), "\(path)")
        }
        // 払う軸と違う軸にしか動かない容器は候補に数えない(横の帯が外にあっても縦の探索は外れる)
        var tabs = ElementInfo(ref: 7, type: "scrollView", identifier: "tabs", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 100, width: 402, height: 60), depth: 1)
        tabs.scrollable = true
        tabs.scrollActions = ["left", "right"]
        let (_, liftedWithTabs) = await run(lands: reaches, extra: [tabs])
        XCTAssertFalse(liftedWithTabs.swipeDirections.isEmpty && liftedWithTabs.dragCalls.isEmpty, "横だけの容器は数えない")
        if let p = lifted.touchLandsAsked.first {
            XCTAssertFalse(FTRect(x: 28, y: 790.9, width: 346, height: 55.1).containsClosed(x: p.x, y: p.y), "点はモーダルの外")
        }
        var strip = ElementInfo(ref: 5, type: "scrollView", identifier: "strip", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 100, width: 402, height: 60), depth: 1)
        strip.scrollable = true
        let cases: [(String, TouchLandsResponse?, Bool, AppUIFramework?, FTRect, [ElementInfo])] = [
            ("届かない", TouchLandsResponse(receiver: "UIView", lands: [], unresolved: []), true, .swiftUI, FTRect(x: 28, y: 790.9, width: 346, height: 55.1), []),
            ("分からない", TouchLandsResponse(receiver: nil, lands: [], unresolved: [3]), true, .swiftUI, FTRect(x: 28, y: 790.9, width: 346, height: 55.1), []),
            ("答え無し", nil, true, .swiftUI, FTRect(x: 28, y: 790.9, width: 346, height: 55.1), []),
            ("xcuitest", reaches, false, .swiftUI, FTRect(x: 28, y: 790.9, width: 346, height: 55.1), []),
            ("自前描画", reaches, true, .compose, FTRect(x: 28, y: 790.9, width: 346, height: 55.1), []),
            ("不明", reaches, true, nil, FTRect(x: 28, y: 790.9, width: 346, height: 55.1), []),
            ("道筋の帯にモーダル", reaches, true, .swiftUI, FTRect(x: 8, y: 415, width: 386, height: 451), []),
            ("外の容器が2つ", reaches, true, .swiftUI, FTRect(x: 28, y: 790.9, width: 346, height: 55.1), [strip]),
            ("モーダルの中にも届く", TouchLandsResponse(receiver: "UIHostingView", lands: [3, 6], unresolved: []), true, .swiftUI,
             FTRect(x: 28, y: 790.9, width: 346, height: 55.1), [mini]),
            ("キーボード表示中", reaches, true, .swiftUI, FTRect(x: 28, y: 790.9, width: 346, height: 55.1), [])]
        for (name, lands, inApp, framework, modal, extra) in cases {
            let (outcome, driver) = await run(lands: lands, inApp: inApp, framework: framework, modal: modal, extra: extra,
                                              keyboard: name == "キーボード表示中" ? FTRect(x: 0, y: 538, width: 402, height: 336) : nil)
            guard case .failed(let message) = outcome.status else { XCTFail("\(name): \(outcome.status)"); continue }
            XCTAssertTrue(message.description.contains("scroll search not started"), "\(name): \(message.description)")
            XCTAssertTrue(driver.swipeDirections.isEmpty && driver.dragCalls.isEmpty, "\(name): 払った")
            if ["xcuitest", "自前描画", "不明", "道筋の帯にモーダル", "外の容器が2つ", "キーボード表示中"].contains(name) {
                XCTAssertTrue(driver.touchLandsAsked.isEmpty, "\(name): 聞いた")
            }
        }
    }

    /// 関所を外した探索で見つけた対象が一覧の縁で見切れたら、ドラッグを撃たず聞いた一覧の中の払いで寄せてから押す(A9 の実測の形:
    /// 払い1本で 355pt 送った先で行が下の縁で見切れた)
    func testClippedFindBehindTheLiftedModalIsSwipedInsideTheListThenTouched() async {
        var list = ElementInfo(ref: 3, type: "collectionView", identifier: "list_main", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 450, width: 400, height: 424), depth: 1)  // 幅は偽ドライバの画面(400)以下 = 収まらない要素は見切れと数えない
        list.scrollable = true
        list.keptDepth = 0
        func row(_ n: Int, y: Double) -> ElementInfo {
            var e = ElementInfo(ref: 10 + n, type: "button", identifier: "row_main_\(n)", label: "行 \(n)", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: y, width: 400, height: 56), depth: 2)
            e.keptDepth = 1
            return e
        }
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [list, row(10, y: 500)],
            [list, row(20, y: 500), row(33, y: 760)],   // 中心は画面の中・下の縁(画面 800)で見切れ
            [list, row(20, y: 460), row(33, y: 600)]])
        driver.advancesOnSends = true
        driver.modalScope = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 28, y: 455, width: 346, height: 40)])  // 一覧の上部(払いの帯の外)・見切れた行と重ならない
        driver.touchLandsAnswer = TouchLandsResponse(receiver: "CellHostingView", lands: [3], unresolved: [])
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables(),
                                    uiFramework: .swiftUI)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_main_33"),
                                                      direction: "down", maxSwipes: 4, occlusionGuard: false))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.swipePaths.count, 2, "探索の払い + 寄せの払い")
        for path in driver.swipePaths {
            guard let path else { XCTFail("枠なしで払った"); continue }
            XCTAssertTrue(FTRect(x: 0, y: 450, width: 400, height: 424).containsClosed(x: path.fromX, y: path.fromY), "\(path)")
        }
        // 寄せの払いは見切れの量(16pt + 余白 24 → 下限 60)まで縮める = 全長の払いで反対の縁へ行き過ぎない
        if driver.swipePaths.count == 2, let first = driver.swipePaths[0], let nudge = driver.swipePaths[1] {
            XCTAssertEqual(abs(nudge.toY - nudge.fromY), 60, accuracy: 0.01)
            XCTAssertLessThan(abs(nudge.toY - nudge.fromY), abs(first.toY - first.fromY))
        }
        XCTAssertTrue(driver.dragCalls.isEmpty, "\(driver.dragCalls)")
        XCTAssertTrue(driver.log.entries.contains { $0.hasPrefix("primary.tap") }, "寄せた後に押す")
    }

    /// 関所を外した探索で、対象が縁に薄く(押せる大きさ未満)見えただけなら、ドラッグでなく聞いた一覧の中の払いで送ってから押す
    func testSliverBehindTheLiftedModalIsSwipedInsideTheListThenTouched() async {
        var list = ElementInfo(ref: 3, type: "collectionView", identifier: "list_main", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 163, width: 402, height: 711), depth: 1)
        list.scrollable = true
        list.keptDepth = 0
        func row(_ n: Int, y: Double, height: Double) -> ElementInfo {
            var e = ElementInfo(ref: 10 + n, type: "button", identifier: "row_main_\(n)", label: "行 \(n)", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: y, width: 402, height: height), depth: 2)
            e.keptDepth = 1
            return e
        }
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [list, row(10, y: 300, height: 56)],
            [list, row(33, y: 163, height: 6), row(34, y: 169, height: 56)],   // 指を下へ送った先の縁(上端)に 6pt だけ
            [list, row(33, y: 400, height: 56)]])
        driver.advancesOnSends = true
        driver.modalScope = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 28, y: 790.9, width: 346, height: 55.1)])
        driver.touchLandsAnswer = TouchLandsResponse(receiver: "CellHostingView", lands: [3], unresolved: [])
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables(),
                                    uiFramework: .swiftUI)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_main_33"),
                                                      direction: "down", maxSwipes: 4, occlusionGuard: false))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.swipePaths.count, 2, "探索の払い + 縁の寄せの払い")
        for path in driver.swipePaths {
            guard let path else { XCTFail("枠なしで払った"); continue }
            XCTAssertTrue(FTRect(x: 0, y: 163, width: 402, height: 711).containsClosed(x: path.fromX, y: path.fromY), "\(path)")
        }
        XCTAssertTrue(driver.dragCalls.isEmpty, "\(driver.dragCalls)")
        XCTAssertTrue(driver.log.entries.contains { $0.hasPrefix("primary.tap") }, "送った後に押す")
    }

    /// 関所を外したステップは座標ドラッグ(遅いドラッグ・ヒント跳躍・空打ち)を撃たない(どの矩形から組んだドラッグでも = シートから離れた枠でも)。
    /// 外した事実(枠)は探索が記録し、次のステップの始めに消える
    func testDragsAreNotSentInAStepThatLiftedTheModalGate() async {
        let sheet = FTRect(x: 0, y: 600, width: 400, height: 200)
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        let whole = FTRect(x: 0, y: 0, width: 400, height: 500)   // シートに掛からない枠
        for lifted in [nil, [sheet]] as [[FTRect]?] {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]])
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            executor.liftedModalFramesThisStep = lifted
            var phase = StepExecutor.PhaseAccumulator()
            let slow = await executor.slowDrag(jump: 200, container: whole, screen: screen, phase: &phase)
            let hint = await executor.hintDrag(jump: 200, container: whole, viewport: whole, screen: screen, stopsAtTarget: true, phase: &phase)
            await executor.emptyDrag(x: 200, y: 300, toX: 200, toY: 290)
            XCTAssertEqual(slow, lifted == nil, "slowDrag \(String(describing: lifted))")
            XCTAssertEqual(hint != nil, lifted == nil, "hintDrag \(String(describing: lifted))")
            XCTAssertEqual(driver.dragCalls.count, lifted == nil ? 3 : 0)
            _ = await executor.execute(FlowStep(action: "hideKeyboard"))
            XCTAssertNil(executor.liftedModalFramesThisStep, "次のステップの始めに消える")
        }
        // 同じステップの次の探索(待ちの探し直し・代替のセレクタ)へは、同じモーダルの申告が残る間だけ持ち越す(関所を通る前の見切れの寄せも
        // ドラッグを撃たない側)。申告が消えたら捨て、枠が変わったら新旧の枠の和で残す
        let target = ElementInfo(ref: 1, type: "button", identifier: "x", label: nil, value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 100, y: 100, width: 100, height: 40), depth: 0)
        let moved = FTRect(x: 0, y: 500, width: 400, height: 300)
        for (reported, kept) in [(nil, nil), ([sheet], [sheet]), ([moved], [sheet, moved])] as [([FTRect]?, [FTRect]?)] {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[target]])
            driver.modalScope = reported.map { ModalScopeCover(droppedCount: 1, frames: $0) }
            let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            executor.liftedModalFramesThisStep = [sheet]
            executor.liftedContainerFrameThisStep = whole
            var phase = StepExecutor.PhaseAccumulator()
            _ = try? await executor.runScrollSearch(step: FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down"), phase: &phase)
            XCTAssertEqual(executor.liftedModalFramesThisStep, kept, "\(String(describing: reported))")
            XCTAssertEqual(executor.liftedContainerFrameThisStep, kept == nil ? nil : whole)
        }
        // 固定し直し: 同じ申告なら枠なしの探索を聞いた容器へ固定する
        let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]]), isAndroid: false, tunables: RunTunables())
        executor.liftedModalFramesThisStep = [sheet]
        executor.liftedContainerFrameThisStep = whole
        var pinned = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down")
        executor.reconcileLiftedModal(SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0,
                                                       modalScope: ModalScopeCover(droppedCount: 1, frames: [sheet])), searchStep: &pinned)
        XCTAssertEqual(pinned.scrollFrameRect, whole)
        var notPinned = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down")
        executor.reconcileLiftedModal(SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0,
                                                       modalScope: ModalScopeCover(droppedCount: 1, frames: [moved])), searchStep: &notPinned)
        XCTAssertNil(notPinned.scrollFrameRect, "枠が変わったら固定し直さない")
    }

    /// 関所を外したステップの触る操作は、容器の外の残り・縁にまたがる対象を押さない(救済・寄せはドラッグか聞いていない払いを撃つ)。
    /// 外していない・触らない操作・容器の中に収まる対象は nil
    func testLiftedStepDoesNotTouchATargetOutsideOrAcrossTheListEdge() {
        var list = ElementInfo(ref: 3, type: "collectionView", identifier: "list_main", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 163, width: 400, height: 500), depth: 0)
        list.scrollable = true
        func row(_ y: Double) -> ElementInfo {
            ElementInfo(ref: 4, type: "button", identifier: "row", label: "行", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: y, width: 400, height: 56), depth: 1)
        }
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "row"))
        let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]]), isAndroid: false,
                                    tunables: RunTunables())
        func refusal(_ element: ElementInfo, ghost: Bool = false, action: String = "tap") -> String? {
            let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [list, element], truncatedCount: 0)
            return executor.liftedEdgeRefusal(element, ghost: ghost, action: action, step: step, in: snapshot)
        }
        XCTAssertNil(refusal(row(640)), "外していない")
        executor.liftedModalFramesThisStep = [FTRect(x: 28, y: 700, width: 346, height: 55)]
        XCTAssertTrue(refusal(row(640))?.contains("across the edge of its list") == true, "縁にまたがる")
        XCTAssertNotNil(refusal(row(300), ghost: true), "容器の外の残り")
        XCTAssertNil(refusal(row(300)), "容器の中に収まる")
        XCTAssertNil(refusal(row(640), action: "select"), "掴むだけの操作")
        XCTAssertNotNil(refusal(row(640), action: "type"), "焦点のタップを撃つ type")
        XCTAssertNotNil(refusal(row(690)), "中心がシートの枠の中")
        // 絞るのは聞いた容器の子孫だけ = シート自身のボタン(容器の兄弟)は押せる
        executor.liftedContainerFrameThisStep = list.frame
        var keptList = list
        keptList.keptDepth = 0
        var inList = row(690)
        inList.keptDepth = 1
        var sheetButton = ElementInfo(ref: 9, type: "button", identifier: "btn_sheet", label: "再生", value: nil, placeholder: nil,
                                      enabled: true, frame: FTRect(x: 300, y: 710, width: 44, height: 30), depth: 0)
        sheetButton.keptDepth = 0
        // 背面の他の部品(一覧の兄弟のバー)で、縁がシートの枠から出ているものは押さない(シート自身とは言えない)
        var bar = ElementInfo(ref: 10, type: "button", identifier: "btn_bar", label: "バー", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 720, width: 400, height: 50), depth: 0)
        bar.keptDepth = 0
        let tree = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [keptList, inList, sheetButton, bar], truncatedCount: 0)
        XCTAssertNotNil(executor.liftedEdgeRefusal(inList, ghost: false, action: "tap", step: step, in: tree), "一覧の行")
        XCTAssertNil(executor.liftedEdgeRefusal(sheetButton, ghost: true, action: "tap", step: step, in: tree), "シートのボタン")
        XCTAssertNotNil(executor.liftedEdgeRefusal(bar, ghost: false, action: "tap", step: step, in: tree), "背面のバー")
        // keptDepth の欠けた木は子孫か分からない = 押さない側
        var noDepth = inList
        noDepth.keptDepth = nil
        XCTAssertNotNil(executor.liftedEdgeRefusal(noDepth, ghost: false, action: "tap", step: step,
                                                   in: SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [keptList, noDepth], truncatedCount: 0)))
        // exist(scroll:) も中心がシートの下の対象を緑にしない(シート自身のボタンは緑のまま)
        XCTAssertNotNil(executor.liftedUnderSheetRefusal(inList, step: step, in: tree))
        XCTAssertNil(executor.liftedUnderSheetRefusal(sheetButton, step: step, in: tree))
        XCTAssertNil(executor.liftedUnderSheetRefusal(row(300), step: step, in: tree))
        XCTAssertNil(executor.liftedEdgeRefusal(nil, ghost: true, action: "tap", step: step,
                                                in: SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0)))
    }

    /// 関所を外した探索で、一覧の中だがシートの下にある行は見えていないと数え、縮めた払いで寄せてから押す
    func testRowUnderTheLiftedSheetIsSwipedOutBeforeTouching() async {
        var list = ElementInfo(ref: 3, type: "collectionView", identifier: "list_main", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 163, width: 400, height: 600), depth: 1)
        list.scrollable = true
        list.keptDepth = 0
        func row(_ n: Int, y: Double) -> ElementInfo {
            var e = ElementInfo(ref: 10 + n, type: "button", identifier: "row_main_\(n)", label: "行 \(n)", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: y, width: 400, height: 56), depth: 2)
            e.keptDepth = 1
            return e
        }
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [list, row(10, y: 300)],
            [list, row(20, y: 400), row(33, y: 702)],   // 一覧の中(下端 763)だが中心 730 はシート(700〜755)の下
            [list, row(20, y: 300), row(33, y: 600)]])
        driver.advancesOnSends = true
        driver.modalScope = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 28, y: 700, width: 346, height: 55)])
        driver.touchLandsAnswer = TouchLandsResponse(receiver: "CellHostingView", lands: [3], unresolved: [])
        let executor = StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables(),
                                    uiFramework: .swiftUI)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_main_33"),
                                                      direction: "down", maxSwipes: 4, occlusionGuard: false))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.swipePaths.count, 2, "探索の払い + シートの下から出す払い")
        if driver.swipePaths.count == 2, let nudge = driver.swipePaths[1] {
            XCTAssertEqual(abs(nudge.toY - nudge.fromY), 82, accuracy: 0.01, "758 − 700 + 余白 24")
        }
        XCTAssertTrue(driver.dragCalls.isEmpty, "\(driver.dragCalls)")
        XCTAssertTrue(driver.log.entries.contains { $0.hasPrefix("primary.tap") })
    }

    /// 見切れの枠は払う軸と直交する幅を丸ごと持つ帯から選ぶ(中ほどに浮いたシートの両脇の柱を選ばない)。無ければ nil
    func testUncoveredBandSpansTheCrossAxis() {
        let list = FTRect(x: 0, y: 163, width: 400, height: 600)
        let floating = FTRect(x: 40, y: 200, width: 320, height: 540)
        XCTAssertEqual(ScrollSearchVerdict.largestUncoveredPiece(of: list, holes: [floating])?.width, 40, "向きを見ないと柱")
        XCTAssertEqual(ScrollSearchVerdict.largestUncoveredPiece(of: list, holes: [floating], spanningAcross: true),
                       FTRect(x: 0, y: 163, width: 400, height: 37))
        XCTAssertEqual(ScrollSearchVerdict.largestUncoveredPiece(of: list, holes: [FTRect(x: 28, y: 700, width: 346, height: 55)], spanningAcross: true),
                       FTRect(x: 0, y: 163, width: 400, height: 537))
        XCTAssertNil(ScrollSearchVerdict.largestUncoveredPiece(of: list, holes: [list], spanningAcross: true))
        XCTAssertEqual(ScrollSearchVerdict.bandSpanTolerance, 0.5)
    }

    func testShortenedNudgeKeepsTheStartAndClampsTheLength() {
        let p = FTSwipePath(fromX: 200, fromY: 700, toX: 200, toY: 300)
        XCTAssertEqual(ScrollGeometry.shortenedNudge(p, distance: 100).toY, 600, accuracy: 0.001)
        XCTAssertEqual(ScrollGeometry.shortenedNudge(p, distance: 10).toY, 650, accuracy: 0.001, "下限 minimumDragDistance")
        XCTAssertEqual(ScrollGeometry.shortenedNudge(p, distance: .infinity), p)
        XCTAssertEqual(ScrollGeometry.shortenedNudge(p, distance: 100).fromY, 700)
    }

    /// 関所を外した探索の止め(払いの道筋が作れない)は対象の有無を確かめていない扱い(notExist を緑にしない)・外していなければ nil
    func testLiftedStopsAreNotReadAsAbsence() {
        let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]]), isAndroid: false,
                                    tunables: RunTunables())
        let step = FlowStep(action: "notExist", locator: FlowLocator(id: "row"))
        XCTAssertNil(executor.liftedNoPathRefusal(step: step, viaXCUITest: false, hintJumps: 0, swipes: 1))
        executor.liftedModalFramesThisStep = [FTRect(x: 28, y: 700, width: 346, height: 55)]
        for stopped in [executor.liftedNoPathRefusal(step: step, viaXCUITest: false, hintJumps: 0, swipes: 1)] {
            guard let stopped else { XCTFail("止めていない"); continue }
            XCTAssertTrue(stopped.stoppedBehindSheet)
            XCTAssertTrue(ScrollSearchVerdict.searchStoppedWithoutLooking(stopped))
        }
    }

    /// `dragGesture` の余白の既定値を固定する(テストが差し替えで値を明示していると既定を戻す変更が緑のまま通る)
    func testDragGestureMarginRatioIsPinned() {
        XCTAssertEqual(ScrollGeometry.dragGestureMarginRatio, 0.15)
    }

    /// 名指した容器があればそれを背面の容器として聞く(外の候補が複数でもよい。名指しに一致する容器が2つなら聞かない)。
    /// 帯の余白はステップの払いの余白に従う(狭い余白なら下端の畳んだシートも道筋に掛かる)
    func testBehindModalProbeUsesTheNamedContainer() {
        func scrollable(_ ref: Int, _ frame: FTRect) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: "scrollView", identifier: "s\(ref)", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: frame, depth: 1)
            e.scrollable = true
            e.keptDepth = 0
            return e
        }
        let a = scrollable(1, FTRect(x: 0, y: 163, width: 402, height: 600)), b = scrollable(2, FTRect(x: 0, y: 100, width: 402, height: 60))
        let scope = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 28, y: 790, width: 346, height: 55)])
        let m = ScrollSearchVerdict.behindModalSwipeMargin(FlowStep(action: "tap"), vertical: true)
        XCTAssertEqual(m, 0.25)
        var huge = FlowStep(action: "tap")
        huge.startMarginRatio = .nan
        XCTAssertEqual(ScrollSearchVerdict.behindModalSwipeMargin(huge, vertical: true), 0, "NaN は払いと同じく 0 に挟む")
        XCTAssertNil(ScrollSearchVerdict.behindModalProbe(scope, named: nil, elements: [a, b], screen: screen, vertical: true, margin: m))
        XCTAssertEqual(ScrollSearchVerdict.behindModalProbe(scope, named: b.frame, elements: [a, b], screen: screen, vertical: true, margin: m)?.container.ref, 2)
        let tall = scrollable(3, FTRect(x: 0, y: 163, width: 402, height: 711))
        XCTAssertNotNil(ScrollSearchVerdict.behindModalProbe(scope, named: tall.frame, elements: [tall], screen: screen, vertical: true, margin: m))
        var narrow = FlowStep(action: "tap")
        narrow.startMarginRatio = 0.05
        let n = ScrollSearchVerdict.behindModalSwipeMargin(narrow, vertical: true)
        XCTAssertEqual(n, 0.05)
        XCTAssertNil(ScrollSearchVerdict.behindModalProbe(scope, named: tall.frame, elements: [tall], screen: screen, vertical: true, margin: n),
                     "余白 0.05 の道筋は 163+711×0.95 = 838 まで = シート 790〜845 に掛かる")
    }

    /// 名指しの枠を広げるドラッグは材料を求めない(背面を操作できる半開きのシート = E2EY-CMP の xcuitest は申告・グラバー・暗幕が木に無い)。
    /// 注記の判定(`isPlausibleSheet`)は材料を求めたまま
    func testNamedFrameMayExpandWithoutEvidenceButHintStillNeedsIt() {
        let sheet = FTRect(x: 0, y: 400, width: 402, height: 474)
        let portrait = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [], truncatedCount: 0)
        XCTAssertTrue(SheetGeometry.mayExpandNamedFrame(sheet, in: portrait))
        XCTAssertFalse(SheetGeometry.isPlausibleSheet(frame: sheet, in: portrait))
        let landscape = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402), elements: [], truncatedCount: 0)
        XCTAssertFalse(SheetGeometry.mayExpandNamedFrame(FTRect(x: 0, y: 150, width: 874, height: 252), in: landscape))
    }

    /// 探索の始めにモーダルが開いていて、送りの後の読みで申告が消えたら止めて断る(裏を押さない。CMP のメニューの形)。
    /// 申告が残る探索(シートの中の一覧)は止めない(陽性対照)
    func testSearchStopsWhenItsOwnScrollDismissedTheModal() async {
        func run(_ sequence: [ModalScopeCover?]) async -> (StepOutcome, FakeAppDriver) {
            var menu = ElementInfo(ref: 2, type: "other", identifier: "menu", label: nil, value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 16, y: 198, width: 112, height: 144), depth: 1)
            menu.scrollable = true
            let item = ElementInfo(ref: 3, type: "button", identifier: "menu_item_copy", label: "Copy", value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 16, y: 200, width: 112, height: 40), depth: 2)
            let back = ElementInfo(ref: 4, type: "button", identifier: "btn_back", label: "Back", value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 4, y: 70, width: 48, height: 48), depth: 1)
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[menu, item], [menu, item], [back]])
            driver.modalScopeSequence = sequence
            let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
                .execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_back"), direction: "down", maxSwipes: 3, occlusionGuard: false))
            return (outcome, driver)
        }
        let open = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 16, y: 198, width: 112, height: 144)])
        let (stopped, driver) = await run([open, open, nil])
        guard case .failed(let message) = stopped.status else { return XCTFail("\(stopped.status)") }
        XCTAssertTrue(message.description.contains("was open when the search began, and after 1 scroll(s) it was no longer reported"), message.description)
        XCTAssertFalse(driver.log.entries.contains { $0.contains(".tap(") }, "\(driver.log.entries)")
        let (kept, keptDriver) = await run([open, open, open])  // 申告が残る = 止めない(同じ1本目の送りの後の読みで対象を見つけて押す)
        guard case .passed = kept.status else { return XCTFail("\(kept.status)") }
        XCTAssertEqual(keptDriver.swipeDirections.count + keptDriver.dragCalls.count, 1, "\(keptDriver.swipeDirections) \(keptDriver.dragCalls)")
    }

    /// モーダルで止めた探索は対象の有無を確かめていない: notExist を緑にせず、select も空要素(skipped)にせず、どちらも「見つからない」を記録しない
    func testModalStoppedSearchIsNotReadAsAbsence() async {
        func run(_ step: FlowStep) async -> StepOutcome {
            let ok = ElementInfo(ref: 1, type: "button", identifier: "btn_ok", label: "OK", value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 100, y: 420, width: 100, height: 40), depth: 1)
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[ok]])
            driver.modalScope = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 85, y: 403, width: 232, height: 96)])
            return await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
        }
        var absent = FlowStep(assert: "notExists", locator: FlowLocator(id: "row_99"), timeout: 0)
        absent.direction = "down"; absent.maxSwipes = 2
        let notExist = await run(absent)
        guard case .failed(let message) = notExist.status else { return XCTFail("\(notExist.status)") }
        XCTAssertTrue(message.description.contains("scroll search not started"), message.description)
        XCTAssertNil(notExist.failureKind)
        let select = await run(FlowStep(action: "select", locator: FlowLocator(id: "row_99"), direction: "down", maxSwipes: 2, occlusionGuard: false))
        guard case .failed = select.status else { return XCTFail("\(select.status)") }
        XCTAssertNil(select.failureKind)
    }

    /// 閉じたと読むのは、申告が消え、もとの枠の外の要素が木に戻ったときだけ。全画面のカバー(呈示元が階層から外れて申告が消える)は閉じたと読まない
    func testModalGoneNeedsElementsBackOutsideItsFrame() {
        let menu = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 16, y: 198, width: 112, height: 144)])
        func tree(_ frames: [FTRect], modal: ModalScopeCover? = nil) -> SnapshotResponse {
            var r = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                     elements: frames.enumerated().map { ElementInfo(ref: $0.offset, type: "button", identifier: "e\($0.offset)", label: nil,
                                                                                     value: nil, placeholder: nil, enabled: true, frame: $0.element, depth: 1) },
                                     truncatedCount: 0)
            r.modalScope = modal
            return r
        }
        XCTAssertTrue(ScrollSearchVerdict.modalGone(start: menu, startElements: [], now: tree([FTRect(x: 4, y: 70, width: 48, height: 48)])))
        XCTAssertFalse(ScrollSearchVerdict.modalGone(start: menu, startElements: [], now: tree([FTRect(x: 20, y: 200, width: 100, height: 40)])))
        XCTAssertFalse(ScrollSearchVerdict.modalGone(start: menu, startElements: [], now: tree([FTRect(x: 4, y: 70, width: 48, height: 48)], modal: menu)))
        let cover = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 0, width: 402, height: 874)])
        XCTAssertFalse(ScrollSearchVerdict.modalGone(start: cover, startElements: [], now: tree([FTRect(x: 16, y: 300, width: 370, height: 56)])))
    }

    /// 枠が画面のほぼ全体の形(CMP のボトムシート)は、もとの中身が1つも残らず別の要素に替わったときに閉じたと読む。開いたままのカバーは中身が残る
    func testModalGoneReadsAReplacedTreeUnderAnAlmostFullScreenFrame() {
        func el(_ id: String, _ frame: FTRect, scrollable: Bool? = nil) -> ElementInfo {
            var e = ElementInfo(ref: abs(id.hashValue % 100_000), type: "staticText", identifier: id, label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: frame, depth: 1)
            e.scrollable = scrollable
            return e
        }
        func tree(_ elements: [ElementInfo], modal: ModalScopeCover? = nil) -> SnapshotResponse {
            var r = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements, truncatedCount: 0)
            r.modalScope = modal
            return r
        }
        let sheet = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 0, width: 402, height: 838)])
        let list = el("list_sheet", FTRect(x: 0, y: 319, width: 402, height: 519), scrollable: true)
        let rows = (5...8).map { el("row_sheet_0\($0)", FTRect(x: 0, y: Double($0) * 50, width: 402, height: 48)) }
        let behind = [el("btn_back", FTRect(x: 4, y: 70, width: 48, height: 48)), el("txt_sheet_result", FTRect(x: 16, y: 142, width: 200, height: 20))]
        func gone(_ now: SnapshotResponse, from start: [ElementInfo]) -> Bool {
            ScrollSearchVerdict.modalGone(start: sheet, startElements: start, now: now)
        }
        XCTAssertTrue(gone(tree(behind), from: rows + [list]), "中身が総入れ替え = 閉じた")
        XCTAssertFalse(gone(tree(behind, modal: sheet), from: rows + [list]), "申告が残っている")
        XCTAssertFalse(gone(tree([rows[3]] + behind), from: rows + [list]), "中身が残っている")
        // 始めの行が全部流れ去っても、同じ一覧の中で行が連なって入れ替わった分は開いたままの中身
        let later = (9...12).map { el("row_sheet_0\($0)", FTRect(x: 0, y: Double($0) * 50, width: 402, height: 48)) }
        func inList(_ rows: [ElementInfo], mixed: [ElementInfo] = []) -> [ElementInfo] {
            mixed + [list] + rows.map { var e = $0; e.depth = 2; return e }
        }
        let open = OpenCoverContent(names: ScrollSearchVerdict.contentNames(rows)).extended(by: inList([rows[3]] + later, mixed: behind))
        func goneNow(_ now: [ElementInfo]) -> Bool {
            ScrollSearchVerdict.modalGone(start: sheet, startElements: rows, now: tree(now), open: open)
        }
        XCTAssertFalse(goneNow(later), "開いたまま送った")
        XCTAssertTrue(goneNow(behind), "閉じる途中の読みに裏の要素が混ざっても、裏だけの木は閉じたと読む")
        let moreRows = (20...24).map { el("row_sheet_\($0)", FTRect(x: 0, y: Double($0 - 13) * 50, width: 402, height: 48)) }
        let anonymousList = [el("", list.frame, scrollable: true)]
        XCTAssertFalse(gone(tree(moreRows + anonymousList), from: rows + anonymousList), "行が総入れ替えになっても送れる容器が同じ枠で残る")
        XCTAssertFalse(gone(tree(behind), from: []), "始めの木に名前のある要素が無い")
        let before = tree(rows + [list], modal: sheet)
        XCTAssertNotNil(FrontModalWatch.closed(before: before, after: tree(behind), isAndroid: false), "素の送りの注記も同じ判定")
    }
}
