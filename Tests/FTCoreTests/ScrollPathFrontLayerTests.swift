// scrollFrame の枠を覆う一覧の外の手前の層(シート等)の上で払いを始めない(塗り順のある木だけ)。
// 破ると: E2EY-RN の半分のシートで、型だけの `.scrollView` が当たったシートの裏の本文の一覧(0,168 402x672)を払う始点 y≈740 が
// シート(568〜)の上に落ち、一覧が動かずに「nothing moved」で赤になる

import XCTest
@testable import FTCore

final class ScrollPathFrontLayerTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let body = FTRect(x: 0, y: 168, width: 402, height: 672)

    private func tree(z: Bool) -> [ElementInfo] {
        [
            ElementInfo(ref: 1, type: "other", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: body, depth: 1, scrollable: true, z: z ? 1 : nil),
            ElementInfo(ref: 2, type: "other", identifier: "sheet", label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 568, width: 402, height: 306), depth: 1, z: z ? 5 : nil),
            ElementInfo(ref: 3, type: "other", identifier: "list_queue", label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 568, width: 402, height: 608), depth: 2, scrollable: true, z: z ? 6 : nil),
        ]
    }

    private func path(z: Bool) -> FTSwipePath? {
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: tree(z: z), truncatedCount: 0,
                                        keyboardShown: false, keyboardFrame: nil)
        let sut = StepExecutor(driver: FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [tree(z: z)]),
                               isAndroid: false, tunables: RunTunables())
        var step = FlowStep(action: "scroll", direction: "up")
        step.scrollFrameRect = body
        return sut.scrollPath(step: step, intent: .search, in: snapshot)
    }

    func testSwipeOnTheListBehindASheetStartsAboveTheSheet() throws {
        let sent = try XCTUnwrap(path(z: true))
        XCTAssertLessThan(max(sent.fromY, sent.toY), 568, "払いの始点がシートの上に落ちた")
        XCTAssertGreaterThan(min(sent.fromY, sent.toY), 168)
    }

    /// 塗り順の無い木では手前を推測しない(従来どおり枠と画面の交わり全体)
    func testTreeWithoutPaintOrderIsUntouched() throws {
        let sent = try XCTUnwrap(path(z: false))
        XCTAssertGreaterThan(max(sent.fromY, sent.toY), 568)
    }
}
