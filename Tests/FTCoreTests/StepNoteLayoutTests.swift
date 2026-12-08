import XCTest
@testable import FTCore

/// DR-283: 成功のステップの注記は note 欄で運ぶ。人が読む形は行の下の子の行・MCP の形は説明の後の括弧
final class StepNoteLayoutTests: XCTestCase {
    func testHumanFormPutsTheNoteOnAChildLineDeeperThanTheStep() {
        let lines = StepLogLayout.lines(indent: "    ", section: "action", command: "tap", startsSection: false, depth: 1,
                                        text: "押す", note: "fell back to XCUITest", status: "passed", detail: nil)
        XCTAssertEqual(lines, ["        押す", "          ⚠️ fell back to XCUITest"])
        XCTAssertGreaterThan(lines[1].prefix(while: { $0 == " " }).count, lines[0].prefix(while: { $0 == " " }).count)
    }

    func testHumanFormPutsTheNoteAfterTheFailureReason() {
        let lines = StepLogLayout.lines(indent: "  ", section: nil, command: "tap", startsSection: false, depth: 0,
                                        text: "tap", note: "n", status: "failed", detail: "boom")
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[1].hasSuffix("boom"))
        XCTAssertTrue(lines[2].hasSuffix("⚠️ n"))
    }

    /// 失敗の理由の対処の行(改行の後ろ)も1行目と同じ字下げで出る(行頭へ戻らない)。番号つきの形も同じ
    func testEveryLineOfAMultiLineFailureReasonKeepsTheIndent() {
        let lines = StepLogLayout.lines(indent: "  ", section: "action", command: "tap", startsSection: false, depth: 1,
                                        text: "tap", note: nil, status: "failed", detail: "fact\nremedy")
        XCTAssertEqual(lines, ["      tap ❌", "         fact", "         remedy"])
        XCTAssertEqual(StepLogLayout.commandLines(indent: " ", index: 2, section: nil, text: "tap", note: nil,
                                                  status: "failed", detail: "fact\nremedy"),
                       [" ❌ 2. tap", "    fact", "    remedy"])
    }

    /// 不成立の ifCanSelect は印も `(skipped: …)` も付けない(行が `→ false` で結果を言う = DR-284)。打ち切りで飛んだ ifCanSelect・他のスキップは ⚠️ のまま
    func testUnmetIfCanSelectHasNoSkipMarkButOtherSkipsDo() {
        XCTAssertEqual(StepLogLayout.lines(indent: "", section: "action", command: "ifCanSelect", startsSection: false, depth: 0,
                                           text: "あれば押す → false", note: nil, status: "skipped",
                                           detail: StepLogLayout.unmetBranchReason), ["  あれば押す → false"])
        XCTAssertEqual(StepLogLayout.lines(indent: "", section: nil, command: "ifCanSelect", startsSection: false, depth: 0,
                                           text: "あれば押す → false", note: nil, status: "skipped",
                                           detail: StepLogLayout.unmetBranchReason),
                       ["あれば押す → false (skipped: condition not met) ⚠️"], "節の外は印と理由を残す")
        XCTAssertEqual(StepLogLayout.lines(indent: "", section: "action", command: "ifCanSelect", startsSection: false, depth: 0,
                                           text: "x", note: nil, status: "skipped", detail: "scenario aborted"),
                       ["  x (skipped: scenario aborted) ⚠️"])
        XCTAssertEqual(StepLogLayout.lines(indent: "", section: "action", command: "select", startsSection: false, depth: 0,
                                           text: "x", note: nil, status: "skipped", detail: StepLogLayout.unmetBranchReason),
                       ["  x (skipped: condition not met) ⚠️"])
        // procedure の中の不成立(行は procedure の名前 = `→ false` で結果を言わない)は ⚠️ のまま
        XCTAssertEqual(StepLogLayout.lines(indent: "", section: "action", command: "ifCanSelect", startsSection: false, depth: 0,
                                           text: "ログイン", note: nil, status: "skipped", detail: StepLogLayout.unmetBranchReason),
                       ["  ログイン (skipped: condition not met) ⚠️"])
        // condition / action / expectation の外(節の無いステップ・フック)の ifCanSelect は `→ false` を付けないので ⚠️ のまま(DR-284)
        for section in [nil, "beforeAll"] as [String?] {
            XCTAssertEqual(StepLogLayout.lines(indent: "", section: section, command: "ifCanSelect", startsSection: false, depth: 0,
                                               text: "あれば押す", note: nil, status: "skipped", detail: StepLogLayout.unmetBranchReason),
                           [(section == nil ? "" : "  ") + "あれば押す (skipped: condition not met) ⚠️"], "\(section ?? "nil")")
        }
    }

    /// 節の外(section nil = 見出しの無い行)は節の見出しと同じ段に出す。1段深いと直前の節の行に見える(DR-296)
    func testRowsOutsideSectionsSitAtTheHeadingLevel() {
        XCTAssertEqual(StepLogLayout.lines(indent: "  ", section: nil, command: "tap", startsSection: false, depth: 0,
                                           text: "tap \"#a\"", note: "n", status: "failed", detail: "boom"),
                       ["  tap \"#a\" ❌", "     boom", "    ⚠️ n"])
        XCTAssertEqual(StepLogLayout.lines(indent: "  ", section: "action", command: "tap", startsSection: true, depth: 0,
                                           text: "tap \"#a\"", note: nil, status: "failed", detail: "boom"),
                       ["  action", "    tap \"#a\" ❌", "       boom"])
    }

    func testNoNoteAddsNoLine() {
        XCTAssertEqual(StepLogLayout.lines(indent: "", section: nil, command: nil, startsSection: false, depth: 0,
                                           text: "t", note: nil, status: "passed", detail: nil), ["t"])
    }

    func testCommandFormKeepsTheParenthesisOnOneLine() {
        XCTAssertEqual(StepLogLayout.commandLines(indent: "", index: 3, section: "action", text: "tap", note: "settled late",
                                                  status: "passed", detail: nil),
                       ["✅ 3. [action] tap(settled late)"])
        XCTAssertEqual(StepLogLayout.commandLines(indent: "", index: 3, section: nil, text: "tap", note: nil,
                                                  status: "passed", detail: nil), ["✅ 3. tap"])
    }
}
