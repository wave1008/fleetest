// ページごとに中身が入れ替わる一覧(吸着するページャ)の探索の記録と失敗文が、送れたのに「moved 0」・逆向きの払いが
// 動かなかったのに「始めた位置まで探した」と言わない(E2EX-RN の iOS のページャで page 0→4 まで送れていた)

import XCTest
@testable import FTCore

final class ReplacedContentSearchTraceTests: XCTestCase {
    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: elements, truncatedCount: 0)
    }

    private func el(_ id: String, _ frame: FTRect) -> ElementInfo {
        ElementInfo(ref: 1, type: "other", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: 1)
    }

    private let pager = FTRect(x: 16, y: 132, width: 370, height: 240)

    /// ページが変わった = 共通に残ったのは動かない枠だけで、枠の中に新しい id が出た
    func testANewPageInsideThePagerIsReplacedContent() {
        let before = snapshot([el("pager_main", pager), el("txt_page_1", FTRect(x: 175, y: 217, width: 52, height: 17))])
        let after = snapshot([el("pager_main", pager), el("txt_page_2", FTRect(x: 175, y: 217, width: 52, height: 17))])
        XCTAssertTrue(StepExecutor.contentReplaced(before: before, after: after, region: pager))
    }

    /// 同じ中身のまま(端で動かなかった)・新しい id が枠の外にだけ出た は入れ替わりと言わない
    func testSameContentOrANewElementOutsideTheRegionIsNotReplaced() {
        let page = el("txt_page_4", FTRect(x: 175, y: 217, width: 52, height: 17))
        let before = snapshot([el("pager_main", pager), page])
        XCTAssertFalse(StepExecutor.contentReplaced(before: before, after: before, region: pager))
        let outside = snapshot([el("pager_main", pager), page, el("toast", FTRect(x: 16, y: 700, width: 370, height: 40))])
        XCTAssertFalse(StepExecutor.contentReplaced(before: before, after: outside, region: pager))
    }

    /// 逆向きの払いが何も動かさなかった回は、始めた位置まで探したと言わない
    func testAReverseSweepThatMovedNothingDoesNotClaimItSearchedBackToTheStart() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_page_9"), direction: "left")
        var result = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0,
                                                     swipes: 6, stoppedUnmoving: true, contentEverMoved: true)
        result.reverseSweepRan = true
        result.reverseSweepDrags = 2
        result.reverseSweepMovedNothing = true
        let message = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
        XCTAssertTrue(message.contains("2 slow drag(s) the opposite way"), message)
        XCTAssertTrue(message.contains("moved nothing"), message)
        XCTAssertFalse(message.contains("back to where the search started"), message)
        result.reverseSweepMovedNothing = false
        result.reverseSweepReachedStart = true
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
            .contains("back to where the search started"))
    }
}
