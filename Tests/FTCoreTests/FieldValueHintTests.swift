//: text 系の検証が、ラベルを持たず値だけを持つ入力欄に当たったときの失敗文の事実

import XCTest
@testable import FTCore

final class FieldValueHintTests: XCTestCase {
    private func field(type: String = "textField", label: String? = nil, value: String? = "hello123") -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: "field_single", label: label, value: value, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1)
    }

    func testNamesTheValueOfALabellessField() {
        let hint = StepExecutor.fieldValueHint(assert: "textIs", element: field())
        XCTAssertTrue(hint.contains("\"hello123\""), hint)
        XCTAssertTrue(hint.contains("valueIs"), hint)
    }

    func testSilentWhenTheFieldHasALabel() {
        XCTAssertEqual(StepExecutor.fieldValueHint(assert: "textIs", element: field(label: "Name")), "")
    }

    func testSilentWithoutValueOrForNonInputsAndOtherAssertions() {
        XCTAssertEqual(StepExecutor.fieldValueHint(assert: "textIs", element: field(value: nil)), "")
        XCTAssertEqual(StepExecutor.fieldValueHint(assert: "textIs", element: field(value: "")), "")
        XCTAssertEqual(StepExecutor.fieldValueHint(assert: "textIs", element: field(type: "staticText")), "")
        XCTAssertEqual(StepExecutor.fieldValueHint(assert: "valueIs", element: field()), "")
        XCTAssertEqual(StepExecutor.fieldValueHint(assert: "idEquals", element: field()), "")
        XCTAssertEqual(StepExecutor.fieldValueHint(assert: "textIs", element: nil), "")
    }

    func testNeverEchoesAMaskedFieldValue() {
        XCTAssertEqual(StepExecutor.fieldValueHint(assert: "textIs",
                                                   element: field(type: "secureTextField", value: "••••")), "")
    }

    /// secure の欄は型で決める(値の文字が伏せ字かでは決めない)。value 系だけ・secure の欄だけ
    func testSecureFieldValueAssertSaysItIsOnlyReadableMasked() {
        let hint = StepExecutor.maskedValueHint(assert: "valueEquals", element: field(type: "secureTextField", value: "••••"))
        XCTAssertTrue(hint.contains("secure field") && hint.contains("masked"), hint)
        XCTAssertTrue(hint.contains("\n"), "対処は次の行: \(hint)")
        XCTAssertEqual(StepExecutor.maskedValueHint(assert: "valueEquals", element: field(type: "secureTextField", value: "pw12")).isEmpty, false,
                       "値が伏せ字でなくても型が secure なら言う")
        XCTAssertEqual(StepExecutor.maskedValueHint(assert: "valueEquals", element: field(value: "••••")), "", "伏せ字の文字だけでは決めない")
        XCTAssertEqual(StepExecutor.maskedValueHint(assert: "textIs", element: field(type: "secureTextField")), "")
        XCTAssertEqual(StepExecutor.maskedValueHint(assert: "valueEquals", element: nil), "")
    }
}
