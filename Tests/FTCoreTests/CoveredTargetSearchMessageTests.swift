// 探索の対象が木に居て覆いの下のままだった回の失敗文は、「見つからない」・シートを伸ばせ・モーダルを閉じよを言わない。
// 破ると: 半分のシートの裏の行に「element not found」と「シートの中の一覧ならシートを伸ばせ」(伸ばすと逆に深く潜る)を並べる

import XCTest
@testable import FTCore

final class CoveredTargetSearchMessageTests: XCTestCase {
    private func result() -> ScrollSearchResult {
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0,
                                                     swipes: 7, stoppedUnmoving: true, contentEverMoved: true)
        result.containerIsPartialHeight = true
        result.reverseSweepRan = true
        result.reverseSweepReachedStart = true
        result.reverseSweepDrags = 7
        result.coverHint = " (a modal view or popup layer is open; close the modal first)"
        return result
    }

    func testCoveredTargetDropsTheSheetAndModalAdviceAndSaysTheSweepDidNotUncoverIt() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "row_main_38"), direction: "up")
        let message = StepExecutor.scrollNotFoundMessage(step, result(), defaultMaxSwipes: 8,
                                                         headline: "element stayed covered", targetStayedCovered: true)
        XCTAssertTrue(message.hasPrefix("element stayed covered"), message)
        XCTAssertFalse(message.contains(ScrollSearchRemedy.halfOpenSheet), message)
        XCTAssertFalse(message.contains("close the modal"), message)
        XCTAssertTrue(message.contains("did not bring it out from under the cover"), message)
        XCTAssertFalse(message.contains("also found nothing"), message)
    }

    /// 覆いの下でない見つからない回は従来どおり(シートの案内・覆いの申告・逆走査の「見つからなかった」)
    func testUncoveredMissKeepsTheHints() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "row_main_38"), direction: "up")
        let message = StepExecutor.scrollNotFoundMessage(step, result(), defaultMaxSwipes: 8)
        XCTAssertTrue(message.hasPrefix("element not found"), message)
        XCTAssertTrue(message.contains(ScrollSearchRemedy.halfOpenSheet), message)
        XCTAssertTrue(message.contains("close the modal"), message)
        XCTAssertTrue(message.contains("also found nothing"), message)
    }

    private func unmoving() -> ScrollSearchResult {
        var r = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 3,
                                                stoppedUnmoving: true, contentEverMoved: false)
        r.directionMatchedScrollFrameCandidate = "#list_rows"
        return r
    }

    /// 覆い(キーボードを含む)の下のままだった回は、向き・払う上限・容器の案内を重ねない(従っても出せない)。覆いでない回は従来どおり
    func testCoveredStopDropsTheDirectionAndContainerAdvice() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "field"), direction: "up")
        let covered = StepExecutor.scrollNotFoundMessage(step, unmoving(), defaultMaxSwipes: 8,
                                                         headline: "element stayed covered", targetStayedCovered: true)
        XCTAssertFalse(covered.contains("opposite direction"), covered)
        XCTAssertFalse(covered.contains("maxSwipes"), covered)
        XCTAssertFalse(covered.contains("#list_rows"), covered)
        let open = StepExecutor.scrollNotFoundMessage(step, unmoving(), defaultMaxSwipes: 8)
        XCTAssertTrue(open.contains("opposite direction"), open)
        XCTAssertTrue(open.contains("#list_rows"), open)
        // キーボードが出たまま動かなかった回: キーボードの事実は1行目に残し、「scrollFrame を渡すか閉じよ」の対処は覆いの下では重ねない
        var withKeyboard = unmoving()
        withKeyboard.keyboardFrame = FTRect(x: 0, y: 500, width: 402, height: 374)
        let coveredKB = StepExecutor.scrollNotFoundMessage(step, withKeyboard, defaultMaxSwipes: 8,
                                                           headline: "element stayed covered", targetStayedCovered: true)
        XCTAssertTrue(coveredKB.contains("the soft keyboard covers"), coveredKB)
        XCTAssertFalse(coveredKB.contains("Pass scrollFrame or close the keyboard"), coveredKB)
        let openKB = StepExecutor.scrollNotFoundMessage(step, withKeyboard, defaultMaxSwipes: 8)
        XCTAssertTrue(openKB.contains("Pass scrollFrame or close the keyboard"), openKB)
    }

    /// 上へ送り切ったときにキーボードが出たままなら、キーボードの下に隠れた要素の探し方を言う。下への探索・キーボード無しでは言わない
    func testSearchTowardsTheTopNamesTheOpenKeyboard() {
        var reachedTop = unmoving()
        reachedTop.contentEverMoved = true
        reachedTop.keyboardFrame = FTRect(x: 0, y: 470, width: 402, height: 404)
        func message(_ finger: String, _ result: ScrollSearchResult) -> String {
            StepExecutor.scrollNotFoundMessage(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), direction: finger),
                                               result, defaultMaxSwipes: 8)
        }
        let advice = "an element behind the keyboard is not found this way"
        XCTAssertTrue(message("down", reachedTop).contains(advice), message("down", reachedTop))
        XCTAssertFalse(message("up", reachedTop).contains(advice), message("up", reachedTop))
        reachedTop.keyboardFrame = nil
        XCTAssertFalse(message("down", reachedTop).contains(advice), message("down", reachedTop))
    }

    /// 同じ注記を何度足しても1回だけ(払わずに読み直す周で「under the soft keyboard」が10回並んだ)
    func testTraceNoteIsAppendedOnce() {
        var line = "round 3: (16,632 370x56)"
        for _ in 0..<3 { line = StepExecutor.appendingTraceNote(" under the soft keyboard", to: line) }
        XCTAssertEqual(line, "round 3: (16,632 370x56) under the soft keyboard")
    }

    /// 失敗文が括弧書きで載せた注記は、driverFallback の並びから外す(失敗文と並べて出す呼び手で2回出た)
    func testNoteCarriedByTheFailureTextIsDroppedFromTheNoteList() {
        let note = "the swipe started on #nav, which reports it can dismiss"
        let text = "element not found (\(note))"
        XCTAssertNil(StepExecutor.droppingNote(note, carriedBy: text, from: note))
        XCTAssertEqual(StepExecutor.droppingNote(note, carriedBy: text, from: "fell back to XCUITest / " + note), "fell back to XCUITest")
        XCTAssertEqual(StepExecutor.droppingNote(note, carriedBy: text, from: note + " / other"), "other")
        XCTAssertEqual(StepExecutor.droppingNote(note, carriedBy: "element not found", from: note), note, "失敗文に無ければ残す")
        XCTAssertEqual(StepExecutor.droppingNote(note, carriedBy: nil, from: note), note, "成功のステップは残す")
    }

    /// 送りでモーダルが閉じた断りが本体のとき、「覆いが晴れなかった」の括弧書きと対処を重ねない。覆いだけの回は従来どおり言う
    func testModalStoppedRefusalDropsTheBuriedCoverClauseAndRemedy() async {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "field_fruit"), direction: "down")
        let executor = StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog(), snapshotElements: []), releasesScrollTouch: true,
                                    isAndroid: false, tunables: RunTunables())
        executor.scrollSearchBuriedCover = "button \"Close menu\""
        var stopped = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 1)
        stopped.immediateRefusal = "element not found: id=field_fruit — it was gone, so the search stopped"
        stopped.modalStopped = true
        let both = await executor.scrollSearchFailureMessage(step, stopped)
        XCTAssertTrue(both.contains("the search stopped"), both)
        XCTAssertFalse(both.contains("did not clear"), both)
        XCTAssertFalse(both.contains("Close or collapse the cover"), both)
        var plain = stopped
        plain.immediateRefusal = nil
        plain.modalStopped = false
        let buried = await executor.scrollSearchFailureMessage(step, plain)
        XCTAssertTrue(buried.contains("did not clear"), buried)
        XCTAssertTrue(buried.contains("Close or collapse the cover"), buried)
        // 払いで覆いが閉じた断りも覆いの顛末を言っている
        var swiped = stopped
        swiped.modalStopped = false
        swiped.swipeClosedCover = true
        let swipedText = await executor.scrollSearchFailureMessage(step, swiped)
        XCTAssertFalse(swipedText.contains("did not clear"))
        // 覆いを言わない即時の断り(ドラッグの断り等)では括弧書きの事実を残す
        var dragRefused = stopped
        dragRefused.modalStopped = false
        dragRefused.immediateRefusal = "element not found: id=field_fruit — the drag start would be beside a pressable element"
        let kept = await executor.scrollSearchFailureMessage(step, dragRefused)
        XCTAssertTrue(kept.contains("did not clear"), kept)
    }
}
