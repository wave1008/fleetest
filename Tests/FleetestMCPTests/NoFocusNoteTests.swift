// ref なしの入力で「焦点のある要素が木に無い」ときの文言と、replace の末尾改行の扱いの固定。

import XCTest
import FTCore
@testable import fleetest_mcp

final class NoFocusNoteTests: XCTestCase {

    private func tree(keyboard: Bool, elements: [ElementInfo]) -> SnapshotResponse {
        var s = SnapshotResponse(sessionBundleID: "x", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                 elements: elements, truncatedCount: 0)
        s.keyboardShown = keyboard
        return s
    }

    private func button() -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: "b", label: "B", value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 1)
    }

    /// キーボードが出ている・木が空のときは「どこにも行っていないかも」と言わない
    func testNoGoneNowhereWarningWhileKeyboardUpOrTreeEmpty() {
        for s in [tree(keyboard: true, elements: [button()]), tree(keyboard: false, elements: [])] {
            let note = MCPServer.noFocusNote(s, typedNewline: false)
            XCTAssertFalse(note.contains("gone nowhere"), note)
            XCTAssertTrue(note.contains("could not be confirmed"), note)
        }
    }

    /// キーボードも出ていない木では従来の警告のまま
    func testWarnsWhenKeyboardIsNotShown() {
        XCTAssertTrue(MCPServer.noFocusNote(tree(keyboard: false, elements: [button()]), typedNewline: false).contains("gone nowhere"))
    }

    /// replace の末尾の改行(IME アクション)は期待値から除いて比べる
    func testReplaceWithTrailingNewlineDoesNotWarn() {
        var field = ElementInfo(ref: 2, type: "textField", identifier: "f", label: nil, value: "ab", placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1)
        field.focused = true
        let note = MCPServer.replaceVerificationNote(target: nil, expected: "ab\n",
                                                     fresh: tree(keyboard: false, elements: [field]))
        XCTAssertEqual(note, " (replaced the field's prior content)", note)
    }

    /// **改行で終わる入力の後に焦点が無いのは正常**(確定・移動で焦点が外れる)ので「どこにも行っていない」と言わない。
    /// 実測(Apple マップ): 「新宿駅\n」で検索できていたのに警告していた。シナリオ側は改行入りの入力で焦点を確かめない
    func testNewlineInputDoesNotWarnThatTheTextWentNowhere() async {
        let typed = await MCPServer.typedIntoNote(driver: FakeDriver(), expected: "新宿駅\n",
                                                  snapshot: tree(keyboard: false, elements: [button()]))
        XCTAssertFalse(typed.contains("gone nowhere"), typed)
        XCTAssertTrue(typed.contains("ended a line"), typed)
        // 改行の無い入力は従来どおり警告する
        let plain = await MCPServer.typedIntoNote(driver: FakeDriver(), expected: "新宿駅",
                                                  snapshot: tree(keyboard: false, elements: [button()]))
        XCTAssertTrue(plain.contains("gone nowhere"), plain)
    }

    /// 置き換え(replace)の経路も同じく、改行で終わる入力の後に焦点が無くても「どこにも行っていない」と言わない
    func testNewlineReplaceDoesNotWarnThatTheTextWentNowhere() {
        let replaced = MCPServer.replaceVerificationNote(target: nil, expected: "新宿駅\n",
                                                         fresh: tree(keyboard: false, elements: [button()]))
        XCTAssertFalse(replaced.contains("gone nowhere"), replaced)
        XCTAssertTrue(replaced.contains("ended a line"), replaced)
    }
}
