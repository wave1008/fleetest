// 渡した scrollFrame が探索と別の軸にしか動かないときの失敗文・横向きの低い縦の一覧の候補・クリップ寄せの空振り停止を固定する。

import XCTest
@testable import FTCore

final class ScrollSearchAxisHintTests: XCTestCase {

    private func el(_ ref: Int, id: String, x: Double, y: Double, w: Double, h: Double,
                    scrollable: Bool? = nil, actions: [String]? = nil, depth: Int? = nil) -> ElementInfo {
        // 容器(ref 1)は depth 2・その他は既定で直下の子(depth 3)
        ElementInfo(ref: ref, type: "scrollView", identifier: id, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: x, y: y, width: w, height: h), depth: depth ?? (ref == 1 ? 2 : 3),
                    scrollable: scrollable, scrollActions: actions)
    }

    private func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: elements, truncatedCount: 0)
    }

    private func frameStep() -> FlowStep {
        FlowStep(action: "scrollTo", locator: FlowLocator(id: "card"), direction: "up", maxSwipes: 3,
                 scrollFrame: FlowLocator(id: "shelf"))
    }

    func testDeclaredHorizontalContainerIsOtherAxisForVerticalSearch() {
        let s = snap([el(1, id: "shelf", x: 0, y: 100, w: 370, h: 120, scrollable: true, actions: ["left", "right"])])
        XCTAssertTrue(ExplicitScrollFrame.scrollFrameRunsOtherAxis(step: frameStep(), in: s, vertical: true))
        XCTAssertFalse(ExplicitScrollFrame.scrollFrameRunsOtherAxis(step: frameStep(), in: s, vertical: false))
    }

    /// 申告が無いときは子の並びで言う。横に並ぶ子 = 横の容器
    func testUndeclaredContainerUsesChildLayoutNotAspect() {
        let row = [el(1, id: "shelf", x: 0, y: 100, w: 370, h: 120, scrollable: true),
                   el(2, id: "c1", x: 0, y: 110, w: 100, h: 100), el(3, id: "c2", x: 110, y: 110, w: 100, h: 100),
                   el(4, id: "c3", x: 220, y: 110, w: 100, h: 100)]
        XCTAssertTrue(ExplicitScrollFrame.scrollFrameRunsOtherAxis(step: frameStep(), in: snap(row), vertical: true))
        // 横長でも縦に積む一覧(横向きの低い一覧)は横と言わない
        let col = [el(1, id: "shelf", x: 0, y: 100, w: 2000, h: 400, scrollable: true),
                   el(2, id: "r1", x: 0, y: 100, w: 2000, h: 90), el(3, id: "r2", x: 0, y: 200, w: 2000, h: 90),
                   el(4, id: "r3", x: 0, y: 300, w: 2000, h: 90)]
        XCTAssertFalse(ExplicitScrollFrame.scrollFrameRunsOtherAxis(step: frameStep(), in: snap(col), vertical: true))
    }

    /// 向きの申告が無く、子が容器の枠より縦にはみ出して並びを言えない木(E2E-iOS の SwiftUI・inapp-boost の `#carousel_tags` の実測)は、
    /// 容器の内容の広さで横と言う。片方の軸だけが越えるときだけ(両方越える・広さが無いときは言わない)
    func testUndeclaredContainerUsesItsScrollExtent() {
        func carousel(content: (Double, Double)?) -> [ElementInfo] {
            var c = el(1, id: "shelf", x: 16, y: 675.7, w: 370, h: 56, scrollable: true)
            c.scrollExtent = content.map { ScrollExtent(offsetX: 0, offsetY: 0, contentWidth: $0.0, contentHeight: $0.1,
                                                        visibleWidth: 370, visibleHeight: 56) }
            return [c, el(2, id: "t1", x: 37, y: 672.7, w: 78, h: 62, depth: 6),
                    el(3, id: "t2", x: 164, y: 672.7, w: 80, h: 62, depth: 6)]
        }
        XCTAssertTrue(ExplicitScrollFrame.scrollFrameRunsOtherAxis(step: frameStep(), in: snap(carousel(content: (2552, 56))), vertical: true))
        XCTAssertFalse(ExplicitScrollFrame.scrollFrameRunsOtherAxis(step: frameStep(), in: snap(carousel(content: (2552, 56))), vertical: false))
        XCTAssertFalse(ExplicitScrollFrame.scrollFrameRunsOtherAxis(step: frameStep(), in: snap(carousel(content: (2552, 900))), vertical: true),
                       "両方の軸に送れるなら言わない")
        XCTAssertFalse(ExplicitScrollFrame.scrollFrameRunsOtherAxis(step: frameStep(), in: snap(carousel(content: nil)), vertical: true),
                       "広さも並びも無ければ言わない")
    }

    /// 子(ボタン)の中の文字まで数えると段がずれて並びを言えなかった(CMP の iOS の横のタブ列)。直下の子だけで横と言う
    func testNestedLabelsDoNotHideAHorizontalRow() {
        let row = [el(1, id: "shelf", x: 0, y: 198, w: 402, h: 48),
                   el(2, id: "t1", x: 52, y: 198, w: 101, h: 48), el(3, id: "l1", x: 68, y: 212, w: 69, h: 20, depth: 4),
                   el(4, id: "t2", x: 153, y: 198, w: 103, h: 48), el(5, id: "l2", x: 169, y: 212, w: 71, h: 20, depth: 4),
                   el(6, id: "t3", x: 256, y: 198, w: 103, h: 48), el(7, id: "l3", x: 272, y: 212, w: 71, h: 20, depth: 4)]
        XCTAssertTrue(ExplicitScrollFrame.scrollFrameRunsOtherAxis(step: frameStep(), in: snap(row), vertical: true))
    }

    func testFailureMessageDoesNotAdviseTheVerticalOppositeForAHorizontalContainer() {
        var r = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false,
                                                hintJumps: 0, swipes: 2, stoppedUnmoving: true)
        r.scrollFrameOtherAxis = true
        let m = StepExecutor.scrollNotFoundMessage(frameStep(), r, defaultMaxSwipes: 8)
        XCTAssertTrue(m.contains("scrolls horizontally"), m)
        XCTAssertTrue(m.contains("direction: .left / .right"), m)
        XCTAssertFalse(m.contains("direction: .up"), m)
    }

    /// 申告した軸が縦横比に勝つ: 2282x411 の縦の一覧(横向き)も縦の探索の候補になる
    func testDeclaredVerticalLandscapeListIsACandidateForVerticalSearch() {
        let s = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2400, height: 1080),
                                 elements: [el(1, id: "list_chat", x: 142, y: 480, w: 2282, h: 411,
                                               scrollable: true, actions: ["up", "down"])], truncatedCount: 0)
        XCTAssertEqual(StepExecutor.directionMatchedScrollFrameCandidate(in: s, vertical: true), "#list_chat")
    }

    /// 入力欄(複数行の textView)は scrollFrame の候補にしない。他に容器があればそちらを勧める
    func testTextInputIsNotRecommendedAsScrollFrame() {
        var field = el(1, id: "field_multiline", x: 79, y: 379, w: 716, h: 64, scrollable: true, actions: ["up", "down"])
        field = ElementInfo(ref: 1, type: "textView", identifier: "field_multiline", label: nil, value: nil, placeholder: nil,
                            enabled: true, frame: field.frame, depth: 3, scrollable: true, scrollActions: ["up", "down"])
        let alone = snap([field])
        XCTAssertNil(StepExecutor.directionMatchedScrollFrameCandidate(in: alone, vertical: true))
        let both = snap([field, el(2, id: "list_main", x: 0, y: 0, w: 400, h: 800, scrollable: true, actions: ["up", "down"])])
        XCTAssertEqual(StepExecutor.directionMatchedScrollFrameCandidate(in: both, vertical: true), "#list_main")
        // 縦横比で決まらない横向きの低い一覧(唯一の容器の枝)も、同じ軸の複数行の欄に数え負けない
        let low = snap([field, el(2, id: "list_low", x: 0, y: 0, w: 2282, h: 411, scrollable: true)])
        XCTAssertEqual(StepExecutor.directionMatchedScrollFrameCandidate(in: low, vertical: true), "#list_low")
    }

    /// 「specified」は書き手が locator で渡した scrollFrame のときだけ(rect だけ = ツールが借りた枠かもしれない)
    func testNothingToMoveNoteSaysSpecifiedOnlyForWrittenScrollFrame() {
        let s = snap([el(1, id: "offscreen_rows", x: 0, y: 900, w: 400, h: 100, scrollable: true)])
        func note(_ step: FlowStep) -> String {
            let executor = StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog()),
                                        releasesScrollTouch: true, isAndroid: false, tunables: RunTunables(), uiFramework: .uikit)
            _ = executor.scrollPath(step: step, intent: .search, in: s)
            return executor.pendingScrollFrameNote ?? ""
        }
        var rectOnly = FlowStep(action: "scrollTo", direction: "up")
        rectOnly.scrollFrameRect = FTRect(x: 0, y: 900, width: 400, height: 100)
        XCTAssertTrue(note(rectOnly).contains("leaves nothing to move"), note(rectOnly))
        XCTAssertFalse(note(rectOnly).contains("specified"), note(rectOnly))
        var written = rectOnly
        written.scrollFrame = FlowLocator(id: "offscreen_rows")
        XCTAssertTrue(note(written).hasPrefix("the specified scrollFrame resolved"), note(written))
    }

    /// 探索が払った唯一の容器と同じ枠は scrollFrame の候補にしない(従っても同じ中を払うだけ)。別の枠なら従来どおり
    func testSweptContainerIsNotRecommendedAsScrollFrame() {
        let s = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                 elements: [el(1, id: "list_loading", x: 0, y: 268, w: 402, h: 572, scrollable: true, actions: ["up", "down"])],
                                 truncatedCount: 0)
        XCTAssertEqual(StepExecutor.directionMatchedScrollFrameCandidate(in: s, vertical: true), "#list_loading")
        XCTAssertNil(StepExecutor.directionMatchedScrollFrameCandidate(
            in: s, vertical: true, excludingSwept: FTRect(x: 0, y: 268, width: 402, height: 572)))
        XCTAssertEqual(StepExecutor.directionMatchedScrollFrameCandidate(
            in: s, vertical: true, excludingSwept: FTRect(x: 0, y: 0, width: 402, height: 100)), "#list_loading")
    }
}
