// ft_type の打った後の照合(`TypedInputCheck`・replace / 追記の読み返し)は打った直後の生読みを見て、snapshotAfter はその読みから始める
// (`snapshotAfterBody(firstRead:)`)。同じ木を2回読まない(実測: 日本語の ft_type が毎回 0.4〜0.55 秒の読みを余分に払っていた)。
// 世代を採るのは打った記録の後 = その木の ref は「自分の操作の後に撮った木」のもの

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPTypeTypedCheckMergeTests: XCTestCase {

    private static func field(_ value: String?, type: String = "searchField") -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: "SearchField", label: nil, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: 100, width: 370, height: 44), depth: 1, focused: true)
    }

    /// `suggestion` = 打った後に出る候補(木の顔ぶれが変わる = 新しい世代になる)
    private static func screen(_ element: ElementInfo, suggestion: Bool = false) -> SnapshotResponse {
        // 欄だけの木は「まだ何も読めない」と読み直し続けるので、普通の画面の部品を添える
        var rest = (2...4).map {
            ElementInfo(ref: $0, type: "button", identifier: "btn_\($0)", label: "Button \($0)", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 16, y: Double(200 + $0 * 60), width: 370, height: 44), depth: 1)
        }
        if suggestion {
            rest.append(ElementInfo(ref: 5, type: "cell", identifier: "Suggestion", label: "立川駅、立川市", value: nil,
                                    placeholder: nil, enabled: true, frame: FTRect(x: 16, y: 150, width: 370, height: 44), depth: 1))
        }
        return SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: [element] + rest, truncatedCount: 0)
    }

    private struct Outcome {
        let result: Result<String, Error>
        let calls: [String]
        let server: MCPServer
        let generationsBefore: Int
        var reads: Int { calls.filter { $0.hasPrefix("snapshot") }.count }
    }

    /// `afterFocusTap` = 欄を押した後の画面(消すだけの経路。照合の読みの後に押す)。nil = 打った後の画面のまま
    private func typed(_ args: [String: Any], before: ElementInfo, after: ElementInfo,
                       suggestionAfter: Bool = false, afterFocusTap: SnapshotResponse? = nil) async throws -> Outcome {
        let driver = FakeDriver()
        // キーボードは打つ前から出ている(欄に焦点がある)。打つ前に無いと、snapshotAfter が「キーボードに合わせて配置が動いた」と
        // 読み直して世代を採り、照合の読みを使ったか(firstRead)が結果に表れない(変異 2 件が生き残った)
        let keyboard = FTRect(x: 0, y: 550, width: 402, height: 324)
        var beforeScreen = Self.screen(before)
        beforeScreen.keyboardFrame = keyboard
        driver.snapshotResponse = beforeScreen
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        var afterScreen = Self.screen(after, suggestion: suggestionAfter)
        afterScreen.keyboardFrame = keyboard
        // verifiedRef の撮り直しは打つ前の木・以後は打った後の木(台本は尽きると最後の1枚を返し続ける)
        driver.scriptedSnapshots = [beforeScreen, afterScreen] + (afterFocusTap.map { tapped -> [SnapshotResponse] in
            var screen = tapped
            screen.keyboardFrame = keyboard
            return [screen]
        } ?? [])
        let key = MCPServer.sessionKey([:])
        let generationsBefore = server.refGenerations[key]?.count ?? 0
        let start = driver.calls.count
        let result: Result<String, Error>
        do {
            let content = try await server.call(tool: "ft_type", args: ["ref": 1].merging(args) { $1 })
            result = .success(content.first?["text"] as? String ?? "")
        } catch {
            result = .failure(error)
        }
        return Outcome(result: result, calls: Array(driver.calls[start...]), server: server, generationsBefore: generationsBefore)
    }

    /// 日本語(iOS の非 ASCII = 照合が読む形)+ snapshotAfter: 照合の読みを持たない ASCII と同じ回数しか読まない
    func testNonASCIITypeReadsNoMoreThanASCII() async throws {
        let japanese = try await typed(["text": "立川駅", "snapshotAfter": true], before: Self.field(nil), after: Self.field("立川駅"))
        let ascii = try await typed(["text": "abc", "snapshotAfter": true], before: Self.field(nil), after: Self.field("abc"))
        let text = try japanese.result.get()
        XCTAssertTrue(text.contains("Typed: \"立川駅\""), text)
        XCTAssertTrue(text.contains("SearchField"), "snapshotAfter の木が返っていない: \(text)")
        XCTAssertEqual(japanese.reads, ascii.reads, "打った後の照合と snapshotAfter が別々に読んだ: \(japanese.calls)")
    }

    /// 返した木の世代は「打った後」に刻まれる(先に採ると、その木の候補を押す次の ref 操作が自分の操作による変化として扱われる)
    func testTheReturnedTreeIsStampedAfterTheType() async throws {
        let outcome = try await typed(["text": "立川駅", "snapshotAfter": true], before: Self.field(nil), after: Self.field("立川駅"),
                                      suggestionAfter: true)
        _ = try outcome.result.get()
        let last = try XCTUnwrap(outcome.server.refGenerations[MCPServer.sessionKey([:])]?.last)
        XCTAssertTrue(last.snapshot.elements.contains { $0.identifier == "Suggestion" }, "前提: 打った後の木が新しい世代")
        XCTAssertTrue(last.followsOwnAction, "打った後の木が打つ前の操作回数で刻まれた")
    }

    /// 照合で赤: 打った後の木は読み手へ返さないので世代を採らない(採ると手元の ref が古い世代になる)
    func testAFailedCheckAdoptsNoGeneration() async throws {
        let outcome = try await typed(["text": "パス", "snapshotAfter": true], before: Self.field(nil, type: "secureTextField"),
                                      after: Self.field(nil, type: "secureTextField"), suggestionAfter: true)
        guard case .failure(let error) = outcome.result else { return XCTFail("伏せ字の欄が空のままなのに通した") }
        XCTAssertTrue(error.localizedDescription.contains("the text was already sent"), error.localizedDescription)
        let generations = outcome.server.refGenerations[MCPServer.sessionKey([:])]?.count ?? 0
        XCTAssertEqual(generations, outcome.generationsBefore, "返さない木で世代を進めた")
    }

    /// snapshotAfter が無ければ照合の1枚だけ(撮り直し + 照合)
    func testWithoutSnapshotAfterTheCheckStillReadsOnce() async throws {
        let outcome = try await typed(["text": "立川駅", "replace": false], before: Self.field(nil), after: Self.field("立川駅"))
        XCTAssertEqual(outcome.reads, 2, "\(outcome.calls)")
    }

    /// 既定(置き換え)は消した後の確かめの読みが1回増えるだけで、打った後の照合は1枚のまま(撮り直し + 消した後 + 照合)
    func testDefaultReplaceReadsOneMoreForTheClearOnly() async throws {
        let outcome = try await typed(["text": "立川駅"], before: Self.field(nil), after: Self.field("立川駅"))
        XCTAssertEqual(outcome.reads, 3, "\(outcome.calls)")
        XCTAssertTrue(outcome.calls.contains("clearInput(ref:1)"), "\(outcome.calls)")
    }

    /// 消すだけ(ref あり)は照合の読みの後に欄を押す = その読みを snapshotAfter に使わない(押した後の木を返す)。
    /// 返した木で見る(読んだ回数では見ない = 押した後の焦点待ちも読むので、押す前の木を返しても「押した後に読んだ」は成り立つ)
    func testClearOnlyReturnsTheTreeReadAfterFocusingTheField() async throws {
        var focused = Self.screen(Self.field(nil))
        focused.elements.append(ElementInfo(ref: 9, type: "button", identifier: "ClearHistory", label: "履歴を消去", value: nil,
                                            placeholder: nil, enabled: true, frame: FTRect(x: 16, y: 480, width: 370, height: 44),
                                            depth: 1))
        let outcome = try await typed(["text": "", "replace": true, "pressEnter": true, "snapshotAfter": true], before: Self.field("旧い値"),
                                      after: Self.field(nil), afterFocusTap: focused)
        let text = try outcome.result.get()
        XCTAssertTrue(outcome.calls.contains { $0.hasPrefix("tap(") }, "前提: 欄を押した: \(outcome.calls)")
        XCTAssertTrue(text.contains("ClearHistory"), "押す前の読みを返した: \(text)")
    }
}
