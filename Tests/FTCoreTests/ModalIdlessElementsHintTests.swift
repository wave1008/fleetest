// id で指して見つからず、開いたモーダルの中に id の無い操作できる要素があるときだけ、
// 失敗文が「対象はモーダルの中の id の無い要素かもしれない」と添える(型・ラベルの一致で候補は推さない)。

import XCTest
import FTTestSupport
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

    // ラベルで指して見つからず、モーダルの枠の中にラベルの無い押せる要素(id だけ)があるとき id を挙げる
    private let labelless = "the app reports no label for"

    func testLabelTargetWithLabellessClickablesInTheModalNamesTheirIds() throws {
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "OK"))
        let hint = try XCTUnwrap(StepExecutor.modalScopeHint(
            snapshot([element("button", id: "btn_alert_ok"), element("button", id: "btn_alert_cancel")]), step: step))
        XCTAssertTrue(hint.contains(labelless), hint)
        XCTAssertTrue(hint.contains("#btn_alert_ok") && hint.contains("#btn_alert_cancel"), hint)
        XCTAssertTrue(hint.contains("close the modal"), "裏にある場合の対処は残す: \(hint)")
    }

    func testNoLabellessClauseForCounterExamples() throws {
        let byLabel = FlowStep(action: "tap", locator: FlowLocator(label: "OK"))
        let byId = FlowStep(action: "tap", locator: FlowLocator(id: "btn_x"))
        // ラベルの有る要素・押せない型・id の無い要素・id 指定・step 無し・枠の外の要素は言わない
        for tree in [snapshot([element("button", id: "btn_ok", label: "OK")]),
                     snapshot([element("other", id: "box")]),
                     snapshot([element("button", id: nil)])] {
            XCTAssertFalse(try XCTUnwrap(StepExecutor.modalScopeHint(tree, step: byLabel)).contains(labelless))
        }
        let ids = snapshot([element("button", id: "btn_ok")])
        XCTAssertFalse(try XCTUnwrap(StepExecutor.modalScopeHint(ids, step: byId)).contains(labelless))
        XCTAssertFalse(try XCTUnwrap(StepExecutor.modalScopeHint(ids)).contains(labelless))
        var outside = element("button", id: "btn_far")
        outside.frame = FTRect(x: 0, y: 700, width: 50, height: 40)
        XCTAssertFalse(try XCTUnwrap(StepExecutor.modalScopeHint(snapshot([outside]), step: byLabel)).contains(labelless))
    }

    func testLabellessClauseCapsTheIdList() throws {
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "OK"))
        let many = (1...6).map { element("button", id: "b\($0)") }
        let hint = try XCTUnwrap(StepExecutor.modalScopeHint(snapshot(many), step: step))
        XCTAssertTrue(hint.contains("#b4") && !hint.contains("#b5") && hint.contains("…"), hint)
    }

    /// 書けない id(メモリアドレス入り = 起動のたびに変わる)は挙げない(`SelectorNaming.isWritableIdentifier`)
    func testLabellessClauseSkipsUnwritableIds() throws {
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "OK"))
        let unstable = try XCTUnwrap(StepExecutor.modalScopeHint(snapshot([element("button", id: "Foo<0x808a60000>")]), step: step))
        XCTAssertFalse(unstable.contains(labelless), unstable)
    }

    func testTheTapFailurePathPassesTheStep() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try SplitSource.read("Sources/FTCore/StepExecutor+Actions.swift", root: root)
        XCTAssertTrue(text.contains("Self.modalScopeHint(hintSnapshot, step: step, systemUIWaited:"))
    }

    /// 失敗文に挙げる id の上限の既定をリテラルで固定する(他のテストが上限より少ない数で通るので、値を変えても緑のまま通る)
    func testListedIdLimitIsPinned() {
        XCTAssertEqual(ModalScopeContents.listedIdLimit, 4)
    }
}
