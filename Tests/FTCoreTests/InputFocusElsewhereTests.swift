// 消去の撃つ前の断り(焦点が別の入力欄)の判定と、ランナーの配線、Android の 409 の本文を失敗文へ載せる形

import XCTest
@testable import FTCore

final class InputFocusElsewhereTests: XCTestCase {
    private func el(_ ref: Int, _ type: String, _ id: String?, _ f: FTRect, depth: Int = 1) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: f, depth: depth)
    }

    private let single = FTRect(x: 16, y: 260, width: 343, height: 56)
    private let multiline = FTRect(x: 16, y: 303, width: 343, height: 40)

    func testFocusOnAnotherNamedInputIsElsewhereEvenWhenFramesOverlap() {
        let target = el(2, "textView", "field_multiline", multiline)
        let elements = [el(1, "textField", "field_single", single), target]
        XCTAssertTrue(TypeReadback.focusIsOnAnotherField(focusedIdentifier: "field_single", tapped: target, elements: elements))
        let covering = el(1, "textField", "field_single", FTRect(x: 16, y: 300, width: 343, height: 56))
        XCTAssertTrue(TypeReadback.focusIsOnAnotherField(focusedIdentifier: "field_single", tapped: target,
                                                         elements: [covering, target]),
                      "並びの欄は丸ごと覆っていても別の欄")
        let unnamed = el(2, "textView", nil, multiline)
        XCTAssertTrue(TypeReadback.focusIsOnAnotherField(focusedIdentifier: "field_single", tapped: unnamed,
                                                         elements: [elements[0], unnamed]))
    }

    func testFocusThatCannotBeToldApartIsNotElsewhere() {
        let target = el(2, "textView", "field_multiline", multiline)
        let other = el(1, "textField", "field_single", single)
        func elsewhere(_ focused: String, _ tapped: ElementInfo, _ elements: [ElementInfo]) -> Bool {
            TypeReadback.focusIsOnAnotherField(focusedIdentifier: focused, tapped: tapped, elements: elements)
        }
        XCTAssertFalse(elsewhere("field_multiline", target, [other, target]), "叩いた欄そのもの")
        XCTAssertFalse(elsewhere("", target, [other, target]), "identifier の無い焦点")
        XCTAssertFalse(elsewhere("inner_only", target, [other, target]), "木の入力欄に無い identifier")
        let container = el(3, "other", "box", FTRect(x: 0, y: 200, width: 400, height: 200))
        XCTAssertFalse(elsewhere("field_single", container, [other, container]), "容器の ref は中の欄へ移るのが正しい")
        let wrapper = el(4, "textField", "wrapper", FTRect(x: 10, y: 250, width: 360, height: 80))
        let inner = el(6, "textField", "inner", single, depth: 2)
        XCTAssertFalse(elsewhere("inner", wrapper, [inner, wrapper]), "包みと中身")
        XCTAssertFalse(elsewhere("wrapper", inner, [inner, wrapper]), "中身を叩いて包みが焦点を申告")
        let button = el(5, "button", "send", FTRect(x: 0, y: 500, width: 100, height: 40))
        XCTAssertFalse(elsewhere("send", target, [button, target]), "入力欄でない要素の identifier")
    }

    /// 前の欄が送りで木から消え、押しても焦点が前の欄のまま(枠だけ動いた)
    func testFocusStillOnThePriorFieldIsKnownWithoutTheTree() {
        let target = el(1, "textView", "field_multiline", FTRect(x: 0, y: 5, width: 300, height: 80))
        func stayed(_ before: (String, UInt), _ now: (String, UInt), covers: Bool = false, tapped: ElementInfo? = nil) -> Bool {
            TypeReadback.focusStayedOnPriorField(before: (identifier: before.0, type: before.1), now: (identifier: now.0, type: now.1),
                                                 focusCoversTap: covers, tapped: tapped ?? target)
        }
        XCTAssertTrue(stayed(("field_password", 50), ("field_password", 50)))
        XCTAssertFalse(stayed(("field_password", 50), ("field_multiline", 52)), "移った")
        XCTAssertFalse(stayed(("field_multiline", 52), ("field_multiline", 52)), "初めから叩く欄")
        XCTAssertFalse(stayed(("", 49), ("", 49)), "名の無い焦点は言えない")
        XCTAssertFalse(stayed(("inner", 49), ("inner", 49), covers: true), "叩いた点を含む = 包みの中身")
        XCTAssertFalse(stayed(("inner", 49), ("inner", 49), tapped: el(2, "other", "box", FTRect(x: 0, y: 5, width: 300, height: 80))),
                       "容器の ref は中の欄が焦点を持つのが正しい")
    }

    func testRunnerClearAndMaskedTypeAskTheSharedJudgment() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent(
            "Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("self.focusIsOnAnotherField($0, ref: ref)\n"))
        XCTAssertTrue(source.contains("|| self.focusStayed(from: focusBefore, to: $0, ref: ref, tapped: point)"), "消去")
        XCTAssertTrue(source.contains("|| focusStayed(from: before, to: current, ref: ref, tapped: tapped) {"), "伏せ字の追記")
        XCTAssertTrue(source.contains("|| focusStayed(from: before, to: mark, ref: ref, tapped: tapped) {"), "追記")
        XCTAssertTrue(source.contains("if !isAnotherField(mark),"), "消去の焦点待ちが別の欄を受け入れる")
        XCTAssertTrue(source.contains("|| focusIsOnAnotherField(current, ref: ref)\n"), "伏せ字の追記の焦点待ち")
        XCTAssertTrue(source.contains("TypeReadback.focusIsOnAnotherField(focusedIdentifier: mark.identifier"))
    }

    private let androidBody = "cannot clear the field that was tapped (ACTION_SET_TEXT was accepted but the value is still there,"
        + " 4000ms waited; read back \"+1\", refresh ok, ACTION_SET_TEXT accepted 1 time)"

    private func clearMessage(isAndroid: Bool, body: String) async -> String {
        let field = el(1, "textField", "f", FTRect(x: 0, y: 100, width: 300, height: 48))
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[field]])
        primary.clearInputError = DriverError.badResponse(status: 409, body: body)
        let executor = StepExecutor(driver: primary, isAndroid: isAndroid, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "clearInput", locator: FlowLocator(id: "f")))
        guard case .failed(let message) = outcome.status else { XCTFail("\(outcome.status)"); return "" }
        return message
    }

    func testAndroidClearRefusalCarriesTheBridgeFacts() async {
        let message = await clearMessage(isAndroid: true, body: androidBody)
        XCTAssertTrue(message.contains("HTTP 409"), message)
        XCTAssertTrue(message.contains("accepted 1 time") && message.contains("the value is still there"), message)
    }

    func testIOSClearRefusalDoesNotCarryTheBridgeBody() async {
        let message = await clearMessage(isAndroid: false, body: "pass the ref of the input element itself")
        XCTAssertFalse(message.contains("pass the ref"), message)
    }

    func testAndroidRefusalDetailDropsTheRefAdviceAndIgnoresOtherStatuses() {
        let detail = StepExecutor.androidRefusalDetail(DriverError.badResponse(
            status: 409, body: "no-input-focus: nothing has input focus (tap the field by ref first)"), isAndroid: true)
        XCTAssertEqual(detail, ": no-input-focus: nothing has input focus")
        XCTAssertEqual(StepExecutor.androidRefusalDetail(DriverError.badResponse(status: 500, body: "x"), isAndroid: true), "")
        XCTAssertEqual(StepExecutor.androidRefusalDetail(nil, isAndroid: true), "")
    }
}
