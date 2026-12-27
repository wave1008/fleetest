// 空打ちが同じ押せる要素の中で始まり終わらないこと / 文言の出し分け / 起動し直しで type の後の印が倒れること

import XCTest
@testable import FTCore

final class EmptyDragPressableAndLaunchResetTests: XCTestCase {
    private func el(_ type: String, _ frame: FTRect, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: nil, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: 1, scrollable: scrollable)
    }

    private let phone = FTRect(x: 0, y: 0, width: 402, height: 874)

    func testBothPointsInsideOnePressableIsRefused() {
        let row = el("cell", FTRect(x: 0, y: 795, width: 402, height: 48))
        XCTAssertTrue(EmptyDragGeometry.endsInSamePressable(from: (53, 825), to: (94.7, 825), of: nil, vertical: true, alongAxisMinTravel: 22, in: [row], screen: phone))
    }

    /// 軸に沿って遊び以上動く空打ちは同じ行の中でも撃つ(E2EX-CMP の xcuitest の `#nav_dialogs` の形: 201,825 → 201,803)
    func testAlongAxisDragBeyondTouchSlopIsAllowedInsideOnePressable() {
        let row = el("cell", FTRect(x: 0, y: 778, width: 402, height: 96))
        XCTAssertFalse(EmptyDragGeometry.endsInSamePressable(from: (201, 825), to: (201, 803), of: nil, vertical: true, alongAxisMinTravel: 22, in: [row], screen: phone))
        XCTAssertTrue(EmptyDragGeometry.endsInSamePressable(from: (201, 825), to: (201, 815), of: nil, vertical: true, alongAxisMinTravel: 22, in: [row], screen: phone))
        XCTAssertTrue(EmptyDragGeometry.endsInSamePressable(from: (201, 825), to: (201, 803), of: nil, vertical: false, alongAxisMinTravel: 22, in: [row], screen: phone))
    }

    func testEndOutsideThePressableOrNonPressableOrScrollerIsAllowed() {
        let row = el("cell", FTRect(x: 0, y: 795, width: 100, height: 48))
        XCTAssertFalse(EmptyDragGeometry.endsInSamePressable(from: (53, 825), to: (104, 825), of: nil, vertical: true, alongAxisMinTravel: 22, in: [row], screen: phone))
        let plain = el("staticText", FTRect(x: 0, y: 795, width: 402, height: 48))
        XCTAssertFalse(EmptyDragGeometry.endsInSamePressable(from: (53, 825), to: (94, 825), of: nil, vertical: true, alongAxisMinTravel: 22, in: [plain], screen: phone))
        let scroller = el("cell", FTRect(x: 0, y: 0, width: 402, height: 874), scrollable: true)
        XCTAssertFalse(EmptyDragGeometry.endsInSamePressable(from: (53, 825), to: (94, 825), of: nil, vertical: true, alongAxisMinTravel: 22, in: [scroller], screen: phone))
    }

    /// 画面より狭いシートの行から横へ抜く空打ちを、裏の全幅の行・暗幕が両端を含むだけで止めない(iPad の CMP: 止めると直後のタップが慣性に吸われる)。
    /// 手前の要素が両端を含むとき・対象が押せない文字のときは従来どおり止める
    func testElementsBehindThePressedRowDoNotCount() {
        func at(_ ref: Int, _ type: String, _ frame: FTRect) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 1)
        }
        let behind = at(36, "button", FTRect(x: 0, y: 1002, width: 1032, height: 100))
        let row = at(80, "button", FTRect(x: 196, y: 1031, width: 640, height: 56))
        let front = at(90, "button", FTRect(x: 0, y: 1002, width: 1032, height: 100))
        let text = at(81, "staticText", FTRect(x: 212, y: 1047, width: 600, height: 24))
        func ends(_ target: ElementInfo, _ elements: [ElementInfo]) -> Bool {
            EmptyDragGeometry.endsInSamePressable(from: (516, 1059), to: (840, 1059), of: target, vertical: true,
                                                  alongAxisMinTravel: 22, in: elements,
                                                  screen: FTRect(x: 0, y: 0, width: 1032, height: 1376))
        }
        XCTAssertFalse(ends(row, [behind, row]))
        XCTAssertTrue(ends(row, [behind, row, front]))
        XCTAssertTrue(ends(text, [behind, row, text]))
    }

    func testRemedyDoesNotClaimASendWhenContentNeverMoved() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down")
        let notSent = StepExecutor.uncoverRemedy(cover: "#bar", step: step, searchMovedContent: false)
        XCTAssertTrue(notSent.contains("The search never moved the content, so the target is where it was."), notSent)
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
        executor.pendingTypeKeyboard = .init(keyboardBefore: FTRect(x: 0, y: 600, width: 402, height: 274),
                                             endedWithNewline: true, followsFieldTap: true)
        executor.noteAppLaunched(bundleID: "com.example.app")
        XCTAssertNil(executor.pendingTypeKeyboard)
    }
}
