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

    /// 送るのは消し残りのある2周目だけ・右端を押した後(押すとカーソルがその行へ戻る)
    func testResidualRoundSendsTheCursorToTheEndAfterTappingTheFieldEnd() throws {
        let clear = try slice(try source(), from: "private func clearFocusedInput(", to: "private func awaitFocusOnTappedField(")
        XCTAssertEqual(clear.components(separatedBy: "moveCursorToEndOfResidual(").count - 1, 1,
                       "消し残りの周回の外でも送ると、空にできる欄の順序と所要が変わる")
        let round = try slice(clear, from: "if rounds == 2 {", to: "Self.typeDeletes(app, count: text.count")
        let tap = try XCTUnwrap(round.range(of: "tapFieldEndIfHittable(app, focused)"))
        let present = try XCTUnwrap(round.range(of: "try Self.requirePresent(focused)", range: tap.upperBound..<round.endIndex),
                                    "押した後に欄が在るかを確かめずに型を読む")
        let move = try XCTUnwrap(round.range(of: "moveCursorToEndOfResidual(app, focused,"))
        XCTAssertLessThan(present.lowerBound, move.lowerBound)
        XCTAssertTrue(round.contains("values: [text, firstText ?? \"\","), "包みの ref・ref なしは控えに値が無い")
        XCTAssertTrue(clear.contains("if firstText == nil { firstText = text }"))
    }

    /// 単一行の欄には送らない・焦点が無いまま送らない(ランナーごと落ちる)
    func testOnlyAFocusedMultilineFieldGetsTheKey() throws {
        let move = try slice(try source(), from: "private func moveCursorToEndOfResidual(",
                             to: "private func moveCursorToEndAfterRefocus(")
        let gate = try XCTUnwrap(move.range(
            of: "guard field.elementType == .textView || TypeReadback.holdsLineBreak(values)\n"
                + "                || TypeReadback.leftAfterCursor(values),\n"
                + "              (try? Self.requireKeyboardFocus(app)) != nil else { return }"))
        let key = try XCTUnwrap(move.range(of: "app.typeKey(.downArrow, modifierFlags: .command)"))
        XCTAssertLessThan(gate.lowerBound, key.lowerBound)
    }
}
