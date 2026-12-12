import XCTest
@testable import fleetest
import FTCore

/// ライブ操作の入力の値を残してよいかの判定(LiveTypedValueEcho)と、serve の配線。デバイス不要
final class LiveTypedValueEchoTests: XCTestCase {

    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
    private let fieldFrame = FTRect(x: 10, y: 100, width: 200, height: 40)

    private func element(_ type: String, id: String?, value: String?, label: String? = nil,
                         frame: FTRect? = nil, ref: Int = 1, focused: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: value, placeholder: nil,
                    enabled: true, frame: frame ?? fieldFrame, depth: 1, focused: focused)
    }

    private func tree(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app", screen: screen, elements: elements, truncatedCount: 0)
    }

    private func visible(_ typed: String, _ before: [ElementInfo]?, _ after: [ElementInfo]?) -> Bool {
        LiveTypedValueEcho.isVisibleAsPlainText(typed: typed, before: before.map(tree), after: after.map(tree))
    }

    func testPlainFieldThatShowsTheTypedTextIsVisible() {
        XCTAssertTrue(visible("alice", [element("textField", id: "user", value: nil)],
                              [element("textField", id: "user", value: "alice")]))
        XCTAssertTrue(visible("a1", [element("textView", id: "user", value: "a0")],
                              [element("textView", id: "user", value: "a0a1")]), "末尾に足した")
    }

    /// 空の欄が placeholder を値に持つ形(UIKit 等)。打った後は打った文字だけになる
    func testPlaceholderValueReplacedByTheTypedTextIsVisible() {
        XCTAssertTrue(visible("alice", [element("textField", id: "user", value: "単一行")],
                              [element("textField", id: "user", value: "alice")]))
    }

    func testMaskedValueIsNotVisible() {
        // CMP の iOS は両方 textView・Flutter の in-app は textField で来る = 型では決めず値で決める
        for type in ["textField", "textView"] {
            XCTAssertFalse(visible("hunter2", [element(type, id: "pw", value: nil)],
                                   [element(type, id: "pw", value: "•••••••")]), type)
        }
    }

    /// 操作直後の木が古いまま(前と同じ値)なら、前から載っていた同じ文字を取り違えない
    func testUnchangedTreeIsNotVisible() {
        let field = element("textField", id: "user", value: "alice")
        XCTAssertFalse(visible("alice", [field], [field]))
    }

    /// secureTextField と申告された欄は、表示切り替えで平文になっていても伏せる
    func testSecureFieldIsNeverVisibleEvenInPlainText() {
        XCTAssertFalse(visible("hunter2", [element("secureTextField", id: "pw", value: nil)],
                               [element("secureTextField", id: "pw", value: "hunter2")]))
        XCTAssertFalse(visible("hunter2", [element("secureTextField", id: "pw", value: nil)],
                               [element("textField", id: "pw", value: "hunter2")]), "前の木で secure だった欄")
    }

    /// 入力欄でない要素が打った文字を平文で出していても見ない(E2E の SUT の `password=<v>` のような確認用の文字)
    func testNonInputElementsAreIgnored() {
        let echoFrame = FTRect(x: 10, y: 200, width: 200, height: 20)
        XCTAssertFalse(visible("hunter2",
                               [element("secureTextField", id: "pw", value: nil),
                                element("staticText", id: "echo", value: "", frame: echoFrame, ref: 2)],
                               [element("secureTextField", id: "pw", value: "•••••••"),
                                element("staticText", id: "echo", value: "hunter2", frame: echoFrame, ref: 2)]))
    }

    func testMissingBeforeTreeOrUnmatchedFieldIsNotVisible() {
        XCTAssertFalse(visible("alice", nil, [element("textField", id: "user", value: "alice")]), "前の木が無い")
        XCTAssertFalse(visible("alice", [element("textField", id: "user", value: nil)], nil), "後の木が無い")
        let moved = FTRect(x: 10, y: 60, width: 200, height: 40)
        XCTAssertFalse(visible("alice", [element("textField", id: nil, value: nil)],
                               [element("textField", id: nil, value: "alice", frame: moved)]), "id の無い欄が動いた")
        XCTAssertTrue(visible("alice", [element("textField", id: nil, value: nil)],
                              [element("textField", id: nil, value: "alice")]), "id の無い欄は型と枠で引く")
    }

    /// 同じ id の欄が複数ある画面では枠も合うものと比べる(別の欄の値を前の値にしない)
    func testDuplicateIdentifiersAreDisambiguatedByFrame() {
        let other = FTRect(x: 10, y: 300, width: 200, height: 40)
        XCTAssertTrue(visible("xy", [element("textField", id: "f", value: "xy"),
                                    element("textField", id: "f", value: nil, frame: other, ref: 2)],
                              [element("textField", id: "f", value: "xy"),
                               element("textField", id: "f", value: "xy", frame: other, ref: 2)]))
        XCTAssertFalse(visible("xy", [element("textField", id: "f", value: "xy"),
                                     element("textField", id: "f", value: "xy", frame: other, ref: 2)],
                               [element("textField", id: "f", value: "xy"),
                                element("textField", id: "f", value: "xy", frame: other, ref: 2)]))
    }

    /// 焦点の申告がある木では焦点のある入力欄とだけ比べる(打った先 = 焦点の欄。古い控えの別の欄の値と取り違えない)
    func testFocusedFieldIsTheOnlyCandidateWhenFocusIsReported() {
        let pwFrame = FTRect(x: 10, y: 160, width: 200, height: 40)
        // 焦点はパスワード欄。ユーザー名欄の値が(古い控えとの比較で)条件を満たしても残さない
        XCTAssertFalse(visible("alice",
                               [element("textField", id: "user", value: ""),
                                element("secureTextField", id: "pw", value: nil, frame: pwFrame, ref: 2)],
                               [element("textField", id: "user", value: "alice"),
                                element("secureTextField", id: "pw", value: "•••••", frame: pwFrame, ref: 2, focused: true)]))
        XCTAssertTrue(visible("alice",
                              [element("textField", id: "user", value: ""),
                               element("secureTextField", id: "pw", value: nil, frame: pwFrame, ref: 2)],
                              [element("textField", id: "user", value: "alice", focused: true),
                               element("secureTextField", id: "pw", value: nil, frame: pwFrame, ref: 2)]),
                      "焦点のある普通の欄なら残す")
    }

    /// 前後どちらかの値に伏せ字が混ざる欄は伏せる(最後の1文字だけ平文で見せるパスワード欄の値に備える)
    func testValuesContainingMaskCharactersAreNotVisible() {
        XCTAssertFalse(visible("x", [element("textField", id: "pw", value: "•••")],
                               [element("textField", id: "pw", value: "•••x")]), "伏せ字の後ろに平文の1文字")
        XCTAssertFalse(visible("x", [element("textField", id: "pw", value: "●●")],
                               [element("textField", id: "pw", value: "●●x")]))
    }

    /// 空の欄に打った1文字だけの値は伏せる(1文字目だけ平文で見せるパスワード欄・1桁ずつの PIN 欄と見分けられない)。
    /// 既に値のある欄の末尾に1文字足した回は残す
    func testSingleCharacterIntoAnEmptyFieldIsNotVisible() {
        XCTAssertFalse(visible("x", [element("textField", id: "pw", value: nil)],
                               [element("textField", id: "pw", value: "x")]))
        XCTAssertFalse(visible("x", [element("textField", id: "pw", value: "")],
                               [element("textField", id: "pw", value: "x")]))
        XCTAssertFalse(visible("x", [element("textField", id: "pw", value: "Password")],
                               [element("textField", id: "pw", value: "x")]), "placeholder を値に持つ欄")
        XCTAssertTrue(visible("e", [element("textField", id: "user", value: "alic")],
                              [element("textField", id: "user", value: "alice")]))
    }

    /// 入力の後に secureTextField と申告された欄は、前が普通の欄でも平文の値でも伏せる(後の木の型で絞る)
    func testFieldThatBecameSecureAfterTypingIsNotVisible() {
        XCTAssertFalse(visible("alice", [element("textField", id: "pw", value: nil)],
                               [element("secureTextField", id: "pw", value: "alice")]))
    }

    // MARK: - actionResult に載せる step(resolvedStep)

    private final class RereadCounter: @unchecked Sendable {  // テスト内だけで逐次に使う
        var calls = 0
    }

    private func pending(_ text: String, before: [ElementInfo]?) throws -> LiveTypedResultPending {
        let rendered = try XCTUnwrap(LiveOperationDSL.rendered(
            for: ApiLiveServeCommand(cmd: "type", raw: ["cmd": "type", "text": text]),
            platform: "ios", snapshot: nil, screen: screen))
        return LiveTypedResultPending(text: text, before: before.map(tree), line: rendered.line,
                                      selector: rendered.selector, maskedStep: rendered.step, app: nil)
    }

    func testResolvedStepRevealsWithoutRereadWhenTheFirstTreeShowsTheText() async throws {
        let counter = RereadCounter()
        let step = await LiveTypedValueEcho.resolvedStep(
            try pending("alice", before: [element("textField", id: "user", value: nil)]),
            after: tree([element("textField", id: "user", value: "alice")])) { counter.calls += 1; return nil }
        XCTAssertEqual(step.text, "alice")
        XCTAssertNil(step.note)
        XCTAssertEqual(counter.calls, 0, "1回目で決まれば読み直さない")
    }

    /// 1回目の木が古い(値が前と同じ)→ 1回だけ読み直し、そこで平文なら残す
    func testResolvedStepRereadsOnceWhenTheFirstTreeIsStale() async throws {
        let counter = RereadCounter()
        let before = [element("textField", id: "user", value: nil)]
        let step = await LiveTypedValueEcho.resolvedStep(try pending("alice", before: before), after: tree(before)) {
            counter.calls += 1
            return self.tree([self.element("textField", id: "user", value: "alice")])
        }
        XCTAssertEqual(step.text, "alice")
        XCTAssertEqual(counter.calls, 1)
    }

    func testResolvedStepStaysMaskedWhenTheRereadIsStillMasked() async throws {
        let counter = RereadCounter()
        let before = [element("textField", id: "pw", value: nil)]
        let masked = [element("textField", id: "pw", value: "•••••")]
        let step = await LiveTypedValueEcho.resolvedStep(try pending("hunter", before: before), after: tree(masked)) {
            counter.calls += 1
            return self.tree(masked)
        }
        XCTAssertEqual(step.text, "")
        XCTAssertEqual(step.note, LiveOperationDSL.typedValueNote)
        XCTAssertEqual(counter.calls, 1, "パスワード欄は毎回1回だけ読み直す")
    }

    /// 前の木・後の木のどちらかが無ければ読み直さずに伏せる(読み直しても判定できない)
    func testResolvedStepDoesNotRereadWithoutBothTrees() async throws {
        let counter = RereadCounter()
        let field = [element("textField", id: "user", value: "alice")]
        let noBefore = await LiveTypedValueEcho.resolvedStep(try pending("alice", before: nil), after: tree(field)) {
            counter.calls += 1; return self.tree(field)
        }
        let noAfter = await LiveTypedValueEcho.resolvedStep(
            try pending("alice", before: [element("textField", id: "user", value: nil)]), after: nil) {
            counter.calls += 1; return self.tree(field)
        }
        XCTAssertEqual(noBefore.text, "")
        XCTAssertEqual(noAfter.text, "")
        XCTAssertEqual(counter.calls, 0)
    }

    func testRevealingRestoresTheValueAndDropsTheTodo() throws {
        let masked = try XCTUnwrap(LiveOperationDSL.rendered(
            for: ApiLiveServeCommand(cmd: "type", raw: ["cmd": "type", "text": "alice"]),
            platform: "ios", snapshot: nil, screen: screen)).step
        XCTAssertEqual(masked.text, "")
        let revealed = LiveOperationDSL.revealingTypedValue(masked, text: "alice")
        XCTAssertEqual(revealed.text, "alice")
        XCTAssertNil(revealed.note)
        XCTAssertEqual(revealed.action, "type")
    }

    // MARK: - serve の配線(ソース走査)

    private func source() throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest/ApiLiveCommand.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// type の actionResult は観測の木を撮った後・観測イベントの前に出す(成功・失敗の両方の枝)。
    /// 他の命令は従来どおり操作の直後に出す
    func testTypedResultIsEmittedAfterTheTreeAndBeforeTheSnapshotEvent() throws {
        let code = try source()
        let start = try XCTUnwrap(code.range(of: "private func emitObservation("))
        let end = try XCTUnwrap(code.range(of: "private func homePackage(", range: start.upperBound..<code.endIndex))
        let body = String(code[start.upperBound..<end.lowerBound])
        let calls = body.components(separatedBy: "await emitTypedResult(typedResult").count - 1
        XCTAssertEqual(calls, 2, "成功・失敗の両方の枝で出す(出さないと拡張が actionResult を待って固まる)")
        let success = try XCTUnwrap(body.range(of: "await emitTypedResult(typedResult, after: snap"))
        let event = try XCTUnwrap(body.range(of: "emitLine(ApiLiveSnapshotEvent("))
        XCTAssertLessThan(success.lowerBound, event.lowerBound, "actionResult は観測イベントより前")
        XCTAssertTrue(code.contains("if command.cmd == \"type\", let text = command.text, let rendered {"),
                      "観測の後へ回すのは type だけ")
    }
}
