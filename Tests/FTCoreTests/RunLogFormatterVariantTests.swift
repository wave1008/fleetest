// 実行ログの開始の見出しは、バリアントの run で `ID@variant` を出す(同じ ID の単位が並んでも区別できる)。
// バリアントの無い run は ID だけ(今の形のまま)。

import XCTest
@testable import FTCore

final class RunLogFormatterVariantTests: XCTestCase {

    private func headline(variant: String?) -> String? {
        let item = ScenarioRunItem(info: ScenarioInfo(id: "C.S0010", title: "t"), variant: variant)
        return RunLogFormatter.lines(for: .flowStarted(worker: "W1", flowURL: item.url, flowName: item.info.id,
                                                       isDirty: false)).first
    }

    func testVariantRunShowsUnitKey() {
        XCTAssertEqual(headline(variant: "dark"), "▶ C.S0010@dark [W1]")
    }

    func testRunWithoutVariantKeepsID() {
        XCTAssertEqual(headline(variant: nil), "▶ C.S0010 [W1]")
    }

    func testVariantReadsBackFromURLWithLaneAndRepeat() {
        let url = ScenarioRunItem.url(for: "C.S0010", lane: "Pixel (A)&1", repeatIndex: 2, variant: "big-text")
        XCTAssertEqual(ScenarioRunItem.variant(in: url), "big-text")
        XCTAssertNil(ScenarioRunItem.variant(in: ScenarioRunItem.url(for: "C.S0010", lane: "x", variant: nil)))
    }

    /// 台に配ったあとの未実行は台を名指す。担当ワーカーが居ない回は従来どおり台なし
    func testFlowSkippedNamesTheDeviceOnlyWhenOneWasAssigned() {
        let item = ScenarioRunItem(info: ScenarioInfo(id: "C.S0030", title: "t"), variant: nil)
        XCTAssertEqual(RunLogFormatter.lines(for: .flowSkipped(worker: "Pixel-02", flowURL: item.url, reason: "r")).first,
                       "⚠️ Cannot run C.S0030 [Pixel-02]: r")
        XCTAssertEqual(RunLogFormatter.lines(for: .flowSkipped(worker: nil, flowURL: item.url, reason: "r")).first,
                       "⚠️ Cannot run C.S0030: r")
    }

    /// 飛ばした scene だけ1行出す(成功した scene は出さない)
    func testSkippedSceneIsSaidInTheRunLogOnly() {
        let url = ScenarioRunItem(info: ScenarioInfo(id: "C.S0010", title: "t"), variant: nil).url
        XCTAssertEqual(RunLogFormatter.lines(for: .sceneFinished(worker: "W1", flowURL: url, scene: 6, sceneTitle: "after", passed: true, skipped: true)),
                       ["  scene 6: after — skipped (not run)"])
        XCTAssertEqual(RunLogFormatter.lines(for: .sceneFinished(worker: "W1", flowURL: url, scene: 6, sceneTitle: "after", passed: true, skipped: false)), [])
    }

    func testSkippedSceneInTheScenarioAndEventLogs() {
        var event = ScenarioEvent(kind: "sceneFinished")
        event.scene = 2; event.sceneTitle = "x"; event.skipped = true
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true), ["  scene 2: x — skipped (not run)"])
        event.skipped = false
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true), [])
    }
}
