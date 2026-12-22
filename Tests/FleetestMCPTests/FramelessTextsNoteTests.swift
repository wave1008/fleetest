// framelessTextsNote(XCUITest ランナーの申告 `framelessTexts` = 大きさ0で出る文字。Apple マップの運賃で実測)。
// コーパスに置けない(NoteCoverageTests.knownSilent の当該コメント)ので両方向と、ref の世代を跨いだ
// 容器の付け替え(remapped)をここで固定する。

import XCTest
import FTCore
@testable import fleetest_mcp

final class FramelessTextsNoteTests: XCTestCase {

    private func card(ref: Int, id: String) -> ElementInfo {
        ElementInfo(ref: ref, type: "Button", identifier: id, label: "route", value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: 300, width: 390, height: 120), depth: 2)
    }

    private func snapshot(_ elements: [ElementInfo], frameless: [FramelessText]?) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.apple.Maps",
                         screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                         elements: elements, truncatedCount: 0, framelessTexts: frameless)
    }

    func testNamesEachTextWithItsContainer() {
        let note = MCPServer.framelessTextsNote(snapshot(
            [card(ref: 5, id: "route_a")],
            frameless: [FramelessText(label: "¥715\u{00a0}", containerRef: 5),
                        FramelessText(label: "¥1,475", containerRef: nil)]))
        XCTAssertTrue(note.hasPrefix("note: 2 text(s) are exposed with no position"), note)
        XCTAssertTrue(note.contains("\"¥715\" (inside [5] "), note)
        XCTAssertTrue(note.contains("#route_a"), note)
        XCTAssertTrue(note.contains("\"¥1,475\""), note)
        XCTAssertFalse(note.contains("stops listing"), note)
    }

    /// 上限に達した申告は「まだあるかもしれない」と言う(ランナーは上限を超えた分を送らず、超えたかどうかも送らない)
    func testSaysTheListIsCappedAtTheBridgeLimit() {
        let texts = (0..<BridgeAPI.maxFramelessTexts).map { FramelessText(label: "t\($0)", containerRef: nil) }
        let note = MCPServer.framelessTextsNote(snapshot([], frameless: texts))
        XCTAssertTrue(note.contains("(the bridge stops listing at \(BridgeAPI.maxFramelessTexts), so there may be more)"), note)
    }

    /// 陰性: 申告の無い木・空の申告では黙る
    func testStaysSilentWithoutADeclaration() {
        XCTAssertEqual(MCPServer.framelessTextsNote(snapshot([card(ref: 1, id: "x")], frameless: nil)), "")
        XCTAssertEqual(MCPServer.framelessTextsNote(snapshot([card(ref: 1, id: "x")], frameless: [])), "")
    }

    func testDecodesAndRoundTripsTheField() throws {
        let original = snapshot([card(ref: 3, id: "c")], frameless: [FramelessText(label: "¥715", containerRef: 3)])
        let decoded = try JSONDecoder().decode(SnapshotResponse.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded.framelessTexts, [FramelessText(label: "¥715", containerRef: 3)])
        let absent = try JSONDecoder().decode(SnapshotResponse.self, from: JSONEncoder().encode(
            snapshot([card(ref: 3, id: "c")], frameless: nil)))
        XCTAssertNil(absent.framelessTexts)
    }

    /// 2世代目の木(ref に base が掛かる)でも、注記が名指す容器の ref は一覧の ref と一致する
    func testContainerRefFollowsTheSessionGeneration() async throws {
        let driver = FakeDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        driver.snapshotResponse = snapshot([card(ref: 1, id: "first")], frameless: nil)
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        driver.snapshotResponse = snapshot([card(ref: 1, id: "route_a")],
                                           frameless: [FramelessText(label: "¥715", containerRef: 1)])
        let text = try await server.call(tool: "ft_snapshot", args: [:])
            .compactMap { $0["text"] as? String }.joined(separator: "\n")
        XCTAssertTrue(text.contains("[3] button \"route\" id=route_a"), text)
        XCTAssertTrue(text.contains("\"¥715\" (inside [3] "), "容器の ref も世代の base に揃えること: \(text)")
    }

    // MARK: - waitFor との関係

    /// ラベルの式は位置の無い文字に当たる。`#id`・`.type` だけ・容器を絞った式・一致しないラベルは当たらない
    func testOnlyALabelSelectorMatchesAFramelessText() {
        let tree = snapshot([card(ref: 5, id: "route_a")], frameless: [FramelessText(label: "¥715", containerRef: 5)])
        XCTAssertEqual(MCPServer.framelessMatch("*¥*", in: tree)?.label, "¥715")
        XCTAssertEqual(MCPServer.framelessMatch("#fare||¥715", in: tree)?.label, "¥715")
        for miss in ["#fare", ".staticText", "¥7", "*円*", "#route_a >> *¥*"] {
            XCTAssertNil(MCPServer.framelessMatch(miss, in: tree), miss)
        }
        XCTAssertNil(MCPServer.framelessMatch("*¥*", in: snapshot([], frameless: nil)))
    }

    /// **見つかった扱いにはしない**(シナリオの exist と割れる)。待ちの止め方は普通の外れと同じ
    func testAFramelessMatchIsNotCountedAsFound() async throws {
        let tree = snapshot([card(ref: 5, id: "route_a")], frameless: [FramelessText(label: "¥715", containerRef: 5)])
        let driver = FakeDriver()
        driver.snapshotResponse = tree
        let waited = try await MCPServer.waitFor("*¥*", driver: driver, before: nil, first: snapshot([], frameless: nil), seconds: 8)
        XCTAssertFalse(waited.found)
        XCTAssertNotNil(waited.quietStopAfter)
        let headline = MCPServer.waitMissHeadline("*¥*", in: waited.snapshot, seconds: 8, quietStopAfter: waited.quietStopAfter,
                                                  alertStopAfter: nil, canWaitForChange: true)
        XCTAssertTrue(headline.contains("has no position: \"¥715\" (inside [5] "), headline)
        XCTAssertTrue(headline.contains("because the screen had stopped changing"), headline)
        XCTAssertFalse(headline.contains("did not appear"), headline)
    }

    /// 見出しと食い違う案内(下へスクロール・似たラベルは無い)を足さず、1回だけの説明も使わない
    /// (ft_snapshot・操作の snapshotAfter・ft_batch の3つの口)
    func testTheFramelessMissCarriesNoContradictingHint() async throws {
        let calls: [(String, [String: Any])] = [
            ("ft_snapshot", ["waitFor": "*¥*", "waitSeconds": 1.0]),
            ("ft_tap", ["selector": "#route_a", "snapshotAfter": true, "waitFor": "*¥*", "waitSeconds": 1.0]),
            ("ft_batch", ["steps": "tap '#route_a'", "waitFor": "*¥*", "waitSeconds": 1.0]),
        ]
        for (tool, args) in calls {
            let driver = FakeDriver()
            driver.foregroundBundleID = "com.example.app"
            driver.snapshotResponse = snapshot([card(ref: 5, id: "route_a")], frameless: nil)
            let shown = snapshot([card(ref: 5, id: "route_a")], frameless: [FramelessText(label: "¥715", containerRef: 5)])
            if tool == "ft_snapshot" { driver.snapshotResponse = shown } else {
                driver.onTapThrowing = { [weak driver] in driver?.snapshotResponse = shown }
            }
            let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
            let text = try await server.call(tool: tool, args: args).compactMap { $0["text"] as? String }.joined(separator: "\n")
            XCTAssertTrue(text.contains("has no position"), "\(tool): \(text)")
            XCTAssertFalse(text.contains("ft_scroll_to (it searches"), "\(tool): \(text)")
            XCTAssertFalse(text.contains("no label contains"), "\(tool): \(text)")
            XCTAssertFalse(text.contains("identical to the one before the action"), "\(tool): \(text)")
            XCTAssertTrue(server.firstTime("waitMissExplained"), tool)
        }
    }

    /// 1回だけ位置なしで載り、次の読みで要素になった文字は、普通に見つかる
    func testATextThatGainsAPositionIsFound() async throws {
        let first = snapshot([card(ref: 5, id: "route_a")], frameless: nil)
        let blip = snapshot([card(ref: 5, id: "route_a")], frameless: [FramelessText(label: "¥715", containerRef: 5)])
        let shown = snapshot([ElementInfo(ref: 6, type: "staticText", identifier: nil, label: "¥715", value: nil, placeholder: nil,
                                          enabled: true, frame: FTRect(x: 20, y: 320, width: 60, height: 20), depth: 3)], frameless: nil)
        let driver = FakeDriver()
        driver.scriptedSnapshots = [blip, shown]
        let waited = try await MCPServer.waitFor("*¥*", driver: driver, before: nil, first: first, seconds: 5)
        XCTAssertTrue(waited.found)
    }

    /// 本当に無いときは今までどおり「現れなかった」
    func testAPlainMissStillSaysItDidNotAppear() {
        let headline = MCPServer.waitMissHeadline("*¥*", in: snapshot([], frameless: [FramelessText(label: "8分", containerRef: nil)]),
                                                  seconds: 5, quietStopAfter: nil, alertStopAfter: nil, canWaitForChange: true)
        XCTAssertTrue(headline.contains("did not appear within"), headline)
    }

    /// アラートで止まった回は、位置の無い文字があってもアラートの方を言う(先に閉じないと何も進まない)
    func testAnAlertStopIsSaidEvenWithAFramelessMatch() {
        let headline = MCPServer.waitMissHeadline("*¥*", in: snapshot([], frameless: [FramelessText(label: "¥715", containerRef: nil)]),
                                                  seconds: 5, quietStopAfter: nil, alertStopAfter: 0.6, canWaitForChange: true)
        XCTAssertTrue(headline.contains("an alert came up in front of the app"), headline)
        XCTAssertFalse(headline.contains("has no position"), headline)
    }
}
