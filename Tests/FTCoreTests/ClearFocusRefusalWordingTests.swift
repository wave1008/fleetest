// 33周目 im4 F2: iOS の静的テキストへの clearInput(#id) の赤が、XCUITest ランナーの 422「tapping the ref …」をそのまま出した
// (DSL の利用者は ref を渡していない)。DSL の言葉(ロケータ)に直し、静的テキストなら入力欄でないことを添える

import XCTest
@testable import FTCore

final class ClearFocusRefusalWordingTests: XCTestCase {
    private func element(_ type: String) -> ElementInfo {
        ElementInfo(ref: 7, type: type, identifier: "txt_echo_single", label: "abc", value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 20), depth: 1)
    }
    private let step = FlowStep(action: "clearInput", locator: FlowLocator(id: "txt_echo_single"))
    private let runnerBody = "tapping the ref did not move keyboard focus to it within 1.5s — focus is still on another field,"
        + " so typing now would put the text into that field instead"

    func testRunnerRefusalIsReworded() {
        let error = StepExecutor.clearFocusRefusalInDSLTerms(DriverError.badResponse(status: 422, body: runnerBody),
                                                            step: step, element: element("staticText"))
        guard case DriverError.badResponse(422, let body) = error else { return XCTFail("\(error)") }
        XCTAssertFalse(body.contains("the ref"), body)
        XCTAssertTrue(body.contains("txt_echo_single"), body)
        XCTAssertTrue(body.contains("within 1.5s"), "ランナーの事実(待った秒数)を落とした: \(body)")
        XCTAssertTrue(body.contains("staticText"), body)
        let field = StepExecutor.clearFocusRefusalInDSLTerms(DriverError.badResponse(status: 422, body: runnerBody),
                                                            step: step, element: element("textField"))
        guard case DriverError.badResponse(422, let fieldBody) = field else { return XCTFail("\(field)") }
        XCTAssertFalse(fieldBody.contains("staticText"), fieldBody)
        let split = FailureTextLayout.splitRemedy(fieldBody)
        XCTAssertFalse(split.fact.contains("hideKeyboard"), split.fact)
        XCTAssertTrue(fieldBody.contains("hideKeyboard()") && fieldBody.contains("under a bar"), "欄の赤に対処が無い: \(fieldBody)")
    }

    /// ランナーの「nothing has keyboard focus … If you passed a ref」も DSL の言葉に直す(43周目 im4 F3)
    func testNoFocusRefusalDropsTheRefAdvice() {
        let body = "nothing has keyboard focus, so there is no field to clear. If you passed a ref, it is probably not the input"
            + " element itself — tapping a container does not move focus. Tap the field (or pass the ref of the element whose type"
            + " is a text field) and try again"
        let error = StepExecutor.clearFocusRefusalInDSLTerms(DriverError.badResponse(status: 422, body: body),
                                                            step: step, element: element("staticText"))
        guard case DriverError.badResponse(422, let reworded) = error else { return XCTFail("\(error)") }
        XCTAssertFalse(reworded.contains("ref"), reworded)
        XCTAssertTrue(reworded.contains("nothing has keyboard focus, so there is no field to clear"), reworded)
        XCTAssertTrue(reworded.contains("txt_echo_single") && reworded.contains("staticText"), reworded)
    }

    func testOtherErrorsPassThrough() {
        let other = StepExecutor.clearFocusRefusalInDSLTerms(DriverError.badResponse(status: 422, body: "something else"),
                                                            step: step, element: element("staticText"))
        guard case DriverError.badResponse(422, let body) = other else { return XCTFail("\(other)") }
        XCTAssertEqual(body, "something else")
    }

    /// type が「欄がキーボードの下に数 pt しか出ていない」形で受けるランナーの 422 は、ref を渡す案内でなく DSL で従える対処を次の行に言う
    func testFocusDidNotMoveRefusalDropsTheRefAdviceAndSplitsTheRemedy() {
        let body = "keyboard focus did not move when the target was tapped — it is still on the field that had it before,"
            + " so type would act on that field instead. The ref is probably not a text input: pass the ref of the input element itself"
        let error = StepExecutor.clearFocusRefusalInDSLTerms(DriverError.badResponse(status: 422, body: body),
                                                            step: step, element: element("textField"))
        guard case DriverError.badResponse(422, let reworded) = error else { return XCTFail("\(error)") }
        XCTAssertFalse(reworded.contains("pass the ref"), reworded)
        XCTAssertFalse(reworded.contains("probably not a text input"), reworded)
        let split = FailureTextLayout.splitRemedy(reworded)
        XCTAssertTrue(split.fact.contains("txt_echo_single") && split.fact.contains("keyboard focus did not move"), split.fact)
        XCTAssertFalse(split.fact.contains("hideKeyboard"), "対処は1行目に混ぜない: \(split.fact)")
        XCTAssertTrue(split.remedyLines.contains("hideKeyboard()"), reworded)
    }

    /// ランナーの文言の先頭と同期(片方だけ変えると黙って直さなくなる)
    func testPrefixMatchesTheRunner() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"),
                                encoding: .utf8)
        XCTAssertTrue(source.contains("\"" + StepExecutor.runnerFocusRefusalPrefix + " within\""), "ランナーの 422 の文言が変わった")
        XCTAssertTrue(source.contains("BridgeError(422, \"" + StepExecutor.runnerFocusDidNotMovePrefix), "ランナーの焦点が動かない 422 の文言が変わった")
        XCTAssertTrue(source.contains("BridgeError(422, \"" + StepExecutor.runnerNoFocusPrefix), "ランナーの焦点無しの 422 の文言が変わった")
        // 消え残りの 422(StepExecutor+ClearResidual の recoveredEmptyRefusal が先頭で見分ける)
        XCTAssertTrue(source.contains("BridgeError(422, \"" + ClearResidualCheck.runnerEmptyRefusalPrefix + "\""), "ランナーの消え残りの 422 の文言が変わった")
    }

    /// staticText の対象: 1行目は事実だけ(二重の句点が無い)・対処は次の1行だけ(DR-283)
    func testStaticTextTargetKeepsTheFactLineFreeOfTheRemedy() {
        let didNotMove = "keyboard focus did not move when the target was tapped — it is still on the field that had it before,"
            + " so type would act on that field instead. The ref is probably not a text input: pass the ref of the input element itself"
        let noFocus = "nothing has keyboard focus, so there is no field to clear. If you passed a ref, it is probably not the input"
            + " element itself — tapping a container does not move focus. Tap the field and try again"
        for runner in [runnerBody, didNotMove, noFocus] {
            let error = StepExecutor.clearFocusRefusalInDSLTerms(DriverError.badResponse(status: 422, body: runner),
                                                                step: step, element: element("staticText"))
            guard case DriverError.badResponse(422, let reworded) = error else { return XCTFail("\(error)") }
            XCTAssertFalse(reworded.contains(".."), reworded)
            let split = FailureTextLayout.splitRemedy(reworded)
            XCTAssertTrue(split.fact.contains("staticText"), split.fact)
            XCTAssertFalse(split.fact.lowercased().contains("point the selector"), "対処は1行目に混ぜない: \(split.fact)")
            XCTAssertEqual(reworded.components(separatedBy: "\n").count, 2, reworded)
            XCTAssertEqual(reworded.lowercased().components(separatedBy: "point the selector").count - 1, 1, reworded)
        }
    }
}
