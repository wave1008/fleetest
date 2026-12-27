// 焦点のある複数行の欄の消し残りで、ランナーがカーソルを文書の末尾へ送ることをソース走査で固定する
// (右端・縦の中央を押すだけでは中ほどの行の行末にしか寄らない)。ブリッジはデバイスでしか動かない。

import XCTest

final class ClearResidualCursorWiringTests: XCTestCase {

    private func source() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"),
                          encoding: .utf8)
    }

    private func slice(_ text: String, from: String, to: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: from), from)
        let end = try XCTUnwrap(text.range(of: to, range: start.upperBound..<text.endIndex), to)
        return String(text[start.lowerBound..<end.lowerBound])
    }

    /// 送るかは共有の規則(`CursorKeyPolicy`)だけで決め、右端を押した後・消す前に送る(押すとカーソルがその行へ戻る)
    func testResidualKeyIsSentByThePolicyAfterTappingTheFieldEnd() throws {
        let clear = try slice(try source(), from: "private func clearFocusedInput(", to: "private func awaitFocusOnTappedField(")
        XCTAssertEqual(clear.components(separatedBy: "moveCursorToEndOfResidual(").count - 1, 1)
        let tap = try XCTUnwrap(clear.range(of: "tapFieldEndIfHittable(app, focused)"))
        let present = try XCTUnwrap(clear.range(of: "try Self.requirePresent(focused)", range: tap.upperBound..<clear.endIndex),
                                    "押した後に欄が在るかを確かめずに型を読む")
        let gate = try XCTUnwrap(clear.range(of: "if CursorKeyPolicy.sendsOnResidual("))
        let move = try XCTUnwrap(clear.range(of: "moveCursorToEndOfResidual(app)"))
        let deletes = try XCTUnwrap(clear.range(of: "Self.typeDeletes(app, count: text.count"))
        XCTAssertLessThan(present.lowerBound, gate.lowerBound)
        XCTAssertLessThan(gate.lowerBound, move.lowerBound)
        XCTAssertLessThan(move.lowerBound, deletes.lowerBound)
        XCTAssertTrue(clear.contains("left: text, before: [firstText ?? \"\","), "包みの ref・ref なしは控えに値が無い")
        XCTAssertTrue(clear.contains("if firstText == nil { firstText = text }"))
    }

    /// iPad では焦点を取り戻した直後の1回を見送り、見送ったことを規則へ渡す(渡さないと先頭にカーソルのある欄が消せない)
    func testPadDefersTheRefocusKeyInClear() throws {
        let clear = try slice(try source(), from: "private func clearFocusedInput(", to: "private func awaitFocusOnTappedField(")
        XCTAssertTrue(clear.contains("""
                        if Self.cursorKeySwitchesKeyboard {
                            refocusKeyDeferred = refElements[ref].map(TypeReadback.needsCursorAtEndAfterRefocus) ?? false
                            // キーは見送っても焦点の待ちは同じだけ払う(Flutter 等は遅れて立ち、下の待ちだけでは短い)
                            if refocusKeyDeferred { _ = try? Self.requireKeyboardFocus(app) }
                        } else {
                            moveCursorToEndAfterRefocus(app, ref: ref)
                        }
        """))
        XCTAssertTrue(clear.contains("refocusKeyDeferred: refocusKeyDeferred"))
        // 規則の引数を定数にすると、規則のテストは緑のまま iPad で早く送る・複数行の欄へ送らない
        XCTAssertTrue(clear.contains("round: rounds, keySwitchesKeyboard: Self.cursorKeySwitchesKeyboard,"))
        XCTAssertTrue(clear.contains("isTextView: focused.elementType == .textView,"))
        XCTAssertTrue(clear.contains("alreadySent: residualKeySent,"))
        XCTAssertTrue(clear.contains("residualKeySent = moveCursorToEndOfResidual(app)"))
        XCTAssertTrue(try source().contains(
            "static var cursorKeySwitchesKeyboard: Bool { UIDevice.current.userInterfaceIdiom == .pad }"))
    }

    /// 焦点が無いまま送らない(ランナーごと落ちる)
    func testTheKeyNeedsKeyboardFocus() throws {
        let move = try slice(try source(), from: "private func moveCursorToEndOfResidual(",
                             to: "private func moveCursorToEndAfterRefocus(")
        let gate = try XCTUnwrap(move.range(of: "guard (try? Self.requireKeyboardFocus(app)) != nil else { return false }"))
        let key = try XCTUnwrap(move.range(of: "Self.sendCursorToDocumentEnd(app)"))
        XCTAssertLessThan(gate.lowerBound, key.lowerBound)
    }

    /// キーを送っても減らなかった周は、編集メニューが出ない間を空けて最後の行を押してから消す(アプリがキーの受け口を登録しない起動がある)
    func testAStagnantRoundAfterTheKeyTapsTheLastLine() throws {
        let clear = try slice(try source(), from: "private func clearFocusedInput(", to: "private func awaitFocusOnTappedField(")
        let gate = try XCTUnwrap(clear.range(of: "} else if residualKeySent, stagnantRounds > 0 {"))
        let gap = try XCTUnwrap(clear.range(of: "Thread.sleep(forTimeInterval: Self.editMenuRetapGapSeconds)", range: gate.upperBound..<clear.endIndex))
        let tap = try XCTUnwrap(clear.range(of: "try tapLastLine(app, focused)", range: gap.upperBound..<clear.endIndex))
        XCTAssertLessThan(tap.lowerBound, try XCTUnwrap(clear.range(of: "Self.typeDeletes(app, count: text.count")).lowerBound)
    }
}
