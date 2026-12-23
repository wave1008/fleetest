// 実アプリ(Apple マップ)監査由来の ft_scroll_to 改善2件:
//   A. 半開きシート救済(自動展開+再試行)がレイアウトを変えたことを伝える
//      (MCPServer.sheetExpansionLayoutNote)。検出できるものは名指しする:
//      救済前に横ページャ(pageIndicator)があり救済後に消えていれば、`direction` がもう
//      ページ送りの意味を持たないことまで言う
//   B. ft_scroll_to の所要時間の内訳(MCPServer.scrollTimingNote)。短い探索ではうるさくしない

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPScrollExpansionLayoutNoteTests: XCTestCase {

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app",
                         screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: elements, truncatedCount: 0)
    }

    private func pager(_ ref: Int = 1) -> ElementInfo {
        ElementInfo(ref: ref, type: "pageIndicator", identifier: nil, label: "1 of 5", value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 150, y: 800, width: 100, height: 20), depth: 2)
    }

    private func row(_ ref: Int, y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "other", identifier: "row_\(ref)", label: nil, value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 402, height: 60), depth: 2)
    }

    /// **本丸**: 救済前にあった横ページャが救済後に消えていれば、縦リスト化を名指しする
    /// (実測: Apple マップの経路一覧が「横ページャ・全5ページ」→「縦リスト」に化けた回。
    /// 直前の ft_snapshot の「direction: right で届く」という案内と食い違っていた)
    func testPagerDisappearingMentionsTheVerticalListChange() {
        let before = snapshot([pager(), row(2, y: 820)])
        let after = snapshot([row(2, y: 100), row(3, y: 160)])
        let note = MCPServer.sheetExpansionLayoutNote(before: before, after: after)
        XCTAssertTrue(note.contains("pageIndicator"), note)
        XCTAssertTrue(note.contains("vertical list") || note.contains("single vertical"), note)
        XCTAssertTrue(note.contains("direction"), note)
    }

    /// 救済前後どちらにも pageIndicator が居るなら、縦リスト化の具体文は出さない
    /// (ページャはまだ生きているので「無くなった」は嘘になる)
    func testPagerPresentInBothDoesNotClaimItDisappeared() {
        let before = snapshot([pager()])
        let after = snapshot([pager()])
        let note = MCPServer.sheetExpansionLayoutNote(before: before, after: after)
        XCTAssertFalse(note.contains("pageIndicator"), note)
        XCTAssertTrue(note.contains("Expanding the sheet"), note)
    }

    /// 救済前後どちらにも pageIndicator が無いなら、汎用の一文だけ(それ以上の推測をしない)
    func testPagerAbsentInBothStaysGeneric() {
        let before = snapshot([row(1, y: 700)])
        let after = snapshot([row(1, y: 100)])
        let note = MCPServer.sheetExpansionLayoutNote(before: before, after: after)
        XCTAssertFalse(note.contains("pageIndicator"), note)
        XCTAssertTrue(note.contains("Expanding the sheet"), note)
    }

    /// 救済前に無く救済後に**現れた**(横ページャが新たに出た)場合も「消えた」とは言わない
    /// (hadPager が偽なので guard を通らず generic のまま)
    func testPagerAppearingIsNotReportedAsDisappearing() {
        let before = snapshot([row(1, y: 700)])
        let after = snapshot([pager()])
        let note = MCPServer.sheetExpansionLayoutNote(before: before, after: after)
        XCTAssertFalse(note.contains("pageIndicator"), note)
    }
}

final class MCPSheetExpansionHeightGateTests: XCTestCase {

    /// **本丸**: 伸びていなければ再試行しない(2026-08-12実測: Apple マップの乗換案内シートは
    /// グラバーを引いても伸びず、無駄な再試行込みで32.5秒かけて失敗していた)
    func testUnchangedHeightMeansExpansionFailed() {
        XCTAssertFalse(MCPServer.sheetExpansionGrew(beforeHeight: 283, expandedHeight: 283))
    }

    /// 縮んだ(引いたら閉じる実装)も「伸びていない」
    func testShrunkHeightMeansExpansionFailed() {
        XCTAssertFalse(MCPServer.sheetExpansionGrew(beforeHeight: 283, expandedHeight: 120))
    }

    /// 実際に伸びたら従来どおり再試行する(常に false へ縮退する変異をここで落とす)
    func testGrownHeightMeansExpansionWorked() {
        XCTAssertTrue(MCPServer.sheetExpansionGrew(beforeHeight: 283, expandedHeight: 700))
    }

    /// +1 は描画ゆらぎの吸収なので、1pt 差は「伸びていない」(境界値)
    func testOnePointGrowthIsStillFailed() {
        XCTAssertFalse(MCPServer.sheetExpansionGrew(beforeHeight: 283, expandedHeight: 284))
    }

    /// 高さを測れなかったら「伸びた」扱い = 判断できないときに救済を奪わない
    func testUnknownHeightsKeepTheRetry() {
        XCTAssertTrue(MCPServer.sheetExpansionGrew(beforeHeight: nil, expandedHeight: 700))
        XCTAssertTrue(MCPServer.sheetExpansionGrew(beforeHeight: 283, expandedHeight: nil))
    }

    /// 高さは**画面と重なる部分**で測る(DSL の探索と同じ `SheetGeometry.visibleHeight`)。素の枠で測ると、
    /// 画面の下へはみ出した一覧(E2EY-RN の `#list_queue` 568..1176)が動かなくても 306 → 608 に「伸びた」と読み、無駄な再試行に進む
    func testHeightIsMeasuredOnTheVisiblePartOfTheContainer() {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        let half = ElementInfo(ref: 1, type: "scrollView", identifier: "list_queue", label: nil, value: nil,
                               placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 568, width: 402, height: 306), depth: 2)
        var overflowing = half
        overflowing.frame = FTRect(x: 0, y: 568, width: 402, height: 608)
        func tree(_ element: ElementInfo) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: "com.example.app", screen: screen, elements: [element], truncatedCount: 0)
        }
        var arg = MCPServer.ScrollFrameArg()
        arg.original = half
        let step = FlowStep(action: "scrollTo")
        let before = MCPServer.scrollFrameHeight(arg, step: step, in: tree(half))
        let after = MCPServer.scrollFrameHeight(arg, step: step, in: tree(overflowing))
        XCTAssertEqual(after, 306)
        XCTAssertFalse(MCPServer.sheetExpansionGrew(beforeHeight: before, expandedHeight: after))
    }

    /// 再試行後に救済前より縮んだ = リスト端のスワイプが外側シートを畳んだ画面(名指しする)
    func testShrunkAfterRetryDetected() {
        XCTAssertEqual(MCPServer.sheetRetryContainerState(beforeHeight: 283, finalHeight: 247),
                       .shrunk)
    }

    /// 救済前の容器が木に居ても画面の外(見えている高さ 0)なら基準にしない —— 0 を基準にすると縮んだと言えない
    func testOffscreenContainerBeforeRescueFallsBackToTheExpandedHeight() {
        XCTAssertEqual(MCPServer.sheetRescueReferenceHeight(before: 0, expanded: 400), 400)
        XCTAssertEqual(MCPServer.sheetRescueReferenceHeight(before: 283, expanded: 400), 283)
        XCTAssertEqual(MCPServer.sheetRescueReferenceHeight(before: nil, expanded: 400), 400)
        XCTAssertEqual(MCPServer.sheetRetryContainerState(
            beforeHeight: MCPServer.sheetRescueReferenceHeight(before: 0, expanded: 400), finalHeight: 120), .shrunk)
    }

    /// 救済前に測れていた容器が再試行後の木から消えた = シートごと閉じた(実測の最悪形)
    func testGoneAfterRetryDetected() {
        XCTAssertEqual(MCPServer.sheetRetryContainerState(beforeHeight: 283, finalHeight: nil),
                       .gone)
    }

    /// 同じ高さ・伸びた・救済前から測れていない、はどれも黙る(嘘を足さない側に倒す)。
    /// 救済前が nil なら final が何であっても gone とは言わない(消えたのではなく元々見て
    /// いない)
    func testNotShrunkStaysSilent() {
        XCTAssertEqual(MCPServer.sheetRetryContainerState(beforeHeight: 283, finalHeight: 283),
                       .silent)
        XCTAssertEqual(MCPServer.sheetRetryContainerState(beforeHeight: 283, finalHeight: 700),
                       .silent)
        XCTAssertEqual(MCPServer.sheetRetryContainerState(beforeHeight: nil, finalHeight: 100),
                       .silent)
        XCTAssertEqual(MCPServer.sheetRetryContainerState(beforeHeight: nil, finalHeight: nil),
                       .silent)
    }
}

final class MCPScrollTimingNoteTests: XCTestCase {

    /// 救済ありなら、閾値未満でも必ず内訳を出す(遅さの主因を切り分けたい回だから)
    func testTimingNoteWithRescueAlwaysShows() {
        let note = MCPServer.scrollTimingNote(totalMs: 15_600, swipes: 7, slowDrags: nil, rescueMs: 9_100, timing: nil, reverseSweep: nil)
        XCTAssertTrue(note.contains("15.6s"), note)
        XCTAssertTrue(note.contains("7 swipe(s)"), note)
        XCTAssertTrue(note.contains("sheet-expand rescue"), note)
        XCTAssertTrue(note.contains("9.1s"), note)
    }

    /// フリング無しのドラッグ(逆走査・見切れ回復)はスワイプと分けて言う —— 分けないとその時間がスワイプに
    /// 帰属して読まれる(実機 Android の「2 swipe(s)」の探索が逆走査7本で 25 秒)。0 本なら何も足さない
    func testTimingNoteSeparatesSlowDragsFromSwipes() {
        let note = MCPServer.scrollTimingNote(totalMs: 25_800, swipes: 2, slowDrags: 7, rescueMs: nil, timing: nil, reverseSweep: nil)
        XCTAssertTrue(note.contains("2 swipe(s) + 7 slow no-fling drag(s)"), note)
        let none = MCPServer.scrollTimingNote(totalMs: 2_700, swipes: 3, slowDrags: 0, rescueMs: nil, timing: nil, reverseSweep: nil)
        XCTAssertFalse(none.contains("drag"), none)
    }

    /// 救済なし・閾値以上なら内訳だけ出す(rescue の言及は無い)
    func testTimingNoteWithoutRescueAboveThreshold() {
        let note = MCPServer.scrollTimingNote(totalMs: 2_700, swipes: 3, slowDrags: nil, rescueMs: nil, timing: nil, reverseSweep: nil)
        XCTAssertTrue(note.contains("2.7s"), note)
        XCTAssertTrue(note.contains("3 swipe(s)"), note)
        XCTAssertFalse(note.contains("rescue"), note)
    }

    /// **短い探索でうるさくしない**: 閾値未満・救済なしは空文字列
    func testTimingNoteBelowThresholdWithoutRescueIsSilent() {
        XCTAssertEqual(MCPServer.scrollTimingNote(totalMs: 500, swipes: 1, slowDrags: nil, rescueMs: nil, timing: nil, reverseSweep: nil), "")
    }

    /// 逆走査の所要は順方向と分けて言い、段の名前の本数にも二重に数えない
    func testReverseSweepTimeIsToldApart() {
        let sweep = ReverseSweepSpent(drags: 8, ms: 11_200)
        let note = MCPServer.scrollTimingNote(totalMs: 23_900, swipes: 5, slowDrags: 8, rescueMs: nil, timing: nil, reverseSweep: sweep)
        XCTAssertTrue(note.contains("sweeping back the opposite way took 11.2s (8 of the slow drags)"), note)
        XCTAssertEqual(MCPServer.batchSweepTimeNote(totalMs: 23_900, sweep), " = 11.2s sweeping back the opposite way + 12.7s everything else")
        XCTAssertEqual(MCPServer.batchSweepTimeNote(totalMs: 900, nil), "")
        let outcome = StepOutcome(status: .passed, scrollSwipes: 5, slowDrags: 9, reverseSweep: sweep)
        XCTAssertEqual(MCPServer.scrollPhaseName("scroll search", outcome), "scroll search (5 swipes, 1 slow drag)")
    }

    /// 逆走査の段は、いまの段から所要ごと分かれる
    func testReverseSweepGetsItsOwnPhase() async throws {
        let watchdog = SlowCallWatchdog.start(callID: 990_377, tool: "ft_batch")
        defer { watchdog.finish() }
        let spent = try await MCPServer.$currentCallID.withValue(990_377) { () async throws -> [(phase: String, seconds: Double)] in
            SlowCallWatchdog.mark("step 1 scrollTo")
            try await Task.sleep(nanoseconds: 200_000_000)
            MCPServer.splitReverseSweepPhase("step 1", StepOutcome(status: .passed, reverseSweep: ReverseSweepSpent(drags: 2, ms: 100)))
            return SlowCallWatchdog.breakdown(minimumSeconds: 0)
        }
        XCTAssertEqual(try XCTUnwrap(spent.first { $0.phase == "step 1 sweeping back (2 slow drags)" }).seconds, 0.1, accuracy: 0.001)
    }

    /// 閾値ちょうどは「未満」ではないので出す(境界値)
    func testTimingNoteAtExactThresholdShows() {
        let note = MCPServer.scrollTimingNote(
            totalMs: MCPServer.scrollTimingNoteThresholdMs, swipes: 2, slowDrags: nil, rescueMs: nil, timing: nil, reverseSweep: nil)
        XCTAssertFalse(note.isEmpty, note)
    }

    /// **救済単独でゲートを開ける**こと: totalMs が閾値未満でも rescueMs があれば出す。
    /// 上の2テストはどちらも totalMs 側だけで判定条件を満たしてしまうので、rescueMs の
    /// OR 条件が抜けても(totalMs だけを見るよう縮退しても)拾えない。ここで totalMs を
    /// 閾値未満に固定し、rescueMs だけがゲートを開けていることを直接確認する
    func testTimingNoteWithRescueShowsEvenBelowThreshold() {
        let note = MCPServer.scrollTimingNote(totalMs: 500, swipes: 2, slowDrags: nil, rescueMs: 300, timing: nil, reverseSweep: nil)
        XCTAssertFalse(note.isEmpty, note)
        XCTAssertTrue(note.contains("sheet-expand rescue"), note)
    }

    /// swipes が nil でも壊れない(scrollSwipes は runScrollSearch を経由しない経路では nil)。
    /// 空の括弧にはしない
    func testTimingNoteHandlesNilSwipesWithoutCrashing() {
        let note = MCPServer.scrollTimingNote(totalMs: 5_000, swipes: nil, slowDrags: nil, rescueMs: nil, timing: nil, reverseSweep: nil)
        XCTAssertTrue(note.contains("5.0s"), note)
        XCTAssertFalse(note.contains("()"), note)
        XCTAssertFalse(note.contains("swipe(s)"), note)
    }

    /// swipes が nil でも救済ありなら救済区間は出る(片方だけ欠けても壊れない)
    func testTimingNoteHandlesNilSwipesWithRescue() {
        let note = MCPServer.scrollTimingNote(totalMs: 9_000, swipes: nil, slowDrags: nil, rescueMs: 4_000, timing: nil, reverseSweep: nil)
        XCTAssertTrue(note.contains("sheet-expand rescue"), note)
        XCTAssertTrue(note.contains("4.0s"), note)
        XCTAssertFalse(note.contains("swipe(s)"), note)
    }
}

/// 救済を撃った回の失敗文に、総称の「シートを広げて再試行」を残さない(救済の結果と矛盾する = 計測で指摘)
final class MCPScrollFailureReasonTests: XCTestCase {
    func testTheGenericSheetHintIsDroppedOnlyAfterTheRescue() {
        let message = "element not found after 6 scroll(s)." + ScrollSearchRemedy.halfOpenSheet
        XCTAssertEqual(MCPServer.scrollFailureReason(message, sheetRescued: true),
                       "element not found after 6 scroll(s).")
        XCTAssertEqual(MCPServer.scrollFailureReason(message, sheetRescued: false), message)
    }
}
