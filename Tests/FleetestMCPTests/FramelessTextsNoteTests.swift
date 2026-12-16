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
}
