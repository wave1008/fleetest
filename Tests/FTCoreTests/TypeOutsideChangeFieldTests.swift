import XCTest
@testable import FTCore

/// 欄の外の変化が「別の入力欄が打った文字を含んで変わった」形かの判定(アプリの消費と読まない)
final class TypeOutsideChangeFieldTests: XCTestCase {
    private func el(_ ref: Int, _ type: String, _ id: String, value: String?, y: Double = 0) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 300, height: 40), depth: 1)
    }

    private let target = ElementInfo(ref: 9, type: "textView", identifier: "field_multiline", label: nil, value: nil,
                                     placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 100, width: 300, height: 80), depth: 1)

    func testAnotherInputFieldThatNowContainsTheTypedTextIsFound() throws {
        let before = [el(1, "textView", "field_single", value: "xy"), el(2, "staticText", "txt_echo_single", value: "single=xy"), target]
        let after = [el(1, "textView", "field_single", value: "xypq"), el(2, "staticText", "txt_echo_single", value: "single=xypq"), target]
        let other = TypeOutsideChange.otherFieldReceivingTypedText(typed: "pq", field: target, before: before, after: after)
        XCTAssertEqual(other?.identifier, "field_single")
        XCTAssertTrue(TypeOutsideChange.misdeliveryMessage(try XCTUnwrap(other)).contains("#field_single"))
        XCTAssertTrue(TypeOutsideChange.misdeliveryMessage(try XCTUnwrap(other)).contains("not re-sent"))
    }

    /// デバイスで観測した形(E2E-CMP・横向き): 入った先の欄は払いの後の木に居らず、その値を写す表示だけが「前 + 打った文字」に変わった
    func testEchoOfAFieldMissingFromTheTreeIsFound() throws {
        let before = [el(1, "textView", "field_single", value: "xy"), el(2, "staticText", "txt_echo_single", value: "single=xy"), target]
        let after = [el(2, "staticText", "txt_echo_single", value: "single=xypq"), target]
        let other = try XCTUnwrap(TypeOutsideChange.otherFieldReceivingTypedText(typed: "pq", field: target, before: before, after: after))
        XCTAssertEqual(other.identifier, "txt_echo_single")
        XCTAssertTrue(TypeOutsideChange.misdeliveryMessage(other).contains("an element showing another field's text"))
        // 反例: 前の文字が空・ちょうど末尾に足されたのでない・id が無い
        let emptyBefore = [el(2, "staticText", "e", value: ""), target]
        XCTAssertNil(TypeOutsideChange.otherFieldReceivingTypedText(typed: "pq", field: target, before: emptyBefore,
                                                                   after: [el(2, "staticText", "e", value: "pq"), target]))
        XCTAssertNil(TypeOutsideChange.otherFieldReceivingTypedText(typed: "pq", field: target, before: before,
                                                                   after: [el(2, "staticText", "txt_echo_single", value: "single=pqxy"), target]))
        let noID = ElementInfo(ref: 5, type: "staticText", identifier: nil, label: "single=xy", value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 0, width: 300, height: 40), depth: 1)
        var noIDAfter = noID; noIDAfter.label = "single=xypq"
        XCTAssertNil(TypeOutsideChange.otherFieldReceivingTypedText(typed: "pq", field: target, before: [noID, target], after: [noIDAfter, target]))
    }

    /// placeholder と同じ文字を打った回: 読み返しは「変わらない」と読むが、生の値が打った文字になっていれば入っている
    func testTypingThePlaceholderTextItselfLands() {
        func field(_ value: String?, placeholder: String? = "単一行") -> ElementInfo {
            ElementInfo(ref: 1, type: "textField", identifier: "field_single", label: nil, value: value, placeholder: placeholder,
                        enabled: true, frame: FTRect(x: 0, y: 0, width: 300, height: 40), depth: 1)
        }
        func landed(_ before: ElementInfo, _ after: ElementInfo) -> Bool {
            TypeOutsideChange.placeholderTextLanded(typed: "単一行", field: before, before: [before], after: [after])
        }
        XCTAssertTrue(landed(field(nil), field("単一行")))
        XCTAssertFalse(landed(field(nil), field(nil)), "値が出ない(届いていない)")
        XCTAssertFalse(landed(field("単一行"), field("単一行")), "空の欄の値に placeholder を出す木では言えない")
        XCTAssertFalse(landed(field(nil, placeholder: "名前"), field("単一行", placeholder: "名前")))
    }

    func testCounterExamplesStayAccepted() {
        let before = [el(1, "textView", "field_single", value: "xy"), el(2, "staticText", "e", value: "a"), target]
        // 別の欄は変わったが打った文字を含まない
        let unrelated = [el(1, "textView", "field_single", value: "xz"), el(2, "staticText", "e", value: "a"), target]
        XCTAssertNil(TypeOutsideChange.otherFieldReceivingTypedText(typed: "pq", field: target, before: before, after: unrelated))
        // 入力欄でない要素だけが打った文字を含んで変わった
        let echoOnly = [el(1, "textView", "field_single", value: "xy"), el(2, "staticText", "e", value: "pq"), target]
        XCTAssertNil(TypeOutsideChange.otherFieldReceivingTypedText(typed: "pq", field: target, before: before, after: echoOnly))
        // 新しく出た入力欄は比べない
        let appeared = before + [el(3, "textField", "new", value: "pq")]
        XCTAssertNil(TypeOutsideChange.otherFieldReceivingTypedText(typed: "pq", field: target, before: before, after: appeared))
        // 対象の欄自身の変化は数えない
        let own = [el(1, "textView", "field_single", value: "xy"), el(2, "staticText", "e", value: "a"),
                   ElementInfo(ref: 9, type: "textView", identifier: "field_multiline", label: nil, value: "pq", placeholder: nil,
                               enabled: true, frame: target.frame, depth: 1)]
        XCTAssertNil(TypeOutsideChange.otherFieldReceivingTypedText(typed: "pq", field: target, before: before, after: own))
    }
}
