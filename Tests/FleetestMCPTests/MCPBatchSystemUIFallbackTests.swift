// ft_batch の手がシステムアラート(SpringBoard)のボタンも文字で引けること。
// DSL の xcuitest モードは fallbackDriver に SystemUIDriver を渡す(ScenarioRunnerMain)ので `tap '許可しない'` が通るが、
// ft_batch は渡しておらず同じ行が「見つからない」で止まった(Apple マップの起動直後の位置情報のアラート)。

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPBatchSystemUIFallbackTests: XCTestCase {
    /// XCUITest のセッションだけ繋いだポートへ向ける(in-app のポートは SpringBoard を読めない・未接続は向けない)
    func testFallbackPortOnlyForXCUITestSessions() {
        XCTAssertEqual(MCPServer.systemUIFallbackPort(bridge: "xcuitest", connectedPort: 8100), 8100)
        XCTAssertNil(MCPServer.systemUIFallbackPort(bridge: "inapp", connectedPort: 8100))
        XCTAssertNil(MCPServer.systemUIFallbackPort(bridge: "android", connectedPort: 8100))
        XCTAssertNil(MCPServer.systemUIFallbackPort(bridge: nil, connectedPort: 8100))
        XCTAssertNil(MCPServer.systemUIFallbackPort(bridge: "xcuitest", connectedPort: nil))
    }

    /// ft_batch の StepExecutor が予備のドライバを受け取っている(外すとシステムアラートの手が黙って外れに戻る)ソース走査
    func testBatchExecutorReceivesTheSystemUIFallback() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/fleetest-mcp/MCPServer+Batch.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(source.contains("StepExecutor(driver: batchDriver, fallbackDriver: systemUIFallbackDriver(args, isAndroid: isAndroid)"),
                      "ft_batch は DSL の xcuitest モードと同じく SpringBoard 参照のドライバを fallbackDriver に渡す")
    }
}

/// ft_batch の押した手の行に、押した要素と点(`tap-point-stack` の足跡)を添える測る口
final class MCPBatchPressedPointNoteTests: XCTestCase {
    func testNamesTargetPointAndTopmostElement() {
        let trace = [StepTraceEntry(stage: "tap-point-stack",
                                    facts: ["target": "button \"経路\"", "point": "201,640", "n": "3",
                                            "c1": "other #VKPointFeature (180,620 40x40)"])]
        XCTAssertEqual(MCPServer.pressedPointNote(trace),
                       " (pressed button \"経路\" at 201,640; topmost other element there: other #VKPointFeature (180,620 40x40))")
    }

    func testOmitsTopmostWhenNothingElseIsAtThePoint() {
        let trace = [StepTraceEntry(stage: "tap-point-stack", facts: ["target": "#ok", "point": "10,20", "n": "0"])]
        XCTAssertEqual(MCPServer.pressedPointNote(trace), " (pressed #ok at 10,20)")
    }

    /// 足跡が無い押し方では何も足さない(別の段の足跡を読まない)
    func testNothingWithoutTheTapPointTrace() {
        XCTAssertNil(MCPServer.pressedPointNote([]))
        XCTAssertNil(MCPServer.pressedPointNote([StepTraceEntry(stage: "container-outside", facts: ["target": "#a", "point": "1,2"])]))
    }
}
