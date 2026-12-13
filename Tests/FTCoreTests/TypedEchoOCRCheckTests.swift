// 読み返しの後の OCR 確認の対象を絞る門(費用が通常の入力に広がらない・OCR オフでは何もしない)

import XCTest
@testable import FTCore

final class TypedEchoOCRCheckTests: XCTestCase {
    private func field(_ id: String, type: String = "textField") -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: id, label: nil, value: "xyz", placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: 0, width: 300, height: 56), depth: 1)
    }

    private func check(framework: AppUIFramework? = .flutter, ocr: RegionTextGateMode = .on, replace: Bool = true,
                       text: String = "xyz", element: ElementInfo? = nil) -> Bool {
        TypedEchoOCRCheck.shouldCheck(framework: framework, ocrMode: ocr, replace: replace, text: text,
                                      element: element ?? field("field_number"), locator: nil)
    }

    /// Flutter の欄は id が外側の `other` に付き、入力欄は同じ枠の子にある(`type("#field_number", …)` の形)。
    /// 外側のままだと入力欄の型でないので確認が掛からない = 同じ枠の入力欄で判定する
    func testOuterOtherIsJudgedByTheInputInTheSameFrame() {
        let outer = field("field_number", type: "other")
        let inner = ElementInfo(ref: 2, type: "textField", identifier: nil, label: nil, value: "xyz", placeholder: "数量",
                                enabled: true, frame: outer.frame, depth: 2)
        let judged = TypedEchoOCRCheck.judgedElement(outer, in: [outer, inner])
        XCTAssertEqual(judged.ref, 2)
        XCTAssertTrue(check(element: judged))
        XCTAssertFalse(check(element: outer), "外側の other のままなら確認しない")
        XCTAssertEqual(TypedEchoOCRCheck.judgedElement(outer, in: [outer]).ref, 1, "同じ枠の入力欄が無ければ対象のまま")
    }

    func testChecksFlutterNumericNamedFieldWithOCROn() {
        XCTAssertTrue(check())
    }

    func testNameIsMatchedByWordNotSubstring() {
        for name in ["phoneNumber", "field_number", "Zip code", "user-age", "PIN"] {
            XCTAssertTrue(TypedEchoOCRCheck.hasNumericName(name), name)
        }
        for name in ["message", "homepage", "shipping_address", "hotel", "typingField"] {
            XCTAssertFalse(TypedEchoOCRCheck.hasNumericName(name), name)
        }
        XCTAssertTrue(TypedEchoOCRCheck.hasNumericName("電話番号"))
    }

    func testScopeIdOfTheWrittenSelectorCountsAsTheName() {
        let inner = ElementInfo(ref: 1, type: "textField", identifier: nil, label: nil, value: "xyz", placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 0, width: 300, height: 56), depth: 2)
        let scoped = FlowLocator(type: "textField", scope: [FlowLocator(id: "field_number")])
        XCTAssertTrue(TypedEchoOCRCheck.shouldCheck(framework: .flutter, ocrMode: .on, replace: true, text: "xyz",
                                                    element: inner, locator: scoped))
        XCTAssertFalse(TypedEchoOCRCheck.shouldCheck(framework: .flutter, ocrMode: .on, replace: true, text: "xyz",
                                                     element: inner, locator: nil))
    }

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: elements, truncatedCount: 0, safeAreaTop: .unknown)
    }

    private func input(value: String, focused: Bool?, y: Double) -> ElementInfo {
        ElementInfo(ref: 1, type: "textField", identifier: "f", label: nil, value: value, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: y, width: 300, height: 56), depth: 1, focused: focused)
    }

    /// 打った後の木の、焦点のある欄で value が打った文字列のものの枠を使う(打つ前の位置ではない)
    func testTheCropFrameComesFromTheFocusedFieldAfterTyping() {
        let moved = input(value: "xyz", focused: true, y: 300)
        let frame = TypedEchoOCRCheck.typedFieldFrame(
            in: snapshot([input(value: "xyz", focused: false, y: 10), moved]), text: "xyz")
        XCTAssertEqual(frame?.y, 300)
    }

    /// 見つからなければ nil(確認をしない)
    func testNoFocusedFieldWithTheTypedValueMeansNoCheck() {
        XCTAssertNil(TypedEchoOCRCheck.typedFieldFrame(in: snapshot([input(value: "xyz", focused: false, y: 10)]), text: "xyz"))
        XCTAssertNil(TypedEchoOCRCheck.typedFieldFrame(in: snapshot([input(value: "abc", focused: true, y: 10)]), text: "xyz"))
        XCTAssertNil(TypedEchoOCRCheck.typedFieldFrame(in: snapshot([input(value: "xyz", focused: nil, y: 10)]), text: "xyz"))
    }

    func testTheTypePathCallsTheCheck() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+Actions.swift"), encoding: .utf8)
        // 打鍵の成功経路は2つ(typeDriver 経由と主経路)。どちらからも確認を呼ぶ
        // 門(shouldCheck / shouldJudgeNothingDrawn)は typedTextDrawnFailure の中。呼び口は2つで、どちらも失敗を返す
        XCTAssertEqual(source.components(separatedBy: "typedTextDrawnFailure(driver:").count - 1, 2)
        XCTAssertEqual(source.components(separatedBy: "return StepOutcome(status: .failed(failure))").count - 1 >= 2, true)
        let wrapper = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+TypedEchoOCR.swift"), encoding: .utf8)
        XCTAssertTrue(wrapper.contains("TypedEchoOCRCheck.shouldCheck(") && wrapper.contains("TypedEchoOCRCheck.shouldJudgeNothingDrawn("))
    }

    func testNeverRunsWhenOCRIsOffOrMeasure() {
        XCTAssertFalse(check(ocr: .off))
        XCTAssertFalse(check(ocr: .measure))
    }

    func testSkipsOtherFrameworksUnknownAndNonReplace() {
        XCTAssertFalse(check(framework: .compose))
        XCTAssertFalse(check(framework: nil))
        XCTAssertFalse(check(replace: false))
    }

    func testSkipsOrdinaryFieldsAndDigitOnlyText() {
        XCTAssertFalse(check(element: field("field_first")), "名前が数字系でない通常の入力に OCR を広げない")
        XCTAssertFalse(check(text: "12345"))
        XCTAssertFalse(check(element: field("field_number", type: "secureTextField")))
        XCTAssertFalse(check(element: field("field_number", type: "button")))
    }

    // MARK: - DR-315: Android の Flutter で1文字も描かれていなければ赤

    func testJudgeNothingDrawnGate() {
        let input = field("field_number")
        func gate(_ framework: AppUIFramework? = .flutter, android: Bool = true, text: String = "abc",
                  element: ElementInfo? = nil) -> Bool {
            TypedEchoOCRCheck.shouldJudgeNothingDrawn(framework: framework, isAndroid: android, text: text, element: element ?? input)
        }
        XCTAssertTrue(gate())
        XCTAssertFalse(gate(android: false), "iOS の Flutter は対象外")
        XCTAssertFalse(gate(.compose))
        XCTAssertFalse(gate(nil))
        XCTAssertFalse(gate(text: ""))
        XCTAssertFalse(gate(text: "a\nb"), "改行は送信が走る")
        XCTAssertFalse(gate(text: "   "))
        XCTAssertFalse(gate(element: field("pw", type: "secureTextField")))
        XCTAssertFalse(gate(element: field("box", type: "other")), "入力欄でなければ判定しない")
        XCTAssertFalse(gate(text: "a"), "1文字は OCR の取りこぼしと区別できない")
        XCTAssertFalse(gate(text: "🙂🙂"), "OCR の読めない文字")
        XCTAssertFalse(gate(text: "ab★"), "読めない文字を含む")
        XCTAssertTrue(gate(text: "ab"))
        XCTAssertTrue(gate(text: "東京 タワー"), "かな漢字・空白は読める")
    }

    func testNothingDrawnNeedsReadLinesAndNoTypedCharacter() {
        XCTAssertTrue(TypedEchoOCRCheck.nothingDrawn(typed: "abc", fieldValue: "abc", lines: ["数量"]), "placeholder だけ描かれている")
        XCTAssertFalse(TypedEchoOCRCheck.nothingDrawn(typed: "abc", fieldValue: "abc", lines: []), "何も読めない = 判定しない")
        XCTAssertFalse(TypedEchoOCRCheck.nothingDrawn(typed: "1a2b", fieldValue: "1a2b", lines: ["12"]), "一部でも描かれていれば赤にしない")
        XCTAssertFalse(TypedEchoOCRCheck.nothingDrawn(typed: "ABC", fieldValue: "ABC", lines: ["xbx"]), "大文字小文字は畳む")
        XCTAssertFalse(TypedEchoOCRCheck.nothingDrawn(typed: "", fieldValue: "", lines: ["x"]))
    }

    func testTypedFieldFrameAcceptsTheAppendedFullValue() {
        let snap = snapshot([input(value: "12ab", focused: true, y: 10)])
        XCTAssertNotNil(TypedEchoOCRCheck.typedFieldFrame(in: snap, text: "ab", value: "12ab"))
        XCTAssertNil(TypedEchoOCRCheck.typedFieldFrame(in: snap, text: "ab"))
    }

    /// 実測(E2EX-Flutter の検索バー・Android): 欄の `ap` を OCR がキリル文字の `ар`(U+0430・U+0440)と読んだ。畳めば描かれている
    func testCyrillicLookalikesOfTheTypedTextCountAsDrawn() {
        XCTAssertFalse(TypedEchoOCRCheck.nothingDrawn(typed: "ap", fieldValue: "ap", lines: ["\u{0430}\u{0440}"]))
        XCTAssertTrue(TypedEchoOCRCheck.readableAfterFoldingHomoglyphs(expected: "ap", lines: ["\u{0430}\u{0440}"]))
        // 期待が ASCII でなければ畳まない(ロシア語の期待を壊さない)
        XCTAssertFalse(TypedEchoOCRCheck.readableAfterFoldingHomoglyphs(expected: "\u{0430}\u{0440}x", lines: ["ap"]))
        XCTAssertFalse(TypedEchoOCRCheck.readableAfterFoldingHomoglyphs(expected: "ap", lines: []))
        // 前の値が漢字の欄(追記)は畳む = `ap` の読み違いを誤った赤にしない
        XCTAssertFalse(TypedEchoOCRCheck.nothingDrawn(typed: "ap", fieldValue: "東京ap", lines: ["東京\u{0430}\u{0440}"]))
        XCTAssertTrue(TypedEchoOCRCheck.readableAfterFoldingHomoglyphs(expected: "東京ap", lines: ["東京\u{0430}\u{0440}"]))
        // 前の値がキリル文字の欄(追記)は畳まない = 前の値の本物のキリル文字を打った英字と数えない
        XCTAssertTrue(TypedEchoOCRCheck.nothingDrawn(typed: "ap", fieldValue: "\u{0430}\u{0440}ap", lines: ["\u{0430}\u{0440}"]))
        // 畳んでも打った文字が1つも無ければ、これまでどおり描かれていない
        XCTAssertTrue(TypedEchoOCRCheck.nothingDrawn(typed: "ap", fieldValue: "ap", lines: ["\u{0445}\u{0443}"]))
    }
}
