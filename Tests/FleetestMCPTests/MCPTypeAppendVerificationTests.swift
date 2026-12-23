// `ft_type(replace: false)`(追記)の追記警告を「予告」から「観測」へ変えた回の回帰(2026-08-13)。
//
// witness: Google メッセージの「新しい会話」画面。宛先欄 `#ContactSearchField` は空のとき
// ヒント文字列を `value` に載せる(`isShowingHintText()` が false なのでブリッジは
// `placeholder` を出さない)。撃つ前 value="名前、電話番号、メールアドレスのいずれかを入力"、
// 撃った後 value="5551234567" —— 旧実装は連結を**予告**していたので、
// **同じ応答が返す木がその場で否定する**注記になっていた。

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPTypeAppendVerificationTests: XCTestCase {

    private static let hint = "名前、電話番号、メールアドレスのいずれかを入力"

    private static func field(_ value: String, placeholder: String? = nil,
                              type: String = "TextField") -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: "ContactSearchField", label: nil,
                    value: value, placeholder: placeholder, enabled: true,
                    frame: FTRect(x: 60, y: 77, width: 285, height: 42), depth: 1, focused: true)
    }

    private static func screen(_ element: ElementInfo) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil,
                         screen: FTRect(x: 0, y: 0, width: 360, height: 808),
                         elements: [element], truncatedCount: 0)
    }

    // MARK: - 純粋関数

    /// **witness**: 撃った文字だけが残っている = 撃つ前の値は実在の内容ではなかったので黙る
    func testAppendNoteIsSilentWhenOnlyTheTypedTextRemains() {
        let note = MCPServer.appendVerificationNote(
            target: Self.field(Self.hint), typed: "5551234567", prior: Self.hint,
            fresh: Self.screen(Self.field("5551234567")))
        XCTAssertEqual(note, "", "ヒントを実在の内容と誤認して警告している: \(note)")
    }

    /// **予告ではなく観測**: 読み返した値が素朴な連結と違っても、読み返したほうを名乗る
    func testAppendNoteQuotesTheValueItReadBackNotThePrediction() {
        let note = MCPServer.appendVerificationNote(
            target: Self.field("old"), typed: "new", prior: "old",
            fresh: Self.screen(Self.field("XXXnew")))
        XCTAssertTrue(note.contains("XXXnew"), note)
        XCTAssertFalse(note.contains("oldnew"), "読まずに連結を断定している: \(note)")
    }

    /// 素直に連結された形は今までどおり名指しする(陰性対照ではなく真陽性側)
    func testAppendNoteStillWarnsWhenTheFieldReallyHeldContent() {
        let note = MCPServer.appendVerificationNote(
            target: Self.field("old"), typed: "new", prior: "old",
            fresh: Self.screen(Self.field("oldnew")))
        XCTAssertTrue(note.contains("oldnew"), note)
        XCTAssertTrue(note.contains("Drop replace: false"), note)
    }

    /// 読み返せないときは断定しない(値を名乗らない)
    func testAppendNoteStaysNeutralWhenUnreadable() {
        let note = MCPServer.appendVerificationNote(
            target: Self.field("old"), typed: "new", prior: "old", fresh: nil)
        XCTAssertTrue(note.contains("could not be read back"), note)
        XCTAssertFalse(note.contains("oldnew"), "読めていないのに結果を断定している: \(note)")
    }

    /// 対象が木から消えていても断定しない
    func testAppendNoteStaysNeutralWhenTheFieldIsGone() {
        let gone = SnapshotResponse(sessionBundleID: nil,
                                    screen: FTRect(x: 0, y: 0, width: 360, height: 808),
                                    elements: [], truncatedCount: 0)
        let note = MCPServer.appendVerificationNote(
            target: Self.field("old"), typed: "new", prior: "old", fresh: gone)
        XCTAssertTrue(note.contains("could not be read back"), note)
        XCTAssertFalse(note.contains("oldnew"), note)
    }

    /// マスク欄は「違う」ではなく「確かめようがない」(replaceVerificationNote と同じ規約)
    func testAppendNoteDoesNotGuessThroughAMaskedField() {
        let note = MCPServer.appendVerificationNote(
            target: Self.field("old", type: "SecureTextField"), typed: "new", prior: "old",
            fresh: Self.screen(Self.field("••••••", type: "SecureTextField")))
        XCTAssertTrue(note.contains("could not be verified"), note)
        XCTAssertFalse(note.contains("••••••"), note)
    }

    // MARK: - dispatch(配線)

    /// **配線のテストを別に持つ**: 純粋関数だけを固定すると「呼び出しを外す」変異が生き残る
    func testTypeIsSilentWhenThePriorValueWasHintText() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen(Self.field(Self.hint))
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        // verifiedRef の撮り直し(撃つ前)→ 読み返し(撃った後)
        driver.scriptedSnapshots = [
            Self.screen(Self.field(Self.hint)),
            Self.screen(Self.field("5551234567")),
        ]
        let content = try await server.call(
            tool: "ft_type", args: ["ref": 1, "text": "5551234567", "replace": false])
        let text = try XCTUnwrap(content.first?["text"] as? String)
        XCTAssertFalse(text.contains("already held"), "ヒントを内容と誤認している: \(text)")
        XCTAssertFalse(text.contains(Self.hint), text)
    }

    /// 本当に値が入っていた欄では、読み返した値を名乗って警告する
    func testTypeQuotesTheValueItReadBack() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen(Self.field("old"))
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.scriptedSnapshots = [
            Self.screen(Self.field("old")),
            Self.screen(Self.field("oldnew")),
        ]
        let content = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "new", "replace": false])
        let text = try XCTUnwrap(content.first?["text"] as? String)
        XCTAssertTrue(text.contains("already held"), text)
        XCTAssertTrue(text.contains("oldnew"), text)
    }

    /// **判定は DSL と同じ**: `value == placeholder` の空欄では読み返しにも行かず黙る
    /// (`TypeReadback.normalizedValue`。旧実装は素の `value` を見て MCP だけが警告していた)
    func testTypeDoesNotWarnWhenTheValueIsJustThePlaceholder() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen(Self.field("単一行", placeholder: "単一行"))
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.scriptedSnapshots = [Self.screen(Self.field("単一行", placeholder: "単一行"))]
        let before = driver.calls.count
        let content = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "abc", "replace": false])
        let text = try XCTUnwrap(content.first?["text"] as? String)
        XCTAssertFalse(text.contains("already held"), text)
        XCTAssertFalse(text.contains("could not be read back"), text)
        // 読み返しの往復も払わない(verifiedRef の1枚 + type だけ)
        let added = driver.calls[before...]
        XCTAssertEqual(added.filter { $0.hasPrefix("snapshot") }.count, 1,
                       "黙るべき形で読み返しを払っている: \(Array(added))")
    }

    /// 追記のはずが前の中身が消えて打った文字だけ = 赤。前の値が本当の中身と言える欄(placeholder を別に申告)だけ
    private func appendThenReadsOnlyTyped(placeholder: String?) async throws -> String {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen(Self.field("tate", placeholder: placeholder, type: "textField"))
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.scriptedSnapshots = [
            Self.screen(Self.field("tate", placeholder: placeholder, type: "textField")),
            Self.screen(Self.field("X", placeholder: placeholder, type: "textField")),
        ]
        let content = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "X", "replace": false])
        return try XCTUnwrap(content.first?["text"] as? String)
    }

    func testAppendThatReplacedRealContentIsAnError() async throws {
        do {
            let text = try await appendThenReadsOnlyTyped(placeholder: "単一行")
            XCTAssertTrue(text.contains("is gone"), "置き換わったのに成功の返答: \(text)")
        } catch {
            XCTAssertTrue("\(error)".contains("is gone"), "\(error)")
            XCTAssertTrue("\(error)".contains("tate"), "\(error)")
        }
    }

    func testAppendIsNotAnErrorWhenThePriorValueMayBeHintText() async throws {
        let text = try await appendThenReadsOnlyTyped(placeholder: nil)
        XCTAssertFalse(text.contains("is gone"), text)
    }

    // MARK: - ft_clear_input(同型の掃討)

    /// **無条件の「cleared」を断言しない**: 値が残っていたら警告になる
    func testClearInputWarnsWhenTheValueSurvives() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen(Self.field("old"))
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        // verifiedRef の撮り直し(消す前)→ 読み返し(消えていない想定)
        driver.scriptedSnapshots = [Self.screen(Self.field("old")), Self.screen(Self.field("old"))]
        let content = try await server.call(tool: "ft_clear_input", args: ["ref": 1])
        let text = try XCTUnwrap(content.first?["text"] as? String)
        XCTAssertTrue(text.contains("still reads"), "残った値を黙って「cleared」と言っている: \(text)")
        XCTAssertTrue(text.contains("old"), text)
    }

    /// 本当に消えていれば今までどおり肯定する
    func testClearInputConfirmsWhenTheFieldIsEmpty() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen(Self.field("old"))
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.scriptedSnapshots = [Self.screen(Self.field("old")), Self.screen(Self.field(""))]
        let content = try await server.call(tool: "ft_clear_input", args: ["ref": 1])
        let text = try XCTUnwrap(content.first?["text"] as? String)
        XCTAssertTrue(text.contains("cleared the field"), text)
        XCTAssertFalse(text.contains("warning"), text)
    }
}

/// 既定は置き換え(DR-360): `replace` を省いた ft_type は打つ前に消し、Enter だけ(text 省略)の呼び出しは欄を消さない
final class FtTypeDefaultReplaceTests: XCTestCase {
    private func calls(_ args: [String: Any]) async throws -> [String] {
        let driver = FakeDriver()
        driver.snapshotResponse = SnapshotResponse(
            sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
            elements: [ElementInfo(ref: 1, type: "textField", identifier: "f", label: nil, value: "old", placeholder: nil,
                                   enabled: true, frame: FTRect(x: 0, y: 100, width: 300, height: 40), depth: 0)],
            truncatedCount: 0)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let start = driver.calls.count
        // 断りを握りつぶさない(握ると「消さない」側が、撃つ前に落ちた回でも通る)
        _ = try await server.call(tool: "ft_type", args: args)
        return Array(driver.calls[start...])
    }

    func testDefaultClearsBeforeTyping() async throws {
        let calls = try await calls(["ref": 1, "text": "abc"])
        let clear = calls.firstIndex { $0.hasPrefix("clearInput") }
        let type = calls.firstIndex { $0.hasPrefix("type(ref:1,text:abc)") }
        XCTAssertNotNil(clear, "\(calls)")
        XCTAssertNotNil(type, "\(calls)")
        if let clear, let type { XCTAssertLessThan(clear, type, "\(calls)") }
    }

    func testReplaceFalseDoesNotClear() async throws {
        let calls = try await calls(["ref": 1, "text": "abc", "replace": false])
        XCTAssertFalse(calls.contains { $0.hasPrefix("clearInput") }, "\(calls)")
        XCTAssertTrue(calls.contains { $0.hasPrefix("type(ref:1,text:abc)") }, "\(calls)")
    }

    func testEnterOnlyDoesNotClear() async throws {
        let calls = try await calls(["ref": 1, "pressEnter": true])
        XCTAssertFalse(calls.contains { $0.hasPrefix("clearInput") }, "\(calls)")
        XCTAssertTrue(calls.contains("pressEnter"), "\(calls)")
    }
}
