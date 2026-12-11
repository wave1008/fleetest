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

    private func row(_ id: String?, _ label: String, y: Double) -> ElementInfo {
        ElementInfo(ref: 100 + Int(y), type: "staticText", identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 400, height: 150), depth: 2)
    }

    /// 行が同じ id を共有する一覧(`android:id/text1`)は先頭同士を組まない: 中身は上へ動いた(2024 の行が上へ出た)のに、各行を前の木の
    /// 先頭の行と比べて「content went down」と書いた(r3 探索・E2EX-RN の年の一覧)。id とラベルの組が1つなら同じ行を組む
    func testRowsSharingAnIdArePairedByLabel() {
        let header0 = el("header", FTRect(x: 0, y: 0, width: 400, height: 100))
        let start = snapshot([header0, row("text1", "2024", y: 100), row("text1", "2025", y: 250), row("text1", "2026", y: 400)])
        let shifted = snapshot([header0, row("text1", "2025", y: 100), row("text1", "2026", y: 250), row("text1", "2027", y: 400)])
        XCTAssertEqual(StepExecutor.measuredContentDirection(before: start, after: shifted, vertical: true), "up")
        XCTAssertEqual(StepExecutor.measuredTravel(before: start, after: shifted, vertical: true, ignoringUnmoved: true), 150)
        // 同じ id・同じラベルの重複は鍵にしない(どれがどれか分からない)
        let twins = snapshot([row("text1", "x", y: 100), row("text1", "x", y: 250)])
        XCTAssertFalse(StepExecutor.hasIdentifiedElement(twins))
        let header = el("header", FTRect(x: 0, y: 0, width: 400, height: 100))
        let before = snapshot([header, row("text1", "2024", y: 100), row("text1", "2025", y: 250), row("text1", "2026", y: 400)])
        let after = snapshot([header, row("text1", "2027", y: 100), row("text1", "2028", y: 250), row("text1", "2029", y: 400)])
        XCTAssertNil(StepExecutor.measuredContentDirection(before: before, after: after, vertical: true))
        XCTAssertEqual(StepExecutor.measuredTravel(before: before, after: after, vertical: true, ignoringUnmoved: true), 0)
        XCTAssertTrue(StepExecutor.hasIdentifiedElement(before))
        // 陽性対照: 1つだけの id の行が上へ動けば向きを言う
        let moved = snapshot([header, row("r2025", "2025", y: 100)])
        XCTAssertEqual(StepExecutor.measuredContentDirection(before: snapshot([header, row("r2025", "2025", y: 250)]), after: moved, vertical: true), "up")
    }

    /// 突き合わせで動いた物が無くても、容器の中のラベルが入れ替わったなら「moved 0」と書かない境界(`labelsChanged`)。同じラベル・空の読みは言わない
    func testLabelsChangedInsideTheRegion() {
        let area = FTRect(x: 0, y: 100, width: 400, height: 600)
        let before = snapshot([row(nil, "2026", y: 100), row(nil, "2027", y: 250)])
        let after = snapshot([row(nil, "2044", y: 100), row(nil, "2045", y: 250)])
        XCTAssertTrue(StepExecutor.labelsChanged(before: before, after: after, region: area))
        XCTAssertFalse(StepExecutor.labelsChanged(before: before, after: before, region: area))
        XCTAssertFalse(StepExecutor.labelsChanged(before: snapshot([]), after: after, region: area))
        XCTAssertFalse(StepExecutor.labelsChanged(before: before, after: after, region: FTRect(x: 0, y: 900, width: 400, height: 100)),
                       "枠の外のラベルは数えない")
    }

    /// 窓ごと送り越した読み(ラベルが1つも共通しない)を飛び越しと数える。動かない見出しは比べる前に外す(画面全体を比べる探索で
    /// 見出し「2026年」が共通に残り、RN の年の一覧の飛び越しを1度も数えず 6/6 赤だった = r4 alocal F1)。少しずつ動いた一覧は数えない
    func testLabelsShareNoneIgnoresElementsThatStayed() {
        let area = FTRect(x: 0, y: 0, width: 402, height: 874)
        let header = row("header", "2026年", y: 10)
        let before = snapshot([header, row("text1", "2024", y: 200), row("text1", "2025", y: 350)])
        let skipped = snapshot([header, row("text1", "2038", y: 200), row("text1", "2039", y: 350)])
        let shifted = snapshot([header, row("text1", "2025", y: 200), row("text1", "2026", y: 350)])
        XCTAssertTrue(StepExecutor.labelsShareNone(before: before, after: skipped, region: area))
        XCTAssertFalse(StepExecutor.labelsShareNone(before: before, after: shifted, region: area), "2025 が共通 = 飛び越していない")
        XCTAssertFalse(StepExecutor.labelsShareNone(before: before, after: before, region: area), "何も動いていない")
        // id を共有するのに動かない要素(id を共有するタブの項目)は比べる前に外す(残すと共通に数えて飛び越しを数えない)
        let tab = row("tab", "タブ", y: 10), tab2 = row("tab", "タブ2", y: 60)
        XCTAssertTrue(StepExecutor.labelsShareNone(before: snapshot([tab, tab2, row("text1", "2024", y: 200), row("text1", "2025", y: 350)]),
                                                   after: snapshot([tab, tab2, row("text1", "2038", y: 200), row("text1", "2039", y: 350)]),
                                                   region: area))
        // id の無い行・1つだけの id の要素(その場で書き換わる時計等)は比べない(id の無い一覧は前と同じ扱い)
        XCTAssertFalse(StepExecutor.labelsShareNone(before: snapshot([row(nil, "2024", y: 200), row(nil, "2025", y: 350)]),
                                                    after: snapshot([row(nil, "2038", y: 200), row(nil, "2039", y: 350)]), region: area))
        XCTAssertFalse(StepExecutor.labelsShareNone(before: snapshot([row("clock", "10:00", y: 200)]),
                                                    after: snapshot([row("clock", "10:01", y: 200)]), region: area))
        // 鍵の無い木でラベルも枠も同じなら「moved 0」と言える(Flutter のピッカーのセル = r4 imax F4)
        XCTAssertTrue(StepExecutor.labelledFramesUnchanged(before: before, after: before, region: area))
        XCTAssertFalse(StepExecutor.labelledFramesUnchanged(before: before, after: shifted, region: area))
        XCTAssertFalse(StepExecutor.labelledFramesUnchanged(before: snapshot([]), after: snapshot([]), region: area), "空の読みは言わない")
    }

    /// 動いた容器の推定も、同じ id を共有する行を突き合わせない: 動いていない一覧の各行を先頭の行と比べて「動いた」と数えない。
    /// 1つだけの id の行が動けばその容器を返す(陽性対照)
    func testMovedContainerIgnoresRowsSharingAnId() {
        let list = ElementInfo(ref: 2, type: "other", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 100, width: 400, height: 450), depth: 1, scrollable: true)
        let still = snapshot([list, row("text1", "2024", y: 100), row("text1", "2025", y: 250), row("text1", "2026", y: 400)])
        XCTAssertNil(StepExecutor.movedContentContainer(before: still, after: still, vertical: true))
        // 行を使い回す一覧は動かなくても木の並びが変わる(先頭同士を組むと 2024 と 2025 を組んで「動いた」になる)
        let reordered = snapshot([list, row("text1", "2025", y: 250), row("text1", "2024", y: 100), row("text1", "2026", y: 400)])
        XCTAssertNil(StepExecutor.movedContentContainer(before: still, after: reordered, vertical: true))
        let before = snapshot([list, row("r1", "a", y: 250)])
        let after = snapshot([list, row("r1", "a", y: 100)])
        XCTAssertNotNil(StepExecutor.movedContentContainer(before: before, after: after, vertical: true))
    }
}
