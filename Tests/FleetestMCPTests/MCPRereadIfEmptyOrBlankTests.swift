// snapshotAfter と ft_batch の最終読みが共有する「空/何も読めない木の1回撮り直し」。
// 定義は MCPServer.rereadIfEmptyOrBlank の1つだけ(ft_batch が撮り直さず空の木を返した件)。

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPRereadIfEmptyOrBlankTests: XCTestCase {
    private func snap(_ elements: [ElementInfo], marker: Int) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "marker-\(marker)",
                         screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                         elements: elements, truncatedCount: 0)
    }

    private func label(_ ref: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: "staticText", identifier: "t", label: "Hello", value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1)
    }

    /// 何も読めない木 → 1回だけ撮り直し、撮り直した木を返す。外せば nil で撮り直さず落ちる
    func testBlankTreeIsReReadOnceAndTheReReadIsReturned() async throws {
        var calls = 0
        let r = await MCPServer.rereadIfEmptyOrBlank(snap([], marker: 0)) {
            calls += 1
            return self.snap([self.label(1)], marker: 99)
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(r?.snapshot.sessionBundleID, "marker-99")
        XCTAssertTrue(r?.note.contains("nothing readable") == true)
        XCTAssertTrue(r?.note.contains("re-read once") == true)
    }

    /// 撮り直しても読めない → 「まだ読めない」と言う(黙らない)
    func testStillBlankAfterReReadSaysSo() async throws {
        let r = await MCPServer.rereadIfEmptyOrBlank(snap([], marker: 0)) { self.snap([], marker: 1) }
        XCTAssertTrue(r?.note.contains("still had nothing readable") == true)
    }

    /// 読める木は撮り直さない(無駄待ちを払わない)
    func testReadableTreeIsNotReRead() async throws {
        var calls = 0
        let r = await MCPServer.rereadIfEmptyOrBlank(snap([label(1)], marker: 0)) {
            calls += 1
            return self.snap([], marker: 9)
        }
        XCTAssertNil(r)
        XCTAssertEqual(calls, 0)
    }

    /// ft_batch: 無変化の撮り直しが無く、最後の木が何も読めない → 1回撮り直して返す。外すと空の木が返る
    func testBatchFinalReadReReadsABlankTree() async throws {
        var calls = 0
        let r = await MCPServer.batchFinalSettle(unchangedNote: "", baseline: nil, final: snap([], marker: 0)) {
            calls += 1
            return self.snap([self.label(1)], marker: 7)
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(r.snapshot.sessionBundleID, "marker-7")
        XCTAssertTrue(r.note.contains("nothing readable"), r.note)
    }

    /// ft_batch: 無変化の撮り直しを既に払った回は重ねない(待ちを二重に払わない)
    func testBatchFinalReadDoesNotStackOnTheUnchangedReRead() async throws {
        var calls = 0
        let r = await MCPServer.batchFinalSettle(unchangedNote: "note: unchanged\n", baseline: nil, final: snap([], marker: 0)) {
            calls += 1
            return self.snap([self.label(1)], marker: 7)
        }
        XCTAssertEqual(calls, 0)
        XCTAssertEqual(r.note, "note: unchanged\n")
    }

    /// 両方の経路(snapshotAfter・ft_batch)が同じ関数を呼んでいる(片方だけ外すと落ちる)
    func testBothPathsUseTheSharedHelper() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest-mcp")
        for f in ["MCPServer+Snapshot.swift", "MCPServer+Batch.swift"] {
            // Batch は batchFinalSettle 経由(同じファイルの中で rereadIfEmptyOrBlank を呼ぶ)
            let text = try String(contentsOf: dir.appendingPathComponent(f), encoding: .utf8)
            XCTAssertTrue(text.contains("rereadIfEmptyOrBlank("), "\(f) must call the shared re-read helper")
        }
    }
}

final class MCPRereadIfPreviousPageLingersTests: XCTestCase {
    private func snap(x: Double, marker: Int) -> SnapshotResponse {
        let els = (0..<8).map { i in
            ElementInfo(ref: i, type: "staticText", identifier: nil, label: "row \(i)", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: x, y: Double(100 + i * 50), width: 300, height: 40), depth: 1)
        }
        return SnapshotResponse(sessionBundleID: "marker-\(marker)", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: els, truncatedCount: 0)
    }

    /// 前のページが横にずれて残る木 → 1回だけ撮り直して撮り直した木を返す。外せば nil で落ちる
    func testLingeringPageIsReReadOnce() async {
        var calls = 0
        let r = await MCPServer.rereadIfPreviousPageLingers(before: snap(x: 16, marker: 0).elements, snapshot: snap(x: -105, marker: 1)) {
            calls += 1
            return self.snap(x: 16, marker: 2)
        }
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(r?.snapshot.sessionBundleID, "marker-2")
        XCTAssertTrue(r?.note.contains("re-read once") == true)
    }

    /// 変わっていない木は撮り直さない。ft_batch の最終読みも同じ関数を通る
    func testUnshiftedTreeIsNotReRead() async {
        var calls = 0
        let r = await MCPServer.rereadIfPreviousPageLingers(before: snap(x: 16, marker: 0).elements, snapshot: snap(x: 16, marker: 1)) {
            calls += 1
            return self.snap(x: 16, marker: 2)
        }
        XCTAssertNil(r)
        XCTAssertEqual(calls, 0)
        let b = await MCPServer.batchFinalSettle(unchangedNote: "", baseline: snap(x: 16, marker: 0).elements, final: snap(x: -105, marker: 1)) {
            self.snap(x: 16, marker: 3)
        }
        XCTAssertEqual(b.snapshot.sessionBundleID, "marker-3")
    }

    /// 中身を送る操作の後は前のページの判定を掛けない(ページャ・カルーセルを横に送った正常な木と区別できない)
    func testSidewaysMovingOperationsSkipTheLingeringCheck() {
        XCTAssertTrue(MCPServer.toolMovesContentSideways("ft_swipe", args: [:]))
        XCTAssertTrue(MCPServer.toolMovesContentSideways("ft_scroll_to", args: [:]))
        XCTAssertTrue(MCPServer.toolMovesContentSideways("ft_tap", args: ["direction": "right"]), "探索付きの tap")
        XCTAssertFalse(MCPServer.toolMovesContentSideways("ft_tap", args: [:]))
        XCTAssertTrue(MCPServer.movesContentSideways(FlowStep(action: "swipe", locator: nil, direction: "left")))
        XCTAssertTrue(MCPServer.movesContentSideways(FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "right")))
        XCTAssertFalse(MCPServer.movesContentSideways(FlowStep(action: "tap", locator: FlowLocator(id: "x"))))
    }

    /// 起動直後の batch(`beforeBatch` を持たない)でも、最後の tap の前の木で判定する。破ると: 起動直後の push の応答に前のページが残ったまま返る
    func testLingerBaselinePrefersTheTreeBeforeTheLastTap() {
        let tap = FlowStep(action: "tap", locator: FlowLocator(id: "x"))
        let lastTap = snap(x: 16, marker: 0).elements, batch = snap(x: 200, marker: 1)
        XCTAssertEqual(MCPServer.lingerBaseline(steps: [tap], beforeLastTap: lastTap, beforeBatch: nil)?.map(\.frame), lastTap.map(\.frame))
        XCTAssertEqual(MCPServer.lingerBaseline(steps: [tap], beforeLastTap: lastTap, beforeBatch: batch)?.map(\.frame), lastTap.map(\.frame))
        XCTAssertEqual(MCPServer.lingerBaseline(steps: [tap], beforeLastTap: nil, beforeBatch: batch)?.map(\.frame), batch.elements.map(\.frame))
        XCTAssertNil(MCPServer.lingerBaseline(steps: [tap, FlowStep(action: "swipe", locator: nil, direction: "left")],
                                              beforeLastTap: lastTap, beforeBatch: batch), "送った手を含む batch は掛けない")
        // 配線: ft_batch の最後の読みが最後の tap の前の木を渡している(純粋関数だけ通っても、呼び手が nil を渡せば起動直後の batch で効かない)
        let source = (try? String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/fleetest-mcp/MCPServer+Batch.swift"), encoding: .utf8)) ?? ""
        XCTAssertTrue(source.contains("Self.lingerBaseline(steps: plans.map(\\.step), beforeLastTap: treeBeforeLastTap, beforeBatch: beforeBatch)"))
        XCTAssertTrue(source.contains("batchFinalSettle(unchangedNote: unchangedNote, baseline: lingerBaseline,"))
    }
}
