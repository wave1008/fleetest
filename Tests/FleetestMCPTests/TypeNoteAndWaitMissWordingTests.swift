// ft_type(ref なし)の読み返しの正規化と、waitFor が外れたときの案内の呼び手別の文言。
// ①typedIntoNote は expected にも値と同じゼロ幅文字の正規化をかける(replaceVerificationNote と同じ)
// ②waitMissHeadline は waitForChange を持たない呼び手(ft_batch)へ、無い引数を勧めない
// ③XCUITest ランナーの /type は文中に改行があれば読み返さず、その事実を注記で返す(Runner は swift test に入らないのでソース走査)

import XCTest
import FTCore
@testable import fleetest_mcp

final class TypeNoteAndWaitMissWordingTests: XCTestCase {

    private func focusedField(value: String) -> SnapshotResponse {
        var field = ElementInfo(ref: 1, type: "textField", identifier: "field_single", label: nil,
                                value: value, placeholder: nil, enabled: true,
                                frame: FTRect(x: 0, y: 0, width: 200, height: 40), depth: 1)
        field.focused = true
        return SnapshotResponse(sessionBundleID: "com.example.app",
                                screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                                elements: [field], truncatedCount: 0)
    }

    func testZeroWidthCharactersInTheTypedTextDoNotRaiseALandedWarning() async {
        // 欄は ZWSP を除いた形で読める(a11y の読み)・打った文字列は ZWSP を含む
        let note = await MCPServer.typedIntoNote(driver: FakeDriver(), expected: "a\u{200B}b",
                                                 snapshot: focusedField(value: "ab"))
        XCTAssertFalse(note.contains("warning"), note)
    }

    func testAMissingTextStillRaisesTheLandedWarning() async {
        let note = await MCPServer.typedIntoNote(driver: FakeDriver(), expected: "xyz",
                                                 snapshot: focusedField(value: "ab"))
        XCTAssertTrue(note.contains("may not have landed"), note)
    }

    /// 見えない文字だけの入力は、正規化すると空 = どんな値も「含む」。入ったとは言わず「確かめていない」と言う
    func testInvisibleOnlyTextIsNotClaimedAsLanded() async {
        let note = await MCPServer.typedIntoNote(driver: FakeDriver(), expected: "\u{200B}\u{200B}",
                                                 snapshot: focusedField(value: "other"))
        XCTAssertTrue(note.contains("whether it landed was not checked"), note)
    }

    private func focusedSecure(value: String) -> SnapshotResponse {
        var field = ElementInfo(ref: 1, type: "secureTextField", identifier: "password", label: nil,
                                value: value, placeholder: nil, enabled: true,
                                frame: FTRect(x: 0, y: 0, width: 200, height: 40), depth: 1)
        field.focused = true
        return SnapshotResponse(sessionBundleID: "com.example.app",
                                screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                                elements: [field], truncatedCount: 0)
    }

    /// 伏せ字の値は包含で照合しない(正しく入っているのに「landed していない」と警告していた)
    func testMaskedFieldValueDoesNotRaiseALandedWarning() async {
        let note = await MCPServer.typedIntoNote(driver: FakeDriver(), expected: "ab", snapshot: focusedSecure(value: "••"))
        XCTAssertFalse(note.contains("warning"), note)
    }

    /// secure 欄が伏せ字でなく本文を返す形(Flutter の Android)で「replaced」と言わず、値を繰り返さない
    func testPlaintextInASecureFieldIsNotClaimedAsReplaced() {
        let fresh = focusedSecure(value: "secret 123")
        let target = fresh.elements[0]
        let note = MCPServer.replaceVerificationNote(target: target, expected: "secret\n123", fresh: fresh)
        XCTAssertFalse(note.contains("replaced the field"), note)
        XCTAssertFalse(note.contains("secret"), note)
    }

    /// 待ちが外れた注記は、ft_snapshot に無い引数(waitForChange)を勧めず、操作のやり直しも誘わない。勧める引数は ft_snapshot の宣言に在る
    func testQuietStopHeadlineRecommendsOnlyWhatFtSnapshotAccepts() {
        let blank = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [], truncatedCount: 0)
        let note = MCPServer.waitMissHeadline("#x", in: blank, seconds: 12, quietStopAfter: 4.3, alertStopAfter: nil, framelessStopAfter: nil, placeholderStopAfter: nil, before: nil)
        XCTAssertTrue(note.contains("read it again with ft_snapshot waitFor:"), note)
        XCTAssertTrue(note.contains("before deciding to repeat the action"), note)
        XCTAssertFalse(note.contains("waitForChange"), note)
        XCTAssertTrue(MCPServer.toolDeclares("waitFor", tool: "ft_snapshot"))
        XCTAssertFalse(MCPServer.toolDeclares("waitForChange", tool: "ft_snapshot"))
    }

    /// 文中に改行がある文は一発で送り、**読み返していないことを注記で言う**(黙った成功にしない)。改行ごとに区切って読み返す形は
    /// 時間切れ・誤った赤を生むので戻さない(MN-107.2)
    func testRunnerTypeSaysAMidTextNewlineWasNotReadBack() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent(
            "Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("return main.contains(\"\\n\") ? Self.multilineUnverifiedNote : nil"),
                      "文中の改行で読み返さなかった事実を返していない")
        XCTAssertFalse(source.contains("typeSegmentsWithReadback"), "改行ごとに区切る形が戻っている")
    }
}
