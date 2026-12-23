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
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 1)
        executor.recordSameAxisAreas(&result, step: FlowStep(action: "tap", locator: FlowLocator(id: "x")), snapshot: now, vertical: true, swept: nil)
        XCTAssertFalse(result.scrimStillOnScreen)
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(sheet, now: now), "閉じた側と割れない")
        XCTAssertFalse(ScrollSearchVerdict.scrimStartStopped(name: "#touch_outside", stillOnScreen: result.scrimStillOnScreen, hasList: true, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up))
            .contains("nothing was dismissed"))
        // 控えが無い(id の無い幕)は今のまま = 全面の押せる要素が居れば閉じていない
        executor.androidCoverAtSearchStart = nil
        executor.recordSameAxisAreas(&result, step: FlowStep(action: "tap", locator: FlowLocator(id: "x")), snapshot: now, vertical: true, swept: nil)
        XCTAssertTrue(result.scrimStillOnScreen)
    }

    private func dismissible(_ ref: Int, _ id: String?, _ frame: FTRect, label: String? = nil, clickable: Bool = true) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "Clickable", identifier: id, label: label, value: nil, placeholder: nil,
                            enabled: true, frame: frame, depth: ref)
        e.clickable = clickable
        e.stateActions = ["expand", "dismiss"]
        return e
    }

    /// RN のメニューの形: 全面の暗幕の上の始点に裏の文字の縁が重なる(`coveringScrim` は外す)→ 払いで閉じたら止める。
    /// 既定の始点: `direction` は指の向き(DSL の `scroll: .up` = 指は下)で、指が下の払いは画面の 0.3 = (200,240) から始まる
    func testFullScreenScrimOverlappedAtTheStartIsStillRecorded() async {
        let scrimNoID = el(1, "", screen, clickable: true)
        var noID = scrimNoID; noID.identifier = nil
        let edge = el(20, "txt_result", FTRect(x: 16, y: 200, width: 370, height: 41))  // 下端 241 が始点の 240 にかかる
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [edge, noID, el(21, "menu_item", FTRect(x: 16, y: 100, width: 150, height: 48), clickable: true)],
            behind])
        let outcome = await run(driver, target: "btn_behind")
        assertStoppedWithoutTouching(outcome, driver)
    }

    /// Flutter の横向きのシートの形: 全面でない暗幕が `dismiss` を申告し、始点はその上 → 払いで閉じたら止める
    func testDismissibleScrimUnderTheStartIsRecorded() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [dismissible(1, nil, FTRect(x: 0, y: 0, width: 400, height: 560), label: "Scrim"), el(4, "sheet_row", FTRect(x: 0, y: 600, width: 400, height: 50))],
            behind])
        let outcome = await run(driver, target: "btn_behind")
        assertStoppedWithoutTouching(outcome, driver)
    }

    /// CMP の ModalBottomSheet の形: 始点が木の空白・取っ手が `dismiss` を申告・アプリ自身のダイアログの窓が前面 → 閉じたら止める
    func testVoidStartWithOwnDialogWindowRecordsTheDismissible() async {
        let sheet = [dismissible(2, nil, FTRect(x: 180, y: 600, width: 40, height: 40)), el(4, "sheet_row", FTRect(x: 0, y: 650, width: 400, height: 50))]
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [sheet, behind])
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .compose)
        executor.foregroundWindowLines = { _ in ["Window{x com.app/Main} " + OwnDialogWindows.marker] }
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "down", maxSwipes: 3,
                                                      occlusionGuard: false))
        assertStoppedWithoutTouching(outcome, driver)
    }

    /// 反例: スナックバーの形 = 始点は空白で `dismiss` を申告する要素があるが、アプリ自身のダイアログの窓が無い → 控えない(時間で消えても探索を続ける)
    func testVoidStartWithoutOwnDialogWindowIsNotRecorded() async {
        let snackbar = dismissible(2, nil, FTRect(x: 0, y: 740, width: 400, height: 60), clickable: false)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [el(10, "title", FTRect(x: 0, y: 50, width: 400, height: 40)), snackbar], behind])
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .compose)
        executor.foregroundWindowLines = { _ in [] }
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_behind"), direction: "down", maxSwipes: 3,
                                                      occlusionGuard: false))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    /// 反例: `dismiss` を申告する暗幕が残ったまま(シートが開いたまま)送った先で見つけたら押す
    func testDismissibleThatStaysKeepsTheSearchGoing() async {
        let scrim = dismissible(1, nil, FTRect(x: 0, y: 0, width: 400, height: 560), label: "Scrim")
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [scrim, el(4, "sheet_row", FTRect(x: 0, y: 600, width: 400, height: 50))],
            [scrim, el(8, "sheet_row_9", FTRect(x: 0, y: 600, width: 400, height: 50), clickable: true)]])
        let outcome = await run(driver, target: "sheet_row_9")
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    func testDismissibleGoneMatchesTheSameElement() {
        func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0, activeWindowFrame: screen)
        }
        let handle = dismissible(2, nil, FTRect(x: 180, y: 600, width: 40, height: 40))
        let cover = AndroidSearchCover(dismissible: handle)
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(cover, now: snap(behind)))
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(cover, now: snap([dismissible(9, nil, FTRect(x: 180, y: 100, width: 40, height: 40))])),
                       "広がったシートの取っ手(枠は動く)= 閉じていない")
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(cover, now: snap(behind + [dismissible(9, nil, FTRect(x: 0, y: 740, width: 400, height: 60), label: "Snack")])),
                      "別の dismiss の要素(ラベルが違う)が残っても閉じた")
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(cover, now: snap([])), "空の木では言わない")
        let withID = AndroidSearchCover(dismissible: dismissible(2, "sheet_handle", FTRect(x: 180, y: 600, width: 40, height: 40)))
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(withID, now: snap(behind + [dismissible(9, "other", FTRect(x: 180, y: 600, width: 40, height: 40))])))
    }

    /// 全面でない大きい暗幕(横向きのドロワー): 払いで消え、残った要素が払いの軸へ動いていなければ止める
    func testPartialScrimClosedByASwipeStopsTheSearch() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [el(10, "title", FTRect(x: 0, y: 50, width: 400, height: 40)),
             el(1, "drawer_scrim", FTRect(x: 0, y: 200, width: 400, height: 600), clickable: true)],
            [el(10, "title", FTRect(x: 0, y: 50, width: 400, height: 40)),
             el(11, "btn_behind", FTRect(x: 16, y: 500, width: 370, height: 44), clickable: true)]])
        let outcome = await run(driver, target: "btn_behind")
        assertStoppedWithoutTouching(outcome, driver)
    }

    /// 反例: 読み込み中・再試行の大きいカードが、払いと同じ頃に一覧へ替わった(始めの木に一覧が無い)= 幕が閉じたのではない
    func testLargeCardReplacedByAListKeepsTheSearchGoing() async {
        let title = el(10, "title", FTRect(x: 0, y: 50, width: 400, height: 40))
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [title, el(1, "btn_retry", FTRect(x: 0, y: 200, width: 400, height: 600), clickable: true)],
            [title, el(3, "list", FTRect(x: 0, y: 100, width: 400, height: 700), scrollable: true),
             el(11, "btn_behind", FTRect(x: 16, y: 500, width: 370, height: 44), clickable: true)]])
        let outcome = await run(driver, target: "btn_behind")
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    /// 反例: 始点の下の大きいカードが送りで流れて消えた(残りの行が動く)= 止めない
    func testLargeCardScrolledAwayKeepsTheSearchGoing() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [el(2, "card", FTRect(x: 0, y: 100, width: 400, height: 450), clickable: true),
             el(3, "row", FTRect(x: 0, y: 600, width: 400, height: 50))],
            [el(3, "row", FTRect(x: 0, y: 300, width: 400, height: 50)),
             el(11, "btn_behind", FTRect(x: 16, y: 500, width: 370, height: 44), clickable: true)]])
        let outcome = await run(driver, target: "btn_behind")
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    func testPartialCoverGeometryAndGoneEvidence() {
        func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
        }
        let start = (x: 200.0, y: 240.0)
        let title = el(10, "title", FTRect(x: 0, y: 50, width: 400, height: 40))
        let drawer = el(1, "drawer_scrim", FTRect(x: 180, y: 100, width: 220, height: 700), clickable: true)
        let found = ScrollStartCover.coverUnderSearchStart(in: snap([title, drawer]), at: start, vertical: true)
        guard let cover = found, case .partial = cover else { return XCTFail("\(String(describing: found))") }
        for (name, element) in [("行", el(1, "row", FTRect(x: 0, y: 220, width: 400, height: 60), clickable: true)),
                                ("押せない", el(1, "panel", FTRect(x: 0, y: 100, width: 400, height: 700)))] {
            XCTAssertNil(ScrollStartCover.coverUnderSearchStart(in: snap([title, element]), at: start, vertical: true), name)
        }
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(cover, now: snap([title])))
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(cover, now: snap([title, drawer])), "残っている")
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(cover, now: snap([el(10, "title", FTRect(x: 0, y: 10, width: 400, height: 40))])),
                       "払いの軸へ動いた = 送り")
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(cover, now: snap([el(10, "title", FTRect(x: 40, y: 50, width: 400, height: 40))])),
                      "軸と直交する動きは送りではない")
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(cover, now: snap([el(12, "other", FTRect(x: 0, y: 50, width: 400, height: 40))])),
                       "突き合わせられる要素が無い")
    }

    /// 自前のカード送り: 払ったカードが消えても、次のカードが同じ枠に現れたら閉じたと言わない。前から居た下の層は数えない
    func testPartialCoverReplacedByTheNextCardIsNotGone() {
        let start = (x: 200.0, y: 560.0)
        let frame = FTRect(x: 20, y: 220, width: 360, height: 480)
        let title = el(10, "title", FTRect(x: 0, y: 50, width: 400, height: 40))
        func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0, activeWindowFrame: screen)
        }
        let first = el(1, "card_a", frame, clickable: true)
        guard let cover = ScrollStartCover.coverUnderSearchStart(in: snap([title, first]), at: start, vertical: false),
              case .partial = cover else { return XCTFail("partial expected") }
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(cover, now: snap([title, el(2, "card_b", frame, clickable: true)])))
        let under = el(3, "under", frame, clickable: true)
        guard let top = ScrollStartCover.coverUnderSearchStart(in: snap([title, under, first]), at: start, vertical: false),
              case .partial = top else { return XCTFail("partial expected") }
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(top, now: snap([title, under])), "下の層は前から居た")
    }

    /// 始点の下の覆い(控えだけが使う緩い判定)の幾何: 送れる要素が始点に居れば控えない・キーボード表示中も控えない
    func testCoverUnderSearchStartGeometry() {
        let start = (x: 200.0, y: 560.0)
        func snap(_ elements: [ElementInfo], keyboard: Bool = false) -> SnapshotResponse {
            var s = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0, activeWindowFrame: screen)
            if keyboard { s.keyboardShown = true; s.keyboardFrame = FTRect(x: 0, y: 600, width: 400, height: 200) }
            return s
        }
        let full = el(1, "scrim", screen, clickable: true)
        let text = el(2, "t", FTRect(x: 0, y: 540, width: 400, height: 40))
        XCTAssertEqual(ScrollStartCover.coverUnderSearchStart(in: snap([text, full]), at: start, vertical: true),
                       .scrim(frame: screen, identifier: "scrim", name: TapTargetGeometry.describe(full)))
        XCTAssertNil(ScrollStartCover.coverUnderSearchStart(in: snap([el(3, "list", screen, scrollable: true), full]), at: start, vertical: true), "一覧の上")
        XCTAssertNil(ScrollStartCover.coverUnderSearchStart(in: snap([text, full], keyboard: true), at: start, vertical: true))
        XCTAssertNil(ScrollStartCover.coverUnderSearchStart(in: snap([text]), at: start, vertical: true), "覆いが無い")
        XCTAssertNil(ScrollStartCover.dismissibleBehindVoidStart(in: snap([text, dismissible(4, nil, FTRect(x: 0, y: 700, width: 40, height: 40))]), at: start),
                     "始点が空白でない")
        XCTAssertNotNil(ScrollStartCover.dismissibleBehindVoidStart(in: snap([dismissible(4, nil, FTRect(x: 0, y: 700, width: 40, height: 40))]), at: start))
        XCTAssertNil(ScrollStartCover.dismissibleBehindVoidStart(in: snap([el(5, "x", FTRect(x: 0, y: 700, width: 40, height: 40))]), at: start), "dismiss が無い")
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
