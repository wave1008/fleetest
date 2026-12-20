// scrollNotFoundMessage の文言が、ツールに言えない帰属を断定せず、逆走査(失敗経路の追加ドラッグ)を隠さないことを固定する。

import XCTest
@testable import FTCore

final class ScrollNotFoundWordingTests: XCTestCase {

    private func step(_ action: String) -> FlowStep {
        FlowStep(action: action, locator: FlowLocator(id: "missing"), direction: "up", maxSwipes: 3)
    }

    private func stopped(moved: Bool, sweepRan: Bool = false,
                         candidate: String? = nil) -> ScrollSearchResult {
        var r = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false,
                                                hintJumps: 0, swipes: 3, stoppedUnmoving: true,
                                                contentEverMoved: moved)
        r.reverseSweepRan = sweepRan
        r.reverseSweepReachedStart = true
        r.reverseSweepDrags = sweepRan ? 2 : 0
        r.directionMatchedScrollFrameCandidate = candidate
        return r
    }

    /// 1度も動かなかった = 「届いていない」と「既に端」をツールは区別できない。片方を断定しない
    func testNeverMovedDoesNotAssertTheSwipesMissedTheArea() {
        let m = StepExecutor.scrollNotFoundMessage(step("scrollTo"), stopped(moved: false), defaultMaxSwipes: 8)
        XCTAssertFalse(m.contains("are not reaching"), m)
        XCTAssertTrue(m.contains("already at its end in this direction"), m)
        XCTAssertTrue(m.contains("did not reach a scrolling area"), m)
    }

    /// 逆走査を撃った失敗は、数に入らない遅いドラッグが走ったことを文中で言う
    func testFailureMentionsTheReverseSweepWhenItRan() {
        let m = StepExecutor.scrollNotFoundMessage(step("scrollTo"), stopped(moved: true, sweepRan: true),
                                                   defaultMaxSwipes: 8)
        XCTAssertTrue(m.contains("reverse sweep of 2 slow drag(s)"), m)
        XCTAssertTrue(m.contains("not counted in the 3 above"), m)
        // 逆走査は開始位置で止める = その手前は探していないことと、逆向きの書き方を言う(探索 11/27 iultra F1)
        XCTAssertTrue(m.contains("was not searched"), m)
        XCTAssertTrue(m.contains("search with direction: .up"), m)  // step の direction は指の向き(up = 下へ送る)= 逆は .up
    }

    /// 撃っていなければ言わない
    func testFailureStaysSilentWhenNoReverseSweepRan() {
        let m = StepExecutor.scrollNotFoundMessage(step("scrollTo"), stopped(moved: true), defaultMaxSwipes: 8)
        XCTAssertFalse(m.contains("reverse sweep"), m)
    }

    /// `scrollFrame:` を取るのは scrollTo だけ。tap / exist には withScroll*(scrollFrame:) を勧める
    func testScrollFrameAdviceMatchesWhatTheCommandAccepts() {
        let r = stopped(moved: false, candidate: "#list")
        let forScrollTo = StepExecutor.scrollNotFoundMessage(step("scrollTo"), r, defaultMaxSwipes: 8)
        XCTAssertTrue(forScrollTo.contains("consider passing scrollFrame:"), forScrollTo)
        XCTAssertTrue(forScrollTo.contains("(scrollFrame: \"#list\")"), forScrollTo)
        let forTap = StepExecutor.scrollNotFoundMessage(step("tap"), r, defaultMaxSwipes: 8)
        XCTAssertFalse(forTap.contains("passing scrollFrame:"), forTap)
        // 指の向き up = 下へ送る探索 → そのまま貼れる withScrollDown を名指しする
        XCTAssertTrue(forTap.contains("withScrollDown(scrollFrame: \"#list\")"), forTap)
    }

    /// 案内のブロックはそのまま貼る行なので、セレクタは Swift の文字列リテラルとしてエスケープする
    func testWithScrollAdviceEscapesTheSelectorAsASwiftLiteral() {
        let r = stopped(moved: false, candidate: #"Say \"hi\" \ there"#)
        let forTap = StepExecutor.scrollNotFoundMessage(step("tap"), r, defaultMaxSwipes: 8)
        XCTAssertTrue(forTap.contains(#"withScrollDown(scrollFrame: "Say \\\"hi\\\" \\ there") { }"#), forTap)
    }

    /// 探索が動いた末に端へ着いたなら、その容器を名指す withScroll* / scrollFrame: の案内は出さない(包んでも同じ端)
    func testNoScrollFrameAdviceWhenTheSearchSweptTheContainerToItsEnd() {
        let r = stopped(moved: true, candidate: "#list")
        for action in ["scrollTo", "tap"] {
            let m = StepExecutor.scrollNotFoundMessage(step(action), r, defaultMaxSwipes: 8)
            XCTAssertFalse(m.contains("scrollFrame:"), m)
            XCTAssertFalse(m.contains("withScroll"), m)
        }
    }

    /// 逆走査が出発点まで戻れず上限で止まった回にも、出発点より手前(反対側)を探していない事実と逆向きの案内を付ける
    func testLimitStoppedSweepStillOffersTheOppositeDirection() {
        var r = stopped(moved: true, sweepRan: true)
        r.reverseSweepReachedStart = false
        let m = StepExecutor.scrollNotFoundMessage(step("scrollTo"), r, defaultMaxSwipes: 8)
        XCTAssertTrue(m.contains("stopped at its limit"), m)
        XCTAssertTrue(m.contains("on the opposite side, was not searched"), m)
        XCTAssertTrue(m.contains("search with direction: .up"), m)
    }
}
