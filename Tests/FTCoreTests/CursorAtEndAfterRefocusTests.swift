// 叩いて焦点を取り戻した複数行の欄で、カーソルを末尾へ送ってから打つ・消す(mxa F9)。
// 実測 2026-11-01 E2E-CMP(XCUITest): `type(欄,"L3"); type(別の欄,"p"); type(欄,"x")` が `xL3`(読み返しは文字の集合しか
// 見ないので通る)・clearInput は先頭への delete が空振り。Cmd+↓ を送ると `L3x`。

import XCTest
@testable import FTCore

final class CursorAtEndAfterRefocusTests: XCTestCase {

    private func field(type: String, value: String?) -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: "field_multiline", label: nil, value: value, placeholder: nil,
                    enabled: true, frame: FTRect(x: 16, y: 458, width: 370, height: 40), depth: 1)
    }

    func testMultilineFieldWithAValueNeedsTheCursorAtTheEnd() {
        XCTAssertTrue(TypeReadback.needsCursorAtEndAfterRefocus(field(type: "textView", value: "L3")))
    }

    /// Flutter iOS の複数行は textField で来る。値(消し残り)の改行で見分ける
    func testATextFieldHoldingALineBreakIsMultiline() {
        XCTAssertTrue(TypeReadback.needsCursorAtEndAfterRefocus(field(type: "textField", value: "\n三行目")))
        XCTAssertFalse(TypeReadback.needsCursorAtEndAfterRefocus(field(type: "secureTextField", value: "a\nb")))
        XCTAssertTrue(TypeReadback.holdsLineBreak(["三行目", "一行目\n三行目"]))
        XCTAssertFalse(TypeReadback.holdsLineBreak(["三行目", ""]))
        // 折り返しただけの長文(改行なし)は、残りが元の値の末尾かで見る
        XCTAssertTrue(TypeReadback.leftAfterCursor(["word24 word25", "", "word01 word24 word25"]))
        XCTAssertFalse(TypeReadback.leftAfterCursor(["word01", "word01"]), "1文字も減っていない")
        XCTAssertFalse(TypeReadback.leftAfterCursor(["word01", "word01 word02"]), "先頭側が残った")
        XCTAssertFalse(TypeReadback.leftAfterCursor(["", "word01"]))
    }

    /// 空の欄は先頭 = 末尾。1行の欄は叩いた位置で末尾に着く形なので送らない
    func testEmptyMultilineAndSingleLineFieldsAreLeftAlone() {
        XCTAssertFalse(TypeReadback.needsCursorAtEndAfterRefocus(field(type: "textView", value: nil)))
        XCTAssertFalse(TypeReadback.needsCursorAtEndAfterRefocus(field(type: "textView", value: "")))
        XCTAssertFalse(TypeReadback.needsCursorAtEndAfterRefocus(field(type: "textField", value: "L3")))
        XCTAssertFalse(TypeReadback.needsCursorAtEndAfterRefocus(field(type: "secureTextField", value: "••")))
    }

    /// ランナーが type と clear の両方で、焦点が立つまで待った後にだけ送る
    func testRunnerSendsTheKeyInBothTypeAndClearAfterFocus() throws {
        var url = URL(fileURLWithPath: #filePath)
        while !FileManager.default.fileExists(atPath: url.appendingPathComponent("Package.swift").path) {
            url.deleteLastPathComponent()
        }
        let source = try String(contentsOf: url.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"),
                                encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "moveCursorToEndAfterRefocus(app, ref: ref)").count - 1, 2,
                       "type と clear の両方の叩いた直後で呼ぶこと")
        XCTAssertEqual(source.components(separatedBy: "Self.sendCursorToDocumentEnd(app)").count - 1, 3)
        XCTAssertTrue(source.contains("(try? Self.requireKeyboardFocus(app)) != nil"), "焦点が無いまま送るとランナーごと落ちる")
        XCTAssertTrue(source.contains("TypeReadback.needsCursorAtEndAfterRefocus(element)"))
    }

    /// 1回だけでは、起動し直したアプリの受け口の登録に間に合わず SpringBoard へ渡って失われる
    func testTheKeyIsAlwaysSentTwice() throws {
        let source = try runnerSource()
        XCTAssertTrue(source.contains("for _ in 0..<2 { app.typeKey(.downArrow, modifierFlags: .command) }"))
        XCTAssertEqual(source.components(separatedBy: "app.typeKey(").count - 1, 1, "2回送る関数を通さずに送っている")
    }

    func testTextInsertedIntoAnEarlierLineIsReported() {
        func landed(_ prior: String, _ typed: String, _ actual: String) -> Bool {
            TypeReadback.landedBeforeEnd(prior: prior, typed: typed, actual: actual, headIsRetyped: true)
        }
        XCTAssertTrue(landed("a\nb\nc", "x", "a\nbx\nc"))
        XCTAssertTrue(landed("a\nb\nc", "x", "ax\nb\nc"))
        XCTAssertTrue(landed("a\nb\nc", "x\ny", "a\nbx\ny\nc"), "改行を含む本文")
        XCTAssertTrue(landed("ab\nc", "a", "aba\nc"), "本文が前の値の先頭と同じ")
        // 値が XCTest の上限(512 単位)で切れる長さ。打つ前から切れている・打って切れる の両方
        let long = "a\nb" + String(repeating: "k", count: 600)
        XCTAssertTrue(landed(String(long.prefix(512)), "x", String(("ax" + long.dropFirst()).prefix(512))))
        XCTAssertTrue(landed(String(long.prefix(511)), "xy", String(("axy" + long.dropFirst()).prefix(512))))
    }

    func testOtherShapesAreNotReportedAsMidway() {
        func landed(_ prior: String, _ typed: String, _ actual: String) -> Bool {
            TypeReadback.landedBeforeEnd(prior: prior, typed: typed, actual: actual, headIsRetyped: true)
        }
        XCTAssertFalse(landed("a\nb\nc", "x", "a\nb\ncx"), "末尾へ入った")
        XCTAssertFalse(landed("x\n\n", "\n", "x\n\n\n"), "末尾と見分けられない位置")
        XCTAssertFalse(landed("100円", "5", "1005円"), "単位を後ろに付け直す欄")
        XCTAssertFalse(landed("a\n100円", "5", "a\n1005円"), "最後の行の中は欄の加工と見分けられない")
        XCTAssertFalse(landed("a\nb", "x", "xa\nb"), "先頭へ入った形は plan の打ち直しが持つ")
        XCTAssertFalse(landed("a\nb\nc", "x", "a\nBx\nc"), "前の値も変わっている")
        XCTAssertFalse(landed("a\nb\nc", "xy", "a\nbx\nc"), "本文が欠けている")
        XCTAssertFalse(landed("1\n2\n3", "1", "11\n2\n3"), "先頭とも読める = plan の打ち直し")
        XCTAssertFalse(landed("abc\n", "x", "abcx\n"), "見えない末尾の改行を値に含める欄")
        let long = String(("a\nb" + String(repeating: "k", count: 600)).prefix(512))
        XCTAssertFalse(landed(long, "x", long), "切れた値の末尾へ入った")
        XCTAssertFalse(landed("", "x", "x"))
        XCTAssertFalse(landed("a\nb", "", "a\nb"))
    }

    /// 先頭へ入った形は、`plan` が打ち直せる1行の本文でだけ見逃す。切れた値は `plan` が先頭と読めない
    func testTextInsertedAtTheHeadIsReportedUnlessItIsRetyped() {
        func landed(_ prior: String, _ typed: String, _ actual: String, retyped: Bool) -> Bool {
            TypeReadback.landedBeforeEnd(prior: prior, typed: typed, actual: actual, headIsRetyped: retyped)
        }
        XCTAssertTrue(landed("a\nb", "x\ny", "x\nya\nb", retyped: false))
        XCTAssertFalse(landed("a\nb", "x", "xa\nb", retyped: true))
        XCTAssertFalse(landed("\n", "a\nb", "a\nb\n", retyped: false), "改行だけの値は末尾へ入っても同じ形")
        XCTAssertFalse(landed("a\nb", "a\nb", "a\nba\nb", retyped: false), "前の値と同じ本文が末尾へ入った")
        let long = String(("a\nb" + String(repeating: "k", count: 600)).prefix(512))
        XCTAssertTrue(landed(long, "x", String(("x" + long).prefix(512)), retyped: true))
        // ちょうど 512 単位で全部読めている値は切れていない = plan が打ち直せる
        XCTAssertFalse(landed(String(long.prefix(511)), "x", "x" + long.prefix(511), retyped: true))
        // 切れた値の末尾へ入った(本文が値の繰り返し)。切らずに比べると先頭・途中と読む
        let repeated = String(repeating: "1\n", count: 256)
        XCTAssertFalse(landed(repeated, "1\n1\n", repeated, retyped: false))
        XCTAssertFalse(landed("a\nb\n", "a\nb", "a\nba\nb\n", retyped: false), "見えない末尾の改行の前 = 本当の末尾")
        XCTAssertFalse(landed("b\nb\n", "\nb", "b\nb\nb\n", retyped: false))
    }

    /// カーソルを末尾へ送った回だけ見る(書き手が途中へ打つ操作を落とさない)。1行の本文は手当ての前、改行を含む本文は打った後
    func testRunnerChecksThePositionOnlyAfterMovingTheCursor() throws {
        let source = try runnerSource()
        XCTAssertTrue(source.contains("cursorSentToEnd = moveCursorToEndAfterRefocus(app, ref: ref)"))
        XCTAssertEqual(source.components(separatedBy: "cursorSentToEnd: cursorSentToEnd, tapped: tapped != nil)").count - 1, 2)
        XCTAssertTrue(source.contains("if cursorSentToEnd, main.contains(\"\\n\"),"))
        let check = try XCTUnwrap(source.range(of: "if cursorSentToEnd, retypes == 0,"))
        let act = try XCTUnwrap(source.range(of: "switch plan {"))
        XCTAssertLessThan(check.lowerBound, act.lowerBound)
        XCTAssertEqual(source.components(separatedBy: "{ throw Self.landedMidway }").count - 1, 2)
        func body(from: String, to: String) throws -> String {
            let start = try XCTUnwrap(source.range(of: from))
            let end = try XCTUnwrap(source.range(of: to, range: start.upperBound..<source.endIndex))
            return String(source[start.lowerBound..<end.lowerBound])
        }
        // 送ったのに false を返すと、検知が両方の経路で黙って無効になる
        XCTAssertTrue(try body(from: "private func moveCursorToEndAfterRefocus(", to: "\n    }\n")
            .hasSuffix("Self.sendCursorToDocumentEnd(app)\n        return true"))
        let multiline = try body(from: "if cursorSentToEnd, main.contains(", to: "// **文中の改行で")
        XCTAssertTrue(multiline.contains("headIsRetyped: false) { throw Self.landedMidway }"), "改行を含む本文は plan を通らない")
        let singleLine = try body(from: "if cursorSentToEnd, retypes == 0,", to: "let readbackTarget")
        XCTAssertTrue(singleLine.contains("headIsRetyped: true) { throw Self.landedMidway }"))
        XCTAssertTrue(source.contains("if actual == prior + req.text { return nil }"))
    }

    private func runnerSource() throws -> String {
        var url = URL(fileURLWithPath: #filePath)
        while !FileManager.default.fileExists(atPath: url.appendingPathComponent("Package.swift").path) {
            url.deleteLastPathComponent()
        }
        return try String(contentsOf: url.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"),
                          encoding: .utf8)
    }
}
