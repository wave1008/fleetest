// ft_type の replace が「欄が空」なら消去を省く高速化(`fastReplace`。DR-361)。判定・無効スイッチ・安全網は DSL と同じ(ReplaceClearSkip)

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPFtTypeFastReplaceTests: XCTestCase {

    /// `value == ""` は「ブリッジが文字が空と申告した欄」(`inputEmpty`。value は nil で来る)として組む
    private static func screen(_ value: String?, type: String = "textField", id: String = "f", ref: Int = 1) -> SnapshotResponse {
        SnapshotResponse(
            sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
            elements: [ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: value == "" ? nil : value, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 0, y: 100, width: 300, height: 40), depth: 0,
                                   inputEmpty: value == "" ? true : nil)],
            truncatedCount: 0)
    }

    private func run(shown value: String?, type: String = "textField", args extra: [String: Any] = [:],
                     scripted: [SnapshotResponse]? = nil,
                     profile: ProfileExecutionDefaults? = nil) async throws -> (calls: [String], text: String) {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen(value, type: type)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        if let profile { server.profileExecutions[MCPServer.sessionKey([:])] = profile }
        if let scripted { driver.scriptedSnapshots = scripted }
        let start = driver.calls.count
        var args: [String: Any] = ["ref": 1, "text": "new"]
        args.merge(extra) { $1 }
        let content = try await server.call(tool: "ft_type", args: args)
        return (Array(driver.calls[start...]), content.first?["text"] as? String ?? "")
    }

    func testEmptyFieldSkipsTheClear() async throws {
        let result = try await run(shown: "")
        XCTAssertFalse(result.calls.contains { $0.hasPrefix("clearInput") }, "\(result.calls)")
        XCTAssertTrue(result.calls.contains { $0.hasPrefix("type(ref:1,text:new)") }, "\(result.calls)")
    }

    func testFilledFieldStillClears() async throws {
        let result = try await run(shown: "old")
        XCTAssertTrue(result.calls.contains { $0.hasPrefix("clearInput") }, "\(result.calls)")
    }

    func testFastReplaceFalseAlwaysClears() async throws {
        let result = try await run(shown: "", args: ["fastReplace": false])
        XCTAssertTrue(result.calls.contains { $0.hasPrefix("clearInput") }, "\(result.calls)")
    }

    func testProfileFastReplaceFalseAlwaysClears() async throws {
        let result = try await run(shown: "", args: ["fastReplace": true],
                                   profile: ProfileExecutionDefaults(ScenarioExecutionSettings(fastReplace: false)))
        XCTAssertTrue(result.calls.contains { $0.hasPrefix("clearInput") }, "プロファイルが優先: \(result.calls)")
    }

    func testSecureFieldAndClearOnlyAreNeverSkipped() async throws {
        let secure = try await run(shown: "", type: "secureTextField")
        XCTAssertTrue(secure.calls.contains { $0.hasPrefix("clearInput") }, "\(secure.calls)")
        let clearOnly = try await run(shown: "", args: ["text": ""])
        XCTAssertTrue(clearOnly.calls.contains { $0.hasPrefix("clearInput") }, "クリアだけの手は消す: \(clearOnly.calls)")
    }

    /// value が nil の欄は空と読まない
    func testNilValueFieldIsCleared() async throws {
        let result = try await run(shown: nil)
        XCTAssertTrue(result.calls.contains { $0.hasPrefix("clearInput") }, "\(result.calls)")
    }

    /// 改行入りは空の欄でも省かない
    func testTextWithANewlineIsClearedEvenOnAnEmptyField() async throws {
        let result = try await run(shown: "", args: ["text": "new\n"])
        XCTAssertTrue(result.calls.contains { $0.hasPrefix("clearInput") }, "\(result.calls)")
    }

    /// 空と読んで省いたが、打った後に前の値が残っていた → 消して打ち直す。
    /// **消す ref は読み返した木の native の ref**(世代の base ≠ 0 にして、`nativeRef` を二重に通すと負の番号になる形を縛る)
    func testSkippedClearThatLeftPriorContentIsClearedAndRetyped() async throws {
        let driver = FakeDriver()
        // 世代を2つ作って base ≠ 0 にする(identity = id が違えば別の世代)
        driver.snapshotResponse = Self.screen("", id: "a")
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = Self.screen("", id: "b")
        let shown = try await server.call(tool: "ft_snapshot", args: [:])
        let body = shown.compactMap { $0["text"] as? String }.joined()
        let sessionRef = try XCTUnwrap(body.range(of: #"\[(\d+)\]"#, options: .regularExpression)
            .flatMap { Int(body[$0].dropFirst().dropLast()) })
        XCTAssertGreaterThan(sessionRef, 1, "世代の base が 0 のままでは二重変換を見分けられない: \(body)")
        // 読み返しの木では ref が 1→5 にずれる(ブリッジは撮るたびに表を作り直す)。撃つ前の ref(1)で消すと取り違える
        driver.scriptedSnapshots = [
            Self.screen("", id: "b"),                // verifiedRef の撮り直し(撃つ前)
            Self.screen("oldnew", id: "b", ref: 5),  // 打った後の読み返し
            Self.screen("", id: "b", ref: 5),        // 消した後
            Self.screen("new", id: "b", ref: 5),     // 打ち直した後
        ]
        let start = driver.calls.count
        let content = try await server.call(tool: "ft_type", args: ["ref": sessionRef, "text": "new"])
        let calls = Array(driver.calls[start...])
        let text = content.first?["text"] as? String ?? ""
        XCTAssertEqual(calls.filter { $0.hasPrefix("clearInput") }, ["clearInput(ref:5)"], "読み返した木の欄(native 5)を消す: \(calls)")
        XCTAssertEqual(calls.filter { $0.hasPrefix("type(") }, ["type(ref:1,text:new)", "type(ref:5,text:new)"], "\(calls)")
        XCTAssertTrue(text.contains("typed again"), text)
    }

    /// 読み返しで欄を引けなかったら、確かめていない事実を言う(合否は変えない)
    func testUnreadableFieldAfterSkippingIsSaidToBeUnverified() async throws {
        let empty = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                     elements: [], truncatedCount: 0)
        let result = try await run(shown: "", scripted: [Self.screen(""), empty])
        XCTAssertFalse(result.calls.contains { $0.hasPrefix("clearInput") }, "\(result.calls)")
        XCTAssertTrue(result.text.contains("could not be read again"), result.text)
    }

    /// 省いた回に打鍵が失敗しても「消去は済んでいる」とは言わない(消していない)
    func testFailureAfterASkippedClearDoesNotClaimTheFieldWasCleared() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen("")
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.failing = ["type"]
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": 1, "text": "new"])
            XCTFail("失敗するはず")
        } catch {
            XCTAssertFalse("\(error)".contains("had already been cleared"), "\(error)")
        }
    }

    private func twoGenerations() async throws -> (FakeDriver, MCPServer, Int) {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen("", id: "a")
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = Self.screen("", id: "b")
        let shown = try await server.call(tool: "ft_snapshot", args: [:])
        let body = shown.compactMap { $0["text"] as? String }.joined()
        let ref = try XCTUnwrap(body.range(of: #"\[(\d+)\]"#, options: .regularExpression)
            .flatMap { Int(body[$0].dropFirst().dropLast()) })
        return (driver, server, ref)
    }

    /// 整形を足す欄(`100`→`$100`)は、消してから打った後にも打った文字列のほかの中身が残る。アプリが足したものとして通す
    /// (`fastReplace: false` なら緑の手を既定で赤にしない)
    func testFormattingFieldPassesAfterTheRetype() async throws {
        let (driver, server, ref) = try await twoGenerations()
        driver.scriptedSnapshots = [
            Self.screen("", id: "b"), Self.screen("$new", id: "b"), Self.screen("", id: "b"), Self.screen("$new", id: "b"),
        ]
        let content = try await server.call(tool: "ft_type", args: ["ref": ref, "text": "new"])
        let text = content.first?["text"] as? String ?? ""
        XCTAssertTrue(text.contains("added by the app"), text)
    }

    /// 消した後も中身が残っているなら、重ねて打たない(連結になる)
    func testSafetyNetDoesNotTypeAgainWhenTheClearLeftContent() async throws {
        let (driver, server, ref) = try await twoGenerations()
        driver.scriptedSnapshots = [
            Self.screen("", id: "b"), Self.screen("oldnew", id: "b"), Self.screen("old", id: "b"),
        ]
        let start = driver.calls.count
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": ref, "text": "new"])
            XCTFail("消え残りは失敗にする")
        } catch {
            XCTAssertTrue("\(error)".contains("nothing was typed again"), "\(error)")
        }
        XCTAssertEqual(driver.calls[start...].filter { $0.hasPrefix("type(") }.count, 1, "\(driver.calls)")
    }

    /// 安全網の消去・打ち直しが投げたら、1回打った・消した事実を添えて投げる
    func testSafetyNetFailureSaysTheTextWasAlreadyTypedOnce() async throws {
        let (driver, server, ref) = try await twoGenerations()
        driver.scriptedSnapshots = [Self.screen("", id: "b"), Self.screen("oldnew", id: "b")]
        driver.clearInputError = DriverError.badResponse(status: 500, body: "boom")
        do {
            _ = try await server.call(tool: "ft_type", args: ["ref": ref, "text": "new"])
            XCTFail("消去が失敗したら投げる")
        } catch {
            XCTAssertTrue("\(error)".contains("the text was typed once"), "\(error)")
        }
    }

    /// ref なしで救済も無い置き換えは、焦点の欄を消した事実を言う
    func testRefLessReplaceSaysTheFocusedFieldWasCleared() async throws {
        let driver = FakeDriver()
        driver.snapshotResponse = Self.screen("kb")
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let content = try await server.call(tool: "ft_type", args: ["text": "new"])
        let text = content.first?["text"] as? String ?? ""
        XCTAssertTrue(text.contains("the field that has focus was cleared"), text)
    }
}
