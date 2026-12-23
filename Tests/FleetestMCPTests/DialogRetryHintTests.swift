import XCTest
import FTCore
@testable import fleetest_mcp

/// システムのダイアログで断った ft_tap の「次の1回」と、「名前: 」のラベルの注記
final class DialogRetryHintTests: XCTestCase {
    private static let permission = "com.google.android.permissioncontroller"

    private func tree(_ owner: String?, _ rows: [(type: String, label: String?, id: String?)]) -> SnapshotResponse {
        SnapshotResponse(
            sessionBundleID: owner, screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
            elements: rows.enumerated().map { index, row in
                ElementInfo(ref: index + 1, type: row.type, identifier: row.id, label: row.label, value: nil, placeholder: nil,
                            enabled: true, frame: FTRect(x: 100, y: 200 * Double(index + 1), width: 900, height: 144), depth: 1)
            }, truncatedCount: 0)
    }

    private var dialog: SnapshotResponse {
        tree(Self.permission, [("staticText", "位置情報を許可しますか？", nil), ("button", "今回のみ", "a"), ("button", "許可しない", "b")])
    }

    private func hint(_ selector: String, _ snapshot: SnapshotResponse, tool: String = "ft_tap", args: [String: Any] = [:]) -> String {
        MCPServer.dialogRetryHint(tool: tool, args: args, selector: selector, snapshot: snapshot)
    }

    /// 案内した行は、ボタンを入れるとそのまま ft_batch の文法に通り、断った手と同じセレクタになる
    func testTheSuggestedLineIsAValidBatch() throws {
        for selector in ["経路", "It's", "a\\b", "#id_x"] {
            let text = hint(selector, dialog)
            XCTAssertTrue(text.contains("('今回のみ' / '許可しない')"), text)
            let start = try XCTUnwrap(text.range(of: "steps: \"")), end = try XCTUnwrap(text.range(of: "\" — <button>"))
            let steps = text[start.upperBound..<end.lowerBound].replacingOccurrences(of: "<button>", with: "許可しない")
            let plans = try BatchLineParser.splitSteps(steps).enumerated().map { try MCPServer.planBatchStep($1, stepIndex: $0) }
            XCTAssertEqual(plans.map(\.step.action), ["tap", "tap"], steps)
            XCTAssertEqual(plans.first?.step.locator?.label, "許可しない")
            XCTAssertEqual(plans.last?.step.locator, try MCPServer.parseSelectorArgument(selector, argument: "selector").primary)
        }
    }

    /// ダイアログでない・ボタンが無い・ft_tap 以外は何も言わない
    func testItStaysSilentWithoutADialogToAnswer() {
        XCTAssertEqual(hint("経路", tree("com.example.other", [("button", "許可しない", nil)])), "")
        XCTAssertEqual(hint("経路", tree("com.android.systemui", [("button", "許可しない", nil)])), "")
        XCTAssertEqual(hint("経路", tree(nil, [("button", "許可しない", nil)])), "")
        XCTAssertEqual(hint("経路", tree(Self.permission, [("staticText", "許可しない", nil)])), "")
        XCTAssertEqual(hint("経路", dialog, tool: "ft_type"), "")
        XCTAssertEqual(hint("*規約*", dialog, args: ["linkText": "利用規約"]), "")
    }

    /// 同じ文字の題名が先にあるボタンは、書いても題名に当たるので並べない。並べるのは4つまで
    func testOnlyButtonsTheLabelReachesAreListed() {
        let titled = tree(Self.permission, [("staticText", "インストール", nil), ("button", "インストール", nil), ("button", "やめる", nil)])
        XCTAssertTrue(hint("次へ", titled).contains("('やめる')"), hint("次へ", titled))
        let five = tree(Self.permission, ["一", "二", "三", "四", "五"].map { ("button", $0, nil) })
        XCTAssertTrue(hint("次へ", five).contains("('一' / '二' / '三' / '四' / … more below)"), hint("次へ", five))
        let four = tree(Self.permission, ["一", "二", "三", "四"].map { ("button", $0, nil) })
        XCTAssertTrue(hint("次へ", four).contains("/ '四')"), hint("次へ", four))
    }

    /// 無効なボタンは並べない。ボタンの矩形の中にある同じ文字の子に当たる形は並べる(押す場所は同じ)
    func testDisabledButtonsAreSkippedAndInnerTextCounts() {
        func element(_ ref: Int, _ type: String, _ label: String, enabled: Bool = true, y: Double, inset: Double = 0) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: enabled,
                        frame: FTRect(x: 100 + inset, y: y + inset, width: 900 - 2 * inset, height: 144 - 2 * inset), depth: 1)
        }
        let snapshot = SnapshotResponse(
            sessionBundleID: Self.permission, screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
            elements: [element(1, "button", "許可", enabled: false, y: 200), element(2, "staticText", "やめる", y: 400, inset: 20),
                       element(3, "button", "やめる", y: 400)], truncatedCount: 0)
        XCTAssertTrue(hint("次へ", snapshot).contains("('やめる')"), hint("次へ", snapshot))
    }

    /// **配線**: 断りの本文に載る
    func testTheRefusalCarriesTheSuggestion() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        server.launchedBundleIDs[MCPServer.sessionKey([:])] = "com.ftester.e2e"
        driver.snapshotResponse = dialog
        do {
            _ = try await server.call(tool: "ft_tap", args: ["selector": "経路"])
            XCTFail("ダイアログの前で通った")
        } catch {
            let message = try XCTUnwrap(error as? MCPError).message
            XCTAssertTrue(message.contains("tap '経路'\" — <button> is the one to press ('今回のみ' / '許可しない')"), message)
        }
    }

    private func note(_ rows: [(type: String, label: String?, id: String?)]) -> String {
        MCPServer.unfilledLabelNote(tree("com.example.app", rows))
    }

    /// 案内した書き方は、値が付いた後の要素にも当たる
    func testTheSuggestedPrefixSurvivesTheValue() throws {
        let text = note([("clickable", "所要: ", nil), ("button", "料金： ", nil)])
        XCTAssertTrue(text.contains("\"所要: \", \"料金： \""), text)
        XCTAssertTrue(text.contains("所要:* / 料金：*"), text)
        let later = tree("com.example.app", [("clickable", "所要: 52 分", nil)])
        XCTAssertEqual(try MCPServer.resolveSelectorTarget("所要:*", in: later, isAndroid: true, inferring: false).element.ref, 1)
    }

    /// 値がある・空白で終わらない見出し・id で指せる・押せない・別の要素に当たる書き方は黙る
    func testItStaysSilentForOtherLabels() {
        XCTAssertEqual(note([("clickable", "所要: 52 分", nil), ("button", "氏名:", nil), ("button", "次へ ", nil), ("button", ": ", nil)]), "")
        XCTAssertEqual(note([("clickable", "所要: ", "btn_time")]), "")
        XCTAssertEqual(note([("staticText", "所要: ", nil), ("other", "所要: ", nil)]), "")
        XCTAssertEqual(note([("clickable", "所要: 3 分", nil), ("clickable", "所要: ", nil)]), "")
    }

    /// 同じ id が並ぶ行は id で指せないので言う。切って印字される長いラベルは黙る(truncatedLabelNote の持ち分)
    func testRepeatedIDsAreListedAndLongLabelsAreNot() {
        XCTAssertTrue(note([("button", "所要: ", "row"), ("button", "料金: 5 円", "row")]).contains("所要:*"))
        XCTAssertEqual(note([("button", String(repeating: "長", count: SnapshotRenderer.labelDisplayLimit) + ": ", nil)]), "")
    }

    func testAtMostThreeLabelsAreListed() {
        let rows = ["甲", "乙", "丙", "丁"].map { (type: "clickable", label: Optional("\($0): "), id: String?.none) }
        XCTAssertTrue(note(rows).contains("甲:* / 乙:* / 丙:*\n"), note(rows))
        let short = MCPServer.unfilledLabelNote(tree("com.example.app", rows), abbreviated: true)
        XCTAssertTrue(short.contains("甲:* / 乙:* / 丙:*"), short)
        XCTAssertLessThan(short.utf8.count, note(rows).utf8.count)
    }
}
