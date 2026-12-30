import XCTest
import FTTestSupport
@testable import FTCore

/// 縦の探索と横の棚の判定・既定の待ちの純粋部分
final class ScrollBundleB3Tests: XCTestCase {
    private func result() -> ScrollSearchResult {
        ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 0)
    }

    /// waitSeconds: を書かない触る操作は、1度も動かなかった探索だけ既定の待ち(exist と同じ 5 秒)の内は端で待つ。
    /// 動いた後の端は待たない(DR-291)。書かれた waitSeconds: は動いた後でも効く。既定はリテラルで固定する
    func testEndWaitBudgetFallsBackToTheDefaultTimeoutOnlyWhenNothingMoved() {
        XCTAssertEqual(RunTunables().defaultTimeout, 5)
        XCTAssertEqual(ScrollSearchVerdict.endWaitBudget(stepTimeout: nil, action: "tap", contentEverMoved: false,
                                                         defaultTimeout: RunTunables().defaultTimeout), 5)
        XCTAssertNil(ScrollSearchVerdict.endWaitBudget(stepTimeout: nil, action: "tap", contentEverMoved: true, defaultTimeout: 5))
        XCTAssertEqual(ScrollSearchVerdict.endWaitBudget(stepTimeout: 12, action: "tap", contentEverMoved: true, defaultTimeout: 5), 12)
        XCTAssertEqual(ScrollSearchVerdict.endWaitBudget(stepTimeout: 0, action: "tap", contentEverMoved: false, defaultTimeout: 5), 0)
        XCTAssertNil(ScrollSearchVerdict.endWaitBudget(stepTimeout: nil, action: "scrollTo", contentEverMoved: false, defaultTimeout: 5))
        XCTAssertNil(ScrollSearchVerdict.endWaitBudget(stepTimeout: nil, action: nil, contentEverMoved: false, defaultTimeout: 5))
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

    /// 軸の向きの外: 中心が窓の外で、枠が軸の向きで窓と交わらないときだけ断る(Android CMP の横の棚の実測の枠)
    func testAlongAxisRefusalNeedsZeroVisibleLength() {
        let shelf = FTRect(x: 288, y: 516, width: 944, height: 432)   // 窓の左端 288
        func el(_ x: Double) -> ElementInfo {
            ElementInfo(ref: 1, type: "other", identifier: "carousel_item_0", label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: 516, width: 72, height: 432), depth: 1)
        }
        XCTAssertTrue(ScrollRecoveryGeometry.hasNoVisibleLengthAlongSwipeAxis(el(216), container: shelf, searching: .left), "左の外に接するだけのカード")
        XCTAssertTrue(ScrollRecoveryGeometry.hasNoVisibleLengthAlongSwipeAxis(el(100), container: shelf, searching: .right))
        XCTAssertFalse(ScrollRecoveryGeometry.hasNoVisibleLengthAlongSwipeAxis(el(217), container: shelf, searching: .left), "1px 見えているカードを断った")
        XCTAssertFalse(ScrollRecoveryGeometry.hasNoVisibleLengthAlongSwipeAxis(el(400), container: shelf, searching: .left))
        // 縦の探索では軸の向き = 縦を見る(横の外は直交側の判定の受け持ち)
        XCTAssertFalse(ScrollRecoveryGeometry.hasNoVisibleLengthAlongSwipeAxis(el(216), container: shelf, searching: .up))
        let column = FTRect(x: 0, y: 100, width: 200, height: 400)
        func elY(_ y: Double) -> ElementInfo {
            ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 100, height: 100), depth: 1)
        }
        XCTAssertTrue(ScrollRecoveryGeometry.hasNoVisibleLengthAlongSwipeAxis(elY(500), container: column, searching: .up))
        XCTAssertFalse(ScrollRecoveryGeometry.hasNoVisibleLengthAlongSwipeAxis(elY(499), container: column, searching: .up))
    }

    /// 断りの文: 軸の向きの外は along の文、直交の外は across の文(横の棚の形を木ごと通す)
    func testLeftoverRefusalPicksTheAxis() {
        let shelf = ElementInfo(ref: 1, type: "scrollView", identifier: "carousel", label: nil, value: nil, placeholder: nil, enabled: true,
                                frame: FTRect(x: 288, y: 516, width: 944, height: 432), depth: 1, scrollable: true)
        let card = ElementInfo(ref: 2, type: "other", identifier: "carousel_item_0", label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 216, y: 516, width: 72, height: 432), depth: 2)
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1080, height: 2400), elements: [shelf, card], truncatedCount: 0)
        var step = FlowStep(action: "tap", locator: FlowLocator(id: "carousel_item_0"))
        step.direction = FTSwipeDirection.right.rawValue
        let along = StepExecutor.acrossAxisLeftoverRefusalIfOutside(step, target: card, in: snapshot, trace: [], rescueSentAndTargetFollowed: true)
        XCTAssertTrue(along?.contains("along the search direction") == true, along ?? "nil")
        // 払っていない回・対象だけ動かなかった回は軸の向きでは断らない(従来どおり注記つきで撃つ)
        XCTAssertNil(StepExecutor.acrossAxisLeftoverRefusalIfOutside(step, target: card, in: snapshot, trace: [], rescueSentAndTargetFollowed: false))
        step.direction = FTSwipeDirection.up.rawValue
        // 直交の向きは払いの事実に依らず断る
        let across = StepExecutor.acrossAxisLeftoverRefusalIfOutside(step, target: card, in: snapshot, trace: [], rescueSentAndTargetFollowed: false)
        XCTAssertTrue(across?.contains("across the search direction") == true, across ?? "nil")
    }

    /// 断りの例は、対象の居る側へ送る1つだけ(逆向きの例を書くと、従った人が遠ざかる)
    func testLeftoverRefusalNamesTheBlockTowardTheTarget() {
        let window = FTRect(x: 100, y: 200, width: 300, height: 400)
        func el(_ x: Double, _ y: Double) -> ElementInfo {
            ElementInfo(ref: 1, type: "other", identifier: "card", label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: y, width: 80, height: 60), depth: 1)
        }
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "card"))
        let blocks = ["withScrollDown", "withScrollUp", "withScrollRight", "withScrollLeft"]
        for (target, expected) in [(el(200, 700), "withScrollDown"), (el(200, 100), "withScrollUp"),
                                   (el(420, 300), "withScrollRight"), (el(0, 300), "withScrollLeft"), (el(400, 300), "withScrollRight")] {
            for text in [StepExecutor.alongAxisLeftoverRefusal(step, target: target, container: window, trace: []),
                         StepExecutor.acrossAxisLeftoverRefusal(step, target: target, container: window, trace: [])] {
                XCTAssertEqual(blocks.filter(text.contains), [expected], text)
            }
        }
    }

    /// 配線: 断りは中心の判定と交わりの判定の両方を通る
    func testAcrossAxisRefusalIsWiredToTheVisibleWidth() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try SplitSource.read("Sources/FTCore/StepExecutor+Actions.swift", root: root)
        XCTAssertTrue(source.contains("Self.acrossAxisLeftoverRefusalIfOutside(step, target: resolved?.0"), "撃つ前の断りが呼ばれていない")
        let judge = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+TapDiagnosis.swift"), encoding: .utf8)
        XCTAssertTrue(judge.contains("isOutsideAcrossSwipeAxis(target, container: container, searching: finger)"))
        XCTAssertTrue(judge.contains("hasNoVisibleWidthAcrossSwipeAxis(target, container: container, searching: finger)"))
        XCTAssertTrue(source.contains("rescueSentAndTargetFollowed: ghostSwipes > 0 && !ghostDidNotMove"), "軸の向きの断りが払いの事実を見ていない")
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

    /// 前向きの読みに居なかった対象を払い戻しで見つけたときは「行き過ぎ」とも「行き過ぎではない」とも言い切らない
    func testReverseSweepNoteDoesNotClaimOvershootWhenNeverSeenForward() {
        var r = result()
        r.found = true
        r.reverseSweeps = 1
        XCTAssertTrue(StepExecutor.scrollSearchNote(r, scrollFrameNote: nil)?.contains("overshooting") ?? false)
        r.targetNeverSeenForward = true
        let note = StepExecutor.scrollSearchNote(r, scrollFrameNote: nil) ?? ""
        XCTAssertFalse(note.contains("overshooting"), note)
        XCTAssertFalse(note.contains("not overshot"), note)
        XCTAssertTrue(note.contains("carried it past"), note)
        XCTAssertTrue(note.contains("scroll: .up"), note)
    }

    /// 前向きの読みに居なかった注記の対処は探索の向きの逆の `scroll:` を名指す(down→up・up→down・right→left・left→right)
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
