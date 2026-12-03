// 空打ちが同じ押せる要素の中で始まり終わらないこと / 文言の出し分け / 起動し直しで type の後の印が倒れること

import XCTest
@testable import FTCore

final class EmptyDragPressableAndLaunchResetTests: XCTestCase {
    private func el(_ type: String, _ frame: FTRect, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: nil, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: 1, scrollable: scrollable)
    }

    func testBothPointsInsideOnePressableIsRefused() {
        let row = el("cell", FTRect(x: 0, y: 795, width: 402, height: 48))
        XCTAssertTrue(EmptyDragGeometry.endsInSamePressable(from: (53, 825), to: (94.7, 825), vertical: true, alongAxisMinTravel: 22, in: [row]))
    }

    /// 軸に沿って遊び以上動く空打ちは同じ行の中でも撃つ(E2EX-CMP の xcuitest の `#nav_dialogs` の形: 201,825 → 201,803)
    func testAlongAxisDragBeyondTouchSlopIsAllowedInsideOnePressable() {
        let row = el("cell", FTRect(x: 0, y: 778, width: 402, height: 96))
        XCTAssertFalse(EmptyDragGeometry.endsInSamePressable(from: (201, 825), to: (201, 803), vertical: true, alongAxisMinTravel: 22, in: [row]))
        XCTAssertTrue(EmptyDragGeometry.endsInSamePressable(from: (201, 825), to: (201, 815), vertical: true, alongAxisMinTravel: 22, in: [row]))
        XCTAssertTrue(EmptyDragGeometry.endsInSamePressable(from: (201, 825), to: (201, 803), vertical: false, alongAxisMinTravel: 22, in: [row]))
    }

    func testEndOutsideThePressableOrNonPressableOrScrollerIsAllowed() {
        let row = el("cell", FTRect(x: 0, y: 795, width: 100, height: 48))
        XCTAssertFalse(EmptyDragGeometry.endsInSamePressable(from: (53, 825), to: (104, 825), vertical: true, alongAxisMinTravel: 22, in: [row]))
        let plain = el("staticText", FTRect(x: 0, y: 795, width: 402, height: 48))
        XCTAssertFalse(EmptyDragGeometry.endsInSamePressable(from: (53, 825), to: (94, 825), vertical: true, alongAxisMinTravel: 22, in: [plain]))
        let scroller = el("cell", FTRect(x: 0, y: 0, width: 402, height: 874), scrollable: true)
        XCTAssertFalse(EmptyDragGeometry.endsInSamePressable(from: (53, 825), to: (94, 825), vertical: true, alongAxisMinTravel: 22, in: [scroller]))
    }

    func testRemedyDoesNotClaimASendWhenContentNeverMoved() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down")
        let notSent = StepExecutor.uncoverRemedy(cover: "#bar", step: step, searchMovedContent: false)
        XCTAssertTrue(notSent.contains("the search never moved the content, so the target is where it was; scroll it out from under #bar"), notSent)
        XCTAssertFalse(notSent.contains("did not bring the target out"), notSent)
        let sent = StepExecutor.uncoverRemedy(cover: "#bar", step: step, searchMovedContent: true)
        XCTAssertTrue(sent.contains("did not bring the target out"), sent)
    }

    func testSearchMovedContentReadsTheLastSearchEndTrace() {
        let executor = StepExecutor(driver: FakeAppDriver(name: "d", log: CallLog()), isAndroid: false, tunables: RunTunables())
        XCTAssertFalse(executor.searchMovedContentThisStep)
        executor.trace(.scrollSearchEnd, facts: ["contentEverMoved": "true"])
        XCTAssertTrue(executor.searchMovedContentThisStep)
        executor.trace(.scrollSearchEnd, facts: ["contentEverMoved": "false"])
        XCTAssertFalse(executor.searchMovedContentThisStep)
    }

    func testLaunchClearsThePendingTypeKeyboardMarks() {
        let executor = StepExecutor(driver: FakeAppDriver(name: "d", log: CallLog()), isAndroid: false, tunables: RunTunables())
        executor.pendingTypeKeyboardCheck = true
        executor.keyboardWaitFollowsFieldTap = true
        executor.keyboardFrameBeforeType = FTRect(x: 0, y: 600, width: 402, height: 274)
        executor.pendingTypeEndedWithNewline = true
        executor.noteAppLaunched(bundleID: "com.example.app")
        XCTAssertFalse(executor.pendingTypeKeyboardCheck)
        XCTAssertFalse(executor.keyboardWaitFollowsFieldTap)
        XCTAssertNil(executor.keyboardFrameBeforeType)
        XCTAssertFalse(executor.pendingTypeEndedWithNewline)
    }
}
