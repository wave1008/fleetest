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
        var stopped = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0)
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
        var result = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0,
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

    // MARK: - モーダルの外から払う探索の門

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
        let tree = snapshot([], modalScope: ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 85, y: 403, width: 232, height: 96)]))
        let text = ScrollSearchVerdict.modalStartRefusal(locator: "#btn", container: nil, start: (x: 201, y: 250),
                                                         modalHint: StepExecutor.modalScopeHint(tree) ?? "")
        XCTAssertTrue(text.contains("nothing was swiped"), text)
        XCTAssertTrue(text.contains("close the modal"), text)
        XCTAssertTrue(text.contains("(201,250)"), text)
        let named = ScrollSearchVerdict.modalStartRefusal(locator: "#btn", container: FTRect(x: 16, y: 158, width: 370, height: 618),
                                                          start: (x: 201, y: 250), modalHint: "")
        XCTAssertTrue(named.contains("(16,158 370x618)"), named)
    }

    /// 送る容器で見る: E2E-CMP のダイアログ (85,403 232x96) の裏の一覧 (16,158 370x618) は、中央 (201,467) がダイアログの枠に入るが
    /// 容器はダイアログに収まらない = 掛かる(始点だけで見て素通りした実測の形)。画面全体のシートの中の一覧は掛からない
    func testContainerBehindADialogIsGatedEvenWhenItsCentreFallsInsideTheDialog() {
        let dialog = ModalScopeCover(droppedCount: 3, frames: [FTRect(x: 85, y: 403, width: 232, height: 96)])
        let list = FTRect(x: 16, y: 158, width: 370, height: 618)
        XCTAssertTrue(ScrollSearchVerdict.searchesOutsideModalScope(dialog, container: list, scrollables: [], start: (x: 201, y: 467)))
        let sheet = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 0, width: 402, height: 824)])
        XCTAssertFalse(ScrollSearchVerdict.searchesOutsideModalScope(sheet, container: list, scrollables: [], start: (x: 201, y: 467)))
        // 容器が分からなければ始点(画面中央)で見る
        XCTAssertFalse(ScrollSearchVerdict.searchesOutsideModalScope(dialog, container: nil, scrollables: [], start: (x: 201, y: 450)))
        XCTAssertTrue(ScrollSearchVerdict.searchesOutsideModalScope(dialog, container: nil, scrollables: [], start: (x: 201, y: 250)))
        XCTAssertFalse(ScrollSearchVerdict.searchesOutsideModalScope(ModalScopeCover(droppedCount: 0, frames: dialog.frames),
                                                                     container: list, scrollables: [], start: (x: 1, y: 1)))
        // 容器を名指さない探索は木のスクロール容器で見る: 裏の一覧だけなら掛かり(中央がダイアログの枠の中でも)、枠の中の一覧があれば掛からない
        XCTAssertTrue(ScrollSearchVerdict.searchesOutsideModalScope(dialog, container: nil, scrollables: [list], start: (x: 201, y: 450)))
        let inSheet = FTRect(x: 0, y: 400, width: 402, height: 400)
        XCTAssertFalse(ScrollSearchVerdict.searchesOutsideModalScope(sheet, container: nil, scrollables: [list, inSheet], start: (x: 201, y: 450)))
    }

    /// 配線: 対象が木に無くモーダルが開いていて、探索の払いの始点(枠なし = 画面中央)が申告の枠の外なら、1本も払わずに断る。
    /// 申告の枠が始点を含めば払う(陽性対照)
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
        let (refused, gated) = await run([FTRect(x: 85, y: 350, width: 232, height: 100)])  // 画面の中央 (200,400) はこの枠の中 = 始点だけで見ると素通りする
        guard case .failed(let message) = refused.status else { return XCTFail("\(refused.status)") }
        XCTAssertTrue(message.description.contains("scroll search not started"), message.description)
        XCTAssertTrue(gated.swipeDirections.isEmpty && gated.dragCalls.isEmpty, "払っていないこと: \(gated.swipeDirections) \(gated.dragCalls)")

        let (_, swiped) = await run([FTRect(x: 0, y: 0, width: 400, height: 800)])
        XCTAssertFalse(swiped.swipeDirections.isEmpty && swiped.dragCalls.isEmpty, "枠の中の始点は払う(陽性対照)")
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
}
