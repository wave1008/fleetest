// 払いの後に、対象の手前の物(申告の無いダイアログ)が消えて対象が現れただけの読みを「送って見つけた」にしない。
// 破ると: RN の入力つきダイアログを開いたままの tap(scroll:) が払いでダイアログを閉じ、裏のボタンを押して ✅(E2EX-RN 6/6)

import XCTest
@testable import FTCore

final class SwipeClosedCoverTests: XCTestCase {
    private func el(_ id: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: w, height: h), depth: 0)
    }
    private var target: ElementInfo { el("btn_fullscreen", 16, 288, 370, 44) }
    private var background: [ElementInfo] { [el("nav_title", 0, 50, 402, 40), target, el("btn_alert", 16, 340, 370, 44)] }
    private var dialog: [ElementInfo] { [el("dlg_prompt", 0, 62, 402, 400), el("field_prompt", 40, 150, 320, 40), el("btn_prompt_ok", 280, 400, 80, 40)] }

    func testDialogClosedByTheSwipeIsReported() {
        let gone = ScrollSearchVerdict.coverClosedBySwipe(previous: background + dialog, now: background, target: target)
        XCTAssertEqual(gone, ["dlg_prompt", "field_prompt", "btn_prompt_ok"])
    }

    /// 反例: 一覧の末尾で行が流れ出るだけの送り(`ids -N +0`)は共通の要素が動く
    func testRowsScrollingOutWhileTheRestMovesIsAScroll() {
        let before = [el("row_1", 16, 100, 370, 56), el("row_2", 16, 160, 370, 56), el("btn_fullscreen", 16, 400, 370, 44)]
        let now = [el("row_2", 16, 40, 370, 56), el("btn_fullscreen", 16, 280, 370, 44)]
        XCTAssertNil(ScrollSearchVerdict.coverClosedBySwipe(previous: before, now: now, target: now[1]))
    }

    func testNewIDsMeanTheContentWasReplacedNotJustUncovered() {
        XCTAssertNil(ScrollSearchVerdict.coverClosedBySwipe(previous: background + dialog,
                                                            now: background + [el("row_new", 0, 600, 402, 50)], target: target))
    }

    func testAVanishedElementThatDidNotCoverTheTargetIsNotACover() {
        let toast = el("toast", 16, 700, 370, 50)
        XCTAssertNil(ScrollSearchVerdict.coverClosedBySwipe(previous: background + [toast], now: background, target: target))
    }

    /// 対象と同じ帯のスナックバー(時間で消える)は覆いと読まない
    func testASnackbarTheSizeOfTheTargetIsNotADialog() {
        let snackbar = el("snackbar", 0, 284, 402, 52)
        XCTAssertNil(ScrollSearchVerdict.coverClosedBySwipe(previous: background + [snackbar], now: background, target: target))
    }

    /// 対象(固定の帯)は不動でも、共通の要素が動いた = 送った払い
    func testAFixedTargetWithMovingNeighboursIsAScroll() {
        let movedTitle = el("nav_title", 0, 20, 402, 40)
        XCTAssertNil(ScrollSearchVerdict.coverClosedBySwipe(previous: background + dialog,
                                                            now: [movedTitle, target, el("btn_alert", 16, 340, 370, 44)], target: target))
    }

    /// 何も消えていない読み(払いが効かなかっただけ)は覆いが閉じたのではない
    func testNothingVanishedIsNotACover() {
        XCTAssertNil(ScrollSearchVerdict.coverClosedBySwipe(previous: background, now: background, target: target))
    }

    func testATargetThatMovedWasScrolledTo() {
        let moved = el("btn_fullscreen", 16, 280, 370, 44)
        XCTAssertNil(ScrollSearchVerdict.coverClosedBySwipe(previous: background + dialog,
                                                            now: [el("nav_title", 0, 50, 402, 40), moved, el("btn_alert", 16, 340, 370, 44)],
                                                            target: moved))
    }

    /// 閉じた手前の物の文は、Android で払う前の木に送れる一覧が無ければ scrollFrame: を勧めない(名指す相手が無い)。iOS は申告の無い木
    /// (in-app の Compose・Flutter)があり「無い」と言えないので勧めたまま
    func testClosedCoverRemedyOffersScrollFrameOnlyWhenAListCanExist() {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        let before = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: background + dialog, truncatedCount: 0)
        let after = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: background, truncatedCount: 0)
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_fullscreen"), direction: "up")
        func text(android: Bool) -> String {
            let executor = StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog()), releasesScrollTouch: true, isAndroid: android,
                                        tunables: RunTunables(), uiFramework: android ? .reactNative : .compose)
            return executor.swipeClosedCoverResult(step: step, element: target, before: before, after: after,
                                                   viaXCUITest: false, hintJumps: 0, swipes: 1)?.immediateRefusal ?? "nil"
        }
        XCTAssertTrue(text(android: false).contains("scrollFrame:"), text(android: false))
        XCTAssertFalse(text(android: true).contains("scrollFrame:"), text(android: true))
        XCTAssertTrue(text(android: true).contains("Close it from the app first"), text(android: true))
    }
}
