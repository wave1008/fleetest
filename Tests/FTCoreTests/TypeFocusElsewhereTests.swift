import XCTest

@testable import FTCore

/// 叩いても焦点が別の欄に残る形(叩く点がバーの下)の打鍵: 打つ前の確かめの条件と、打った後に前の欄が増えたかの判定
final class TypeFocusElsewhereTests: XCTestCase {
    private func field(_ id: String, value: String? = nil, focused: Bool? = nil, type: String = "textField",
                       y: Double = 100, ref: Int) -> ElementInfo {
        var element = ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value, placeholder: nil, enabled: true,
                                  frame: FTRect(x: 16, y: y, width: 343, height: 34), depth: 1)
        element.focused = focused
        return element
    }

    func testTheLiveCheckIsAskedOnlyWhenAnotherNamedInputHadFocus() {
        let target = field("field_number", y: 51, ref: 1)
        let bottom = field("field_bottom", focused: true, y: 604, ref: 2)
        XCTAssertTrue(TypeReadback.anotherInputHadFocus(tapped: target, elements: [target, bottom]))
        XCTAssertFalse(TypeReadback.anotherInputHadFocus(
            tapped: target, elements: [field("field_number", focused: true, y: 51, ref: 1), field("field_bottom", ref: 2)]))
        XCTAssertFalse(TypeReadback.anotherInputHadFocus(tapped: target, elements: [target, field("field_bottom", ref: 2)]))
    }

    func testThePreviouslyFocusedFieldThatGainedTheTextIsNamed() {
        let target = field("field_number", y: 51, ref: 1)
        let before = [target, field("field_bottom", value: "最後の欄", focused: true, y: 604, ref: 2)]
        let after = [field("field_bottom", value: "最後の欄2026", y: 604, ref: 9)]
        XCTAssertEqual(TypeReadback.priorFocusedInputThatReceived(target, typed: "2026", before: before, after: after)?
            .identifier, "field_bottom")
        let masked = [target, field("password", value: "••", focused: true, type: "secureTextField", y: 604, ref: 2)]
        let maskedAfter = [field("password", value: "••••••", type: "secureTextField", y: 604, ref: 9)]
        XCTAssertNotNil(TypeReadback.priorFocusedInputThatReceived(target, typed: "2026", before: masked, after: maskedAfter))
    }

    func testAnUnchangedOrUnrelatedFieldIsNotBlamed() {
        let target = field("field_number", y: 51, ref: 1)
        let bottom = field("field_bottom", value: "最後の欄", focused: true, y: 604, ref: 2)
        func received(before: [ElementInfo], after: [ElementInfo]) -> ElementInfo? {
            TypeReadback.priorFocusedInputThatReceived(target, typed: "2026", before: before, after: after)
        }
        XCTAssertNil(received(before: [target, bottom], after: [bottom]), "値が動いていない")
        XCTAssertNil(received(before: [target, bottom], after: [field("field_bottom", value: "最後の欄abcd", y: 604, ref: 9)]),
                     "打った文字でない増え方")
        XCTAssertNil(received(before: [target, field("field_bottom", value: "最後の欄", y: 604, ref: 2)],
                              after: [field("field_bottom", value: "最後の欄2026", y: 604, ref: 9)]),
                     "焦点を持っていなかった欄")
        XCTAssertNil(received(before: [field("field_number", focused: true, y: 51, ref: 1)],
                              after: [field("field_number", value: "2026", y: 51, ref: 1)]), "対象そのもの")
    }

    /// 上の判定は `focused` を読む。ランナーの ref の表が焦点の印を付ける前の木から作られると、どれも一度も働かない
    func testTheRunnerKeepsTheFocusFlagInItsRefTable() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let code = try String(contentsOf: root.appendingPathComponent(
            "Runner/FleetestRunnerUITests/BridgeRouter.swift"), encoding: .utf8)
        let built = code.components(separatedBy: "\n").filter { $0.contains("refElements = Dictionary(") }
        XCTAssertEqual(built.count, 1, "ref の表を作る場所が増えたら、焦点の印があるかを確かめる")
        XCTAssertTrue(built.first?.contains("zip(flagged.map(\\.ref), flagged)") == true, built.first ?? "")
        let flag = try XCTUnwrap(code.range(of: "let flagged = withFocusedFlag(cap.elements"))
        let table = try XCTUnwrap(code.range(of: "refElements = Dictionary("))
        XCTAssertLessThan(flag.lowerBound, table.lowerBound)
    }

    /// ランナーは単体テストで通せないので配線をソースで固定する: 打つ前の確かめは押した後・打鍵の前、後の判定は赤
    func testTheRunnerRefusesBeforeTypingAndFailsAfterTheFact() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let code = try String(contentsOf: root.appendingPathComponent(
            "Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"), encoding: .utf8)
        let tap = try XCTUnwrap(code.range(of: "Self.tapBeforeTyping(coordinate(app, point))"))
        let check = try XCTUnwrap(code.range(of: "try requireFocusLeftPreviousField(app, ref: ref, before: markBefore, tapped: point)"), "打つ前の確かめが未配線")
        let cursor = try XCTUnwrap(code.range(of: "moveCursorToEndAfterRefocus(app, ref: ref)"))
        XCTAssertLessThan(tap.lowerBound, check.lowerBound)
        XCTAssertLessThan(check.lowerBound, cursor.lowerBound, "打鍵(Cmd+↓ を含む)より前に断ること")
        XCTAssertTrue(code.contains("TypeReadback.anotherInputHadFocus(tapped: target"))
        let after = try XCTUnwrap(code.range(of: "TypeReadback.priorFocusedInputThatReceived("), "後の判定が未配線")
        let refusal = try XCTUnwrap(code.range(of: "throw BridgeError(422", range: after.upperBound..<code.endIndex))
        XCTAssertLessThan(code.distance(from: after.upperBound, to: refusal.lowerBound), 400)
    }
}

/// 焦点の欄が無いままのロケータなし `type` の断りは、打つ手の言葉で言う(消去の話・ref の話をしない)
final class UnfocusedTypeRefusalWordingTests: XCTestCase {
    private let refusal = DriverError.badResponse(status: 422,
        body: "nothing has keyboard focus, so there is no field to clear. If you passed a ref, it is probably not the input element itself")

    private func failure(step: FlowStep) async -> String {
        let driver = FakeAppDriver(name: "primary", log: CallLog())
        driver.clearInputError = refusal
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        guard case .failed(let message) = await executor.execute(step).status else { return "not failed" }
        return message
    }

    func testBareTypeSaysToTapTheField() async {
        let message = await failure(step: FlowStep(action: "type", text: "zzz", replace: true))
        XCTAssertTrue(message.contains("nothing to type into"), message)
        XCTAssertTrue(message.contains("Tap the input field first"), message)
        XCTAssertFalse(message.contains("clear"), message)
        XCTAssertFalse(message.contains("ref"), message)
    }

    func testBareClearKeepsItsOwnWording() async {
        let message = await failure(step: FlowStep(action: "clearInput"))
        XCTAssertTrue(message.contains("no field to clear"), message)
    }
}

/// 消した後の `/type` の 422 は投げて抜ける: 消した事実を足し、ref の言葉は DSL に出さない
final class TypeRefusalAfterClearWordingTests: XCTestCase {
    private let refusal = DriverError.badResponse(status: 422, body: "tapping the ref did not move keyboard focus to it"
        + " within 1.5s — focus is still on another field, so nothing was typed")

    private func failure(locator: FlowLocator?, refusal: DriverError? = nil) async -> String {
        func input(_ value: String) -> ElementInfo {
            ElementInfo(ref: 1, type: "textField", identifier: "field", label: nil, value: value, placeholder: nil,
                        enabled: true, frame: FTRect(x: 1, y: 1, width: 100, height: 20), depth: 0, focused: true)
        }
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[input("old")], [input("")]])
        driver.typeError = refusal ?? self.refusal
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "type", locator: locator, text: "new", replace: true))
        guard case .failed(let message) = outcome.status else { return "not failed: \(outcome.status)" }
        return message
    }

    func testBothTypeRoutesSayTheContentWasClearedAndDropTheRef() async {
        for locator in [FlowLocator(id: "field"), nil] {
            let message = await failure(locator: locator)
            XCTAssertTrue(message.contains("had already cleared"), message)
            XCTAssertTrue(message.contains("did not move keyboard focus"), message)
            XCTAssertFalse(message.contains("the ref"), message)
        }
    }

    /// 本文を差し替える言い換え(焦点が無い)でも、消した事実は残る
    func testNoFocusRefusalAfterTheClearStillSaysItWasCleared() async {
        let noFocus = DriverError.badResponse(status: 422, body: StepExecutor.runnerNoFocusPrefix + " nothing to clear")
        let message = await failure(locator: nil, refusal: noFocus)
        XCTAssertTrue(message.contains("had already cleared"), message)
        XCTAssertTrue(message.contains("Tap the input field first"), message)
    }
}
