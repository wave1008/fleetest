// Android の探索で、始めに前面にあった覆い(浮いた窓 = ダイアログ / 始点の下の全面の押せる幕 = シートの暗幕)が払いの後に消えたら、
// 裏で見つけた要素を押さずに止める(`ScrollSearchVerdict.androidCoverAtSearchStart` / `androidCoverGone`)。
// 破ると: 横向きの AlertDialog・BottomSheetDialog で払いが覆いを閉じ、裏のボタンを押して緑
import XCTest
@testable import FTCore

final class AndroidSearchCoverWatchTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)  // 偽ドライバの画面

    private func el(_ ref: Int, _ id: String, _ frame: FTRect, clickable: Bool = false, scrollable: Bool = false) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "view", identifier: id, label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: ref)
        if clickable { e.clickable = true }
        if scrollable { e.scrollable = true }
        return e
    }
    private var scrim: ElementInfo { el(1, "touch_outside", screen, clickable: true) }
    private var behind: [ElementInfo] {
        [el(10, "title", FTRect(x: 0, y: 50, width: 400, height: 40)), el(11, "btn_behind", FTRect(x: 16, y: 500, width: 370, height: 44), clickable: true)]
    }
    private let dialogWindow = FTRect(x: 40, y: 300, width: 320, height: 200)
    private var dialog: [ElementInfo] {
        [el(2, "dialog_root", FTRect(x: 56, y: 316, width: 288, height: 168)), el(3, "btn_ok", FTRect(x: 260, y: 430, width: 70, height: 40), clickable: true)]
    }

    private func run(_ driver: FakeAppDriver, target: String) async -> StepOutcome {
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)
        return await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: target), direction: "down", maxSwipes: 3,
                                               occlusionGuard: false))
    }

    private func assertStoppedWithoutTouching(_ outcome: StepOutcome, _ driver: FakeAppDriver, file: StaticString = #filePath, line: UInt = #line) {
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)", file: file, line: line) }
        XCTAssertTrue(message.description.contains("it was gone, so the search stopped"), message.description, file: file, line: line)
        XCTAssertFalse(driver.log.entries.contains { $0.hasPrefix("primary.tap") }, "裏を押した", file: file, line: line)
    }

    /// 横向きの BottomSheetDialog の形: 始点が暗幕の上 → 払いでシートが閉じ、裏に対象が現れる
    func testSheetClosedByASwipeOnItsScrimStopsTheSearch() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [scrim, el(4, "sheet_row", FTRect(x: 0, y: 650, width: 400, height: 50))],
            behind])
        let outcome = await run(driver, target: "btn_behind")
        assertStoppedWithoutTouching(outcome, driver)
        XCTAssertEqual(driver.swipeDirections.count, 1)
    }

    /// 横向きの AlertDialog の形: 浮いた窓が前面 → 払いで閉じ、前面の窓が全画面に戻って裏に対象が現れる
    /// (窓の行を引けない構成 = 入口の関所が掛からず払う経路)
    func testDialogWindowClosedByASwipeStopsTheSearch() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [dialog, behind])
        driver.activeWindowFrames = [dialogWindow, screen]
        let outcome = await run(driver, target: "btn_behind")
        assertStoppedWithoutTouching(outcome, driver)
    }

    /// 反例: ダイアログが開いたまま中の一覧を送って対象を見つけたら押す
    func testDialogThatStaysOpenKeepsTheSearchGoing() async {
        let list = el(5, "dialog_list", FTRect(x: 56, y: 316, width: 288, height: 100), scrollable: true)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            dialog + [list, el(6, "row_1", FTRect(x: 56, y: 316, width: 288, height: 40))],
            dialog + [list, el(7, "row_9", FTRect(x: 56, y: 340, width: 288, height: 40), clickable: true)]])
        driver.activeWindowFrames = [dialogWindow]
        let outcome = await run(driver, target: "row_9")
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(driver.log.entries.contains { $0.hasPrefix("primary.tap") })
    }

    /// 反例: 暗幕が残ったまま(シートが開いたまま)送った先で見つけたら押す
    func testSheetThatStaysOpenKeepsTheSearchGoing() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [scrim, el(4, "sheet_row", FTRect(x: 0, y: 650, width: 400, height: 50))],
            [scrim, el(8, "sheet_row_9", FTRect(x: 0, y: 650, width: 400, height: 50), clickable: true)]])
        let outcome = await run(driver, target: "sheet_row_9")
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    func testCoverGoneNeedsEvidence() {
        func snap(_ elements: [ElementInfo], window: FTRect?) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0, activeWindowFrame: window)
        }
        let window = AndroidSearchCover.floatingWindow(dialogWindow)
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(window, now: snap(behind, window: screen)))
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(window, now: snap(behind, window: nil)), "窓の申告が無い木では言わない")
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(window, now: snap(dialog, window: dialogWindow)), "開いたまま")
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(window, now: snap([], window: screen)), "空の木では言わない")
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(window, now: snap(dialog, window: screen)), "窓の外の要素が戻っていない")
        // 同じ窓が中身の読み込みで上下に伸びた(幅は同じ)= 閉じていない
        let grown = FTRect(x: dialogWindow.x, y: 0, width: dialogWindow.width, height: screen.height)
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(window, now: snap(dialog + [el(9, "row_far", FTRect(x: 56, y: 700, width: 288, height: 40))],
                                                                              window: grown)), "窓が上下に伸びただけ")
        let sheet = AndroidSearchCover.scrim(frame: screen, identifier: "touch_outside", name: "#touch_outside")
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(sheet, now: snap(behind, window: screen)))
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(sheet, now: snap([scrim], window: screen)))
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(sheet, now: snap([], window: screen)))
        // 裏の画面にも全面の押せる要素(別の id)がある = 暗幕は消えた
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(sheet, now: snap(behind + [el(12, "root_touchable", screen, clickable: true)], window: screen)))
        // キーボードが出て暗幕がその上までに縮んだ = 閉じたとは言わない
        var shrunk = snap([el(1, "touch_outside", FTRect(x: 0, y: 0, width: 400, height: 500), clickable: true)], window: screen)
        shrunk.keyboardShown = true; shrunk.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(sheet, now: shrunk))
        // 窓が閉じて裏の入力欄にキーボードが出ている = 閉じた(キーボードの除外は幕だけ)
        var behindWithKeyboard = snap(behind, window: screen)
        behindWithKeyboard.keyboardShown = true; behindWithKeyboard.keyboardFrame = FTRect(x: 0, y: 500, width: 400, height: 300)
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(window, now: behindWithKeyboard))
    }

    /// 「閉じていない」(`scrimStillOnScreen`)も控えた幕と同じ照合で決める: id のある幕が消えて別の id の全面の押せる要素が残った木で、
    /// 「nothing was dismissed」と言わない(`androidCoverGone` は閉じたと言う)
    func testScrimStillOnScreenMatchesTheRecordedScrim() {
        let other = el(12, "root_touchable", screen, clickable: true)
        let now = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: behind + [other], truncatedCount: 0, activeWindowFrame: screen)
        let sheet = AndroidSearchCover.scrim(frame: screen, identifier: "touch_outside", name: "#touch_outside")
        let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: []), releasesScrollTouch: true, isAndroid: true,
                                    tunables: RunTunables(), uiFramework: .androidView)
        executor.androidCoverAtSearchStart = sheet
        var result = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 1)
        executor.recordSameAxisAreas(&result, step: FlowStep(action: "tap", locator: FlowLocator(id: "x")), snapshot: now, vertical: true, swept: nil)
        XCTAssertFalse(result.scrimStillOnScreen)
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(sheet, now: now), "閉じた側と割れない")
        XCTAssertFalse(ScrollSearchVerdict.scrimStartStopped(name: "#touch_outside", stillOnScreen: result.scrimStillOnScreen)
            .contains("nothing was dismissed"))
        // 控えが無い(id の無い幕)は今のまま = 全面の押せる要素が居れば閉じていない
        executor.androidCoverAtSearchStart = nil
        executor.recordSameAxisAreas(&result, step: FlowStep(action: "tap", locator: FlowLocator(id: "x")), snapshot: now, vertical: true, swept: nil)
        XCTAssertTrue(result.scrimStillOnScreen)
    }

    func testCoverIsRecordedOnlyOnAndroid() {
        let tree = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: dialog, truncatedCount: 0, activeWindowFrame: dialogWindow)
        XCTAssertEqual(ScrollSearchVerdict.androidCoverAtSearchStart(isAndroid: true, path: nil, hasScrollFrame: false, in: tree,
                                                                     finger: .up, intent: .search), .floatingWindow(dialogWindow))
        XCTAssertNil(ScrollSearchVerdict.androidCoverAtSearchStart(isAndroid: false, path: nil, hasScrollFrame: false, in: tree,
                                                                   finger: .up, intent: .search))
        let sheet = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [scrim], truncatedCount: 0, activeWindowFrame: screen)
        XCTAssertNil(ScrollSearchVerdict.androidCoverAtSearchStart(isAndroid: true, path: nil, hasScrollFrame: true, in: sheet,
                                                                   finger: .up, intent: .search), "枠を名指した払いは幕に落ちない")
    }
}
