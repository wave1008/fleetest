import XCTest
@testable import FTCore

/// 縦の探索と横の棚の判定・既定の待ちの純粋部分
final class ScrollBundleB3Tests: XCTestCase {
    private func result() -> ScrollSearchResult {
        ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 0)
    }

    /// waitSeconds: を書かない探索も既定の待ち(exist と同じ 5 秒)の内は端で待つ。既定はリテラルで固定する
    func testEndWaitBudgetFallsBackToTheDefaultTimeout() {
        XCTAssertEqual(RunTunables().defaultTimeout, 5)
        XCTAssertEqual(ScrollSearchVerdict.endWaitBudget(stepTimeout: nil, action: "tap", defaultTimeout: RunTunables().defaultTimeout), 5)
        XCTAssertEqual(ScrollSearchVerdict.endWaitBudget(stepTimeout: 12, action: "tap", defaultTimeout: 5), 12)
        XCTAssertEqual(ScrollSearchVerdict.endWaitBudget(stepTimeout: 0, action: "tap", defaultTimeout: 5), 0)
        XCTAssertNil(ScrollSearchVerdict.endWaitBudget(stepTimeout: nil, action: "scrollTo", defaultTimeout: 5))
        XCTAssertNil(ScrollSearchVerdict.endWaitBudget(stepTimeout: nil, action: nil, defaultTimeout: 5))
    }

    /// 横の棚の窓の外(横にだけ外れた)カードは縦の払いで戻さない。縦にも外れた対象は従来どおり戻す
    func testOutsideAcrossTheSwipeAxisOnly() {
        let shelf = FTRect(x: 78, y: 145, width: 718, height: 120)
        func el(_ x: Double, _ y: Double) -> ElementInfo {
            ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: y, width: 140, height: 120), depth: 1)
        }
        XCTAssertTrue(ScrollRecoveryGeometry.isOutsideAcrossSwipeAxis(el(818, 145), container: shelf, searching: .up))
        XCTAssertTrue(ScrollRecoveryGeometry.isOutsideAcrossSwipeAxis(el(-100, 145), container: shelf, searching: .down))
        XCTAssertFalse(ScrollRecoveryGeometry.isOutsideAcrossSwipeAxis(el(200, 400), container: shelf, searching: .up))
        XCTAssertFalse(ScrollRecoveryGeometry.isOutsideAcrossSwipeAxis(el(818, 400), container: shelf, searching: .up))
        XCTAssertFalse(ScrollRecoveryGeometry.isOutsideAcrossSwipeAxis(el(200, 145), container: shelf, searching: .up))
        XCTAssertTrue(ScrollRecoveryGeometry.isOutsideAcrossSwipeAxis(el(200, 400), container: shelf, searching: .left))
        XCTAssertFalse(ScrollRecoveryGeometry.isOutsideAcrossSwipeAxis(el(818, 145), container: shelf, searching: .left))
    }

    /// 断るのは枠と窓の交わりの幅が 0 のときだけ: 中心が窓の 5pt 外でも 145pt 見えているカードは断らない
    func testAcrossAxisRefusalNeedsZeroVisibleWidth() {
        let shelf = FTRect(x: 78, y: 145, width: 718, height: 120)   // 窓の右端 796
        func el(_ x: Double) -> ElementInfo {
            ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: 145, width: 300, height: 120), depth: 1)
        }
        // 中心 = x+150。x=651: 中心 801(窓の 5pt 外)・枠は 651..951 で 145pt が窓に掛かる
        let partly = el(651)
        XCTAssertTrue(ScrollRecoveryGeometry.isOutsideAcrossSwipeAxis(partly, container: shelf, searching: .up))
        XCTAssertFalse(ScrollRecoveryGeometry.hasNoVisibleWidthAcrossSwipeAxis(partly, container: shelf, searching: .up), "見えているカードを none of it is drawn で断った")
        // 交わり 1pt は見えている・ちょうど 0(接するだけ)と離れている場合は断る
        XCTAssertFalse(ScrollRecoveryGeometry.hasNoVisibleWidthAcrossSwipeAxis(el(795), container: shelf, searching: .up))
        XCTAssertTrue(ScrollRecoveryGeometry.hasNoVisibleWidthAcrossSwipeAxis(el(796), container: shelf, searching: .up))
        XCTAssertTrue(ScrollRecoveryGeometry.hasNoVisibleWidthAcrossSwipeAxis(el(818), container: shelf, searching: .up))
        XCTAssertTrue(ScrollRecoveryGeometry.hasNoVisibleWidthAcrossSwipeAxis(el(-222), container: shelf, searching: .down))   // 左は 78 で接する
        XCTAssertFalse(ScrollRecoveryGeometry.hasNoVisibleWidthAcrossSwipeAxis(el(-221), container: shelf, searching: .down))
        // 横の探索は縦方向の交わりを見る
        let column = FTRect(x: 0, y: 100, width: 200, height: 400)
        func elY(_ y: Double) -> ElementInfo {
            ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 100, height: 100), depth: 1)
        }
        XCTAssertTrue(ScrollRecoveryGeometry.hasNoVisibleWidthAcrossSwipeAxis(elY(500), container: column, searching: .left))
        XCTAssertFalse(ScrollRecoveryGeometry.hasNoVisibleWidthAcrossSwipeAxis(elY(499), container: column, searching: .left))
    }

    /// 配線: 断りは中心の判定と交わりの判定の両方を通る
    func testAcrossAxisRefusalIsWiredToTheVisibleWidth() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+Actions.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("Self.acrossAxisLeftoverRefusalIfOutside(step, target: resolved?.0"), "撃つ前の断りが呼ばれていない")
        let judge = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+TapDiagnosis.swift"), encoding: .utf8)
        XCTAssertTrue(judge.contains("isOutsideAcrossSwipeAxis(target, container: container, searching: finger)"))
        XCTAssertTrue(judge.contains("hasNoVisibleWidthAcrossSwipeAxis(target, container: container, searching: finger)"))
    }

    /// 対象の居る棚が分かれば、その1つだけを名指す
    func testShelfSearchHintNamesTheHoldingShelf() {
        var r = result()
        r.horizontalShelves = ["#shelf_8", "#shelf_9"]
        r.searchedVertically = true
        r.targetShelf = "#shelf_6"
        let hint = StepExecutor.shelfSearchHint(r, headline: ScrollSearchVerdict.notFoundHeadline, targetStayedCovered: false)
        XCTAssertTrue(hint.contains("#shelf_6"), hint)
        XCTAssertFalse(hint.contains("#shelf_8"), hint)
        XCTAssertTrue(hint.hasPrefix("\n"), hint)
        r.targetShelf = nil
        XCTAssertTrue(StepExecutor.shelfSearchHint(r, headline: ScrollSearchVerdict.notFoundHeadline, targetStayedCovered: false).contains("#shelf_8"))
    }

    /// 前向きの読みに居なかった対象を払い戻しで見つけたときは「行き過ぎ」と言わない
    func testReverseSweepNoteDoesNotClaimOvershootWhenNeverSeenForward() {
        var r = result()
        r.found = true
        r.reverseSweeps = 1
        XCTAssertTrue(StepExecutor.scrollSearchNote(r, scrollFrameNote: nil)?.contains("overshooting") ?? false)
        r.targetNeverSeenForward = true
        let note = StepExecutor.scrollSearchNote(r, scrollFrameNote: nil) ?? ""
        XCTAssertFalse(note.contains("overshooting"), note)
        XCTAssertTrue(note.contains("scroll: .up"), note)
    }

    /// 「行き過ぎではない」注記の対処は探索の向きの逆の `scroll:` を名指す(down→up・up→down・right→left・left→right)
    func testNeverSeenForwardNoteNamesTheOppositeOfTheSearchDirection() {
        for (finger, named) in [(FTSwipeDirection.up, "up"), (.down, "down"), (.left, "left"), (.right, "right")] {
            var r = result()
            r.found = true
            r.reverseSweeps = 1
            r.targetNeverSeenForward = true
            r.searchFinger = finger
            let note = StepExecutor.scrollSearchNote(r, scrollFrameNote: nil) ?? ""
            XCTAssertTrue(note.contains("scroll: .\(named))"), note)
        }
    }

    /// 棚の窓の外へ丸ごと出た対象(見出しは「画面へ出せなかった」)も、棚が分かっていれば棚を名指す。縦の一覧の scrollFrame は勧めない。
    /// 棚が分からない画面の外の見出しは従来どおり言わない
    func testOffscreenHeadlineNamesTheHoldingShelfAndDropsTheVerticalListAdvice() {
        var r = result()
        r.horizontalShelves = ["#carousel_tags"]
        r.searchedVertically = true
        r.stoppedUnmoving = true
        r.directionMatchedScrollFrameCandidate = "#list_rows"
        XCTAssertEqual(StepExecutor.shelfSearchHint(r, headline: ScrollSearchVerdict.offscreenHeadline, targetStayedCovered: false), "")
        r.targetShelf = "#carousel_tags"
        let hint = StepExecutor.shelfSearchHint(r, headline: ScrollSearchVerdict.offscreenHeadline, targetStayedCovered: false)
        XCTAssertTrue(hint.contains("withScrollRight(scrollFrame: \"#carousel_tags\")"), hint)
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "tag_04"), direction: "up")
        let message = StepExecutor.scrollNotFoundMessage(step, r, defaultMaxSwipes: 8, headline: ScrollSearchVerdict.offscreenHeadline)
        XCTAssertFalse(message.contains("#list_rows"), message)
    }
}
