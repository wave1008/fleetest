//: text 系の検証が、ラベルを持たず値だけを持つ入力欄に当たったときの失敗文の事実

import XCTest
@testable import FTCore

final class FieldValueHintTests: XCTestCase {
    private func field(type: String = "textField", label: String? = nil, value: String? = "hello123",
                       renderer: String? = nil) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: "field_single", label: label, value: value, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1, renderer: renderer)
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

    /// value 系だけ・secure の欄だけ(型を信じられる実体の View は、値が伏せ字の文字だけでも secure と扱わない)
    func testSecureFieldValueAssertSaysItIsOnlyReadableMasked() {
        let hint = StepExecutor.maskedValueHint(assert: "valueEquals", element: field(type: "secureTextField", value: "••••"))
        XCTAssertTrue(hint.contains("secure field") && hint.contains("masked"), hint)
        XCTAssertTrue(hint.contains("\n"), "対処は次の行: \(hint)")
        XCTAssertEqual(StepExecutor.maskedValueHint(assert: "valueEquals", element: field(type: "secureTextField", value: "pw12")).isEmpty, false,
                       "値が伏せ字でなくても型が secure なら言う")
        XCTAssertEqual(StepExecutor.maskedValueHint(assert: "valueEquals", element: field(value: "••••", renderer: "view")), "", "型を申告する欄は伏せ字の文字だけでは決めない")
        XCTAssertEqual(StepExecutor.maskedValueHint(assert: "textIs", element: field(type: "secureTextField")), "")
        XCTAssertEqual(StepExecutor.maskedValueHint(assert: "valueEquals", element: nil), "")
    }

    /// DR-302: secure の欄への否定の value* / text* は比べられないと断る。期待が伏せ字の文字だけ・空判定・secure でない欄は通常の判定
    func testNegativeAssertOnSecureFieldIsRefusedUnlessExpectationIsMaskOnly() {
        let secure = field(type: "secureTextField", value: "•••")
        for assert in ["valueNotEquals", "valueContainsNot", "valueStartsWithNot", "valueEndsWithNot", "valueMatchesNot",
                       "textNotEquals", "textContainsNot", "textStartsWithNot", "textEndsWithNot", "textMatchesNot"] {
            let refusal = StepExecutor.maskedNegativeRefusal(assert: assert, expected: "pw1", actual: "•••", element: secure)
            XCTAssertNotNil(refusal, assert)
            XCTAssertTrue(refusal?.contains("secure field") == true && refusal?.contains("\n") == true, "\(refusal ?? "")")
            XCTAssertNil(StepExecutor.maskedNegativeRefusal(assert: assert, expected: "•••", actual: "•••", element: secure), "伏せ字だけの期待は長さの確かめ: \(assert)")
            XCTAssertNil(StepExecutor.maskedNegativeRefusal(assert: assert, expected: "pw1", actual: "•••", element: field(value: "•••", renderer: "view")), "secure でない欄")
        }
        XCTAssertNil(StepExecutor.maskedNegativeRefusal(assert: "valueNotEquals", expected: "", actual: "•••", element: secure), "空の期待 = 空でないことの確かめ")
        XCTAssertNil(StepExecutor.maskedNegativeRefusal(assert: "textNotEquals", expected: "pw1", actual: "Password", element: secure), "読んだ値が伏せ字の形でない")
        XCTAssertNil(StepExecutor.maskedNegativeRefusal(assert: "valueNotEquals", expected: "pw1", actual: nil, element: secure))
        XCTAssertNil(StepExecutor.maskedNegativeRefusal(assert: "valueIsEmpty", expected: nil, actual: "•••", element: secure))
        XCTAssertNil(StepExecutor.maskedNegativeRefusal(assert: "valueIsNotEmpty", expected: nil, actual: "•••", element: secure))
        XCTAssertNil(StepExecutor.maskedNegativeRefusal(assert: "valueEquals", expected: "pw1", actual: "•••", element: secure), "肯定は別の経路")
        XCTAssertNil(StepExecutor.maskedNegativeRefusal(assert: "valueNotEquals", expected: "pw1", actual: "•••", element: nil))
    }
}
