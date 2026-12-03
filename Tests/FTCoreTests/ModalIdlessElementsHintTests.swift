// id で指して見つからず、開いたモーダルの中に id の無い操作できる要素があるときだけ、
// 失敗文が「対象はモーダルの中の id の無い要素かもしれない」と添える(型・ラベルの一致で候補は推さない)。

import XCTest
@testable import FTCore

final class ModalIdlessElementsHintTests: XCTestCase {
    private let clause = "may be one of the elements inside the modal that have no id"

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: elements, truncatedCount: 0, keyboardShown: false, keyboardFrame: nil,
                         modalScope: ModalScopeCover(droppedCount: 4, frames: [FTRect(x: 41, y: 205, width: 320, height: 190)]))
    }

    private func element(_ type: String, id: String?, label: String? = nil) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 71, y: 270, width: 260, height: 35), depth: 2)
    }

    func testIdTargetWithAnIdlessOperableElementInTheModalGetsTheClause() throws {
        let step = FlowStep(action: "type", locator: FlowLocator(id: "field_prompt"), text: "abc")
        let hint = try XCTUnwrap(StepExecutor.modalScopeHint(snapshot([element("textField", id: nil)]), step: step))
        XCTAssertTrue(hint.contains(clause), hint)
        XCTAssertTrue(hint.contains("close the modal"), "裏にある場合の対処は残す: \(hint)")
    }

    func testNoClauseWhenEveryOperableElementHasAnIdOrOnlyLayoutIsIdless() throws {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_x"))
        let allIds = try XCTUnwrap(StepExecutor.modalScopeHint(snapshot([element("button", id: "btn_ok")]), step: step))
        XCTAssertFalse(allIds.contains(clause), allIds)
        let layoutOnly = try XCTUnwrap(StepExecutor.modalScopeHint(snapshot([element("other", id: nil, label: "x")]), step: step))
        XCTAssertFalse(layoutOnly.contains(clause), layoutOnly)
    }

    func testNoClauseForALabelTargetOrWithoutAStep() throws {
        let tree = snapshot([element("textField", id: nil)])
        let byLabel = FlowStep(action: "tap", locator: FlowLocator(label: "OK"))
        XCTAssertFalse(try XCTUnwrap(StepExecutor.modalScopeHint(tree, step: byLabel)).contains(clause))
        XCTAssertFalse(try XCTUnwrap(StepExecutor.modalScopeHint(tree)).contains(clause))
    }

    func testTheTapFailurePathPassesTheStep() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+Actions.swift"), encoding: .utf8)
        XCTAssertTrue(text.contains("Self.modalScopeHint(hintSnapshot, step: step)"))
    }
}
