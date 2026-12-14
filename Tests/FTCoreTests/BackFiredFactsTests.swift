// back() の足跡 `back-fired`(撃ったものと照会の答え)の欄と、TypeOutsideChange の差の組み立て。
import XCTest
@testable import FTCore

final class BackFiredFactsTests: XCTestCase {
    func testNothingRecordedLeavesNoFacts() {
        XCTAssertNil(BackFiredFacts().traceFacts)
    }

    func testBackButtonTapRecordsFrameAndNotAskedGate() {
        let gate = BackGestureGate { .unknown }
        gate.recordFired(.tapBackButton, backButton: FTRect(x: 16, y: 62, width: 44, height: 44))
        let facts = gate.firedFacts.traceFacts
        XCTAssertEqual(facts?["fired"], "tap-back-button")
        XCTAssertEqual(facts?["backButton"], "16,62 44x44")
        XCTAssertEqual(facts?["gate"], "not-asked")
        XCTAssertNil(facts?["dragFrom"])
    }

    func testDragRecordsGateAnswerAndPath() async {
        let gate = BackGestureGate { .present }
        let skipped = await gate.skipsDrag()
        XCTAssertFalse(skipped)
        gate.recordFired(.drag, backButton: nil, drag: (.init(x: 1, y: 400), .init(x: 260, y: 400)))
        let facts = gate.firedFacts.traceFacts
        XCTAssertEqual(facts?["fired"], "drag")
        XCTAssertEqual(facts?["gate"], "present")
        XCTAssertEqual(facts?["backButton"], "none")
        XCTAssertEqual(facts?["dragFrom"], "1,400")
        XCTAssertEqual(facts?["dragTo"], "260,400")
    }

    func testSkippedRecordsAbsent() async {
        let gate = BackGestureGate { .absent }
        let skipped = await gate.skipsDrag()
        XCTAssertTrue(skipped)
        gate.recordFired(.none, backButton: nil)
        XCTAssertEqual(gate.firedFacts.traceFacts?["fired"], "none")
        XCTAssertEqual(gate.firedFacts.traceFacts?["gate"], "absent")
    }

    private func node(_ type: String, id: String?, label: String?) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 1, y: 1, width: 10, height: 10), depth: 1)
    }

    func testOutsideChangeListsRemovedAddedAndKeyboard() {
        let field = node("textField", id: "f", label: nil)
        let before = [field, node("button", id: "close", label: "閉じる"), node("staticText", id: nil, label: "same")]
        let after = [field, node("staticText", id: "echo", label: "echo=1"), node("staticText", id: nil, label: "same")]
        let facts = TypeOutsideChange.facts(field: field, before: before, after: after,
                                            keyboardBefore: true, keyboardAfter: false)
        XCTAssertEqual(facts["removed"], "button close \"閉じる\"")
        XCTAssertEqual(facts["added"], "staticText echo \"echo=1\"")
        XCTAssertEqual(facts["removedCount"], "1")
        XCTAssertEqual(facts["addedCount"], "1")
        XCTAssertEqual(facts["keyboardBefore"], "true")
        XCTAssertEqual(facts["keyboardAfter"], "false")
        let unknown = TypeOutsideChange.facts(field: field, before: before, after: after, keyboardBefore: nil, keyboardAfter: nil)
        XCTAssertNil(unknown["keyboardBefore"])
    }
}
