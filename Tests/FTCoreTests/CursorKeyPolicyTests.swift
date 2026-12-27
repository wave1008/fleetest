// 消去の途中でカーソルを末尾へ送るキーを送る条件。iPad では1回送るだけで以後の数字の欄が吹き出しになる(`KeypadPopover`)ので、
// 消し残りがカーソルより後ろにあると分かったときだけ送る。

import XCTest
@testable import FTCore

final class CursorKeyPolicyTests: XCTestCase {
    private func sends(_ round: Int, pad: Bool, textView: Bool = true, deferred: Bool = false, sent: Bool = false, left: String, before: [String]) -> Bool {
        CursorKeyPolicy.sendsOnResidual(round: round, keySwitchesKeyboard: pad, isTextView: textView, refocusKeyDeferred: deferred,
                                        alreadySent: sent, left: left, before: before)
    }

    func testPhoneSendsOnTheSecondRoundOfAMultilineField() {
        XCTAssertTrue(sends(2, pad: false, left: "x", before: ["x", ""]))
        XCTAssertTrue(sends(2, pad: false, textView: false, left: "a\nb", before: ["a\nb"]))
        XCTAssertTrue(sends(2, pad: false, textView: false, left: "word25", before: ["word01 word25"]))
        XCTAssertFalse(sends(2, pad: false, textView: false, left: "x", before: ["x"]), "1行の欄")
        for round in [1, 3] { XCTAssertFalse(sends(round, pad: false, left: "a\nb", before: ["a\nb"])) }
    }

    /// 欄の型はライブクエリ = 1周で消える欄で余分に払わない
    func testTheFieldTypeIsReadOnlyWhenItDecides() {
        var reads = 0
        func type() -> Bool { reads += 1; return true }
        for (round, pad) in [(1, false), (3, false), (1, true), (2, true), (3, true)] {
            _ = CursorKeyPolicy.sendsOnResidual(round: round, keySwitchesKeyboard: pad, isTextView: type(), refocusKeyDeferred: false,
                                                alreadySent: false, left: "x", before: ["x"])
        }
        XCTAssertEqual(reads, 0)
        XCTAssertTrue(CursorKeyPolicy.sendsOnResidual(round: 2, keySwitchesKeyboard: false, isTextView: type(),
                                                      refocusKeyDeferred: false, alreadySent: false, left: "x", before: ["x"]))
        XCTAssertEqual(reads, 1)
    }

    func testPadWaitsForOneMoreRoundAndForAnyProgress() {
        XCTAssertFalse(sends(2, pad: true, left: "\nh8", before: ["a1\nh8"]), "右端を押した周の結果を見る前")
        XCTAssertTrue(sends(3, pad: true, left: "\nh8", before: ["a1\nh8"]))
        XCTAssertTrue(sends(4, pad: true, left: "\nh8", before: ["a1\nh8"]), "3周目に送れる形でなかった残りも、後の周で送る")
        XCTAssertFalse(sends(4, pad: true, sent: true, left: "\nh8", before: ["a1\nh8"]), "送るのは1回")
        XCTAssertTrue(sends(3, pad: true, left: "3", before: ["", "123"]), "木の値の末尾が残った")
    }

    /// Compose の検索欄は、空でも読み上げの文を値として返し、何度消しても1文字も減らない
    func testPadNeverSendsForAValueThatDoesNotShrink() {
        XCTAssertFalse(sends(3, pad: true, left: "検索候補は次のとおりです", before: ["検索候補は次のとおりです", ""]))
        XCTAssertFalse(sends(3, pad: true, left: "検索候補は次のとおりです", before: ["ap", "ap"]), "中身は消えて、読み上げの文に変わった")
        XCTAssertTrue(sends(3, pad: true, deferred: true, left: "L3", before: ["L3", "L3"]), "見送った1回がある")
    }

    /// キーが効かなかった周に押す最後の行の点。欄の見えている部分を押し、別のボタンの下なら押さない
    func testLastLineTapPointAvoidsTheKeyboardAndOtherControls() {
        func element(_ type: String, _ frame: FTRect) -> ElementInfo {
            ElementInfo(ref: 1, type: type, identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 1)
        }
        let field = FTRect(x: 20, y: 100, width: 300, height: 120)
        let input = element("textView", field), list = element("cell", FTRect(x: 0, y: 80, width: 400, height: 400))
        let point = CursorKeyPolicy.lastLineTapPoint(field: field, keyboard: FTRect(x: 0, y: 500, width: 400, height: 300), elements: [list, input])
        XCTAssertEqual(point?.x, 316)
        XCTAssertEqual(point?.y, 216)
        XCTAssertEqual(CursorKeyPolicy.lastLineTapPoint(field: field, keyboard: FTRect(x: 0, y: 200, width: 400, height: 300), elements: [input])?.y, 196)
        XCTAssertNil(CursorKeyPolicy.lastLineTapPoint(field: field, keyboard: FTRect(x: 0, y: 90, width: 400, height: 300), elements: [input]))
        let bar = element("button", FTRect(x: 200, y: 190, width: 200, height: 60))
        XCTAssertNil(CursorKeyPolicy.lastLineTapPoint(field: field, keyboard: nil, elements: [input, bar]))
    }

    /// 申告のキーボードの枠は予測変換の帯を含まない。中央・下の端が帯の裏なら、見えている部分を押す(実測の枠)
    func testTapPointsStayAboveTheSuggestionBar() {
        func chrome(_ id: String, _ frame: FTRect) -> ElementInfo {
            ElementInfo(ref: 1, type: "other", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 1)
        }
        let field = FTRect(x: 16, y: 494, width: 370, height: 88), keys = FTRect(x: 0, y: 583, width: 402, height: 233)
        let parts = [chrome("SystemInputAssistantView", FTRect(x: 0, y: 538, width: 402, height: 45)),
                     chrome("Toolbar", FTRect(x: 0, y: 60, width: 402, height: 44))]
        XCTAssertEqual(CursorKeyPolicy.lastLineTapPoint(field: field, keyboard: keys, elements: parts)?.y, 534)
        XCTAssertEqual(CursorKeyPolicy.rightEdgeTapPoint(field: field, keyboard: keys, elements: parts)?.y, 534)
        XCTAssertEqual(CursorKeyPolicy.rightEdgeTapPoint(field: field, keyboard: keys, elements: [])?.y, 538)
        XCTAssertNil(CursorKeyPolicy.rightEdgeTapPoint(field: FTRect(x: 16, y: 540, width: 370, height: 40), keyboard: keys, elements: parts))
        // 横向き(844x390)に縦の座標系のまま混ざる帯の枠(実測)で、見えている欄を裏と読まない
        let landscape = CursorKeyPolicy.rightEdgeTapPoint(
            field: FTRect(x: 75, y: 100, width: 600, height: 50), keyboard: FTRect(x: 75, y: 182, width: 694, height: 208),
            elements: [chrome("SystemInputAssistantView", FTRect(x: 164, y: 75, width: 44, height: 694))])
        XCTAssertEqual(landscape?.y, 125)
    }
}
