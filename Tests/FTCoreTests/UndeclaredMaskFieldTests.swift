import XCTest
@testable import FTCore

/// secure と型で申告しない入力欄(値が `•` だけ)への否定の value* の断りと、当てない側の形
final class UndeclaredMaskFieldTests: XCTestCase {
    private let dots = "\u{2022}\u{2022}\u{2022}\u{2022}"

    private func field(_ type: String, value: String, renderer: String? = nil, web: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: "field_password", label: nil, value: value, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1,
                    web: web, renderer: renderer)
    }

    private func refusal(_ assert: String, _ expected: String, _ element: ElementInfo) -> String? {
        StepExecutor.maskedNegativeRefusal(assert: assert, expected: expected, actual: element.value, element: element)
    }

    func testNegativeValueAssertsOnAMaskOnlyInputAreRefused() {
        for type in ["textField", "textView"] {
            let element = field(type, value: dots)
            for assert in ["valueNotEquals", "valueContainsNot", "valueStartsWithNot"] {
                XCTAssertNotNil(refusal(assert, "Other", element), "\(type) \(assert)")
            }
            XCTAssertNil(HeldElementAssert.satisfied(assert: "valueNotEquals", expected: "Other", element: element),
                         "a grabbed element must not pass it either")
        }
    }

    func testFormsTheRuleMustNotCatch() {
        XCTAssertNil(refusal("valueNotEquals", "Other", field("textField", value: "ab\u{2022}")))
        XCTAssertNil(refusal("valueNotEquals", "Other", field("textField", value: "****")))
        XCTAssertNil(refusal("valueNotEquals", "\u{2022} item", field("textView", value: dots)))
        XCTAssertNil(refusal("valueNotEquals", dots, field("textField", value: dots)))
        XCTAssertNil(refusal("valueNotEquals", "", field("textField", value: dots)))
        XCTAssertNil(refusal("valueIsNotEmpty", "Other", field("textField", value: dots)))
        XCTAssertNil(refusal("valueNotEquals", "Other", field("staticText", value: dots)))
        XCTAssertNil(refusal("valueNotEquals", "Other", field("textField", value: dots, renderer: "view")))
        XCTAssertNil(refusal("valueNotEquals", "Other", field("textField", value: dots, web: true)))
        XCTAssertNil(StepExecutor.maskedNegativeRefusal(assert: "textNotEquals", expected: "Other", actual: "",
                                                       element: field("textField", value: dots)))
    }

    func testPositiveAssertsOnlyGainTheHint() {
        let element = field("textField", value: dots)
        XCTAssertEqual(HeldElementAssert.satisfied(assert: "valueEquals", expected: dots, element: element), true)
        XCTAssertFalse(StepExecutor.maskedValueHint(assert: "valueEquals", element: element).isEmpty)
        XCTAssertTrue(StepExecutor.maskedValueHint(assert: "valueEquals", element: field("textField", value: "abc")).isEmpty)
        XCTAssertFalse(TypeReadback.isMaskedInput(element))
    }
}
