// ft_launch resume: true(activate without terminating)。
//
// MCP の iOS は常に XCUITest(DR-363)なので、activate は BridgeClient → POST /session LaunchRequest(activate: true)で届く
// (Android も同じ形)。in-app ブリッジの activate は AppDriver の既定実装(= launch)へ落ちるので、resume には使えない。

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPLaunchResumeTests: XCTestCase {
    private var driver: FakeDriver!
    private var server: MCPServer!
    private let key = MCPServer.sessionKey([:])

    override func setUp() {
        super.setUp()
        driver = FakeDriver()
        let fake = driver!
        server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
    }

    /// **resume: true は activate を撃つ**(launch ではない)。差し替えドライバは xcuitest を名乗る
    func testResumeCallsActivateNotLaunch() async throws {
        let result = try await server.call(
            tool: "ft_launch", args: ["bundleId": "com.example.app", "resume": true])
        XCTAssertEqual(driver.calls, ["activate(com.example.app)"])
        let message = try XCTUnwrap(result.first?["text"] as? String)
        // 偽ドライバの宛先(udid / serial なし)では走っていたかを確かめられない = 断定しない文言(3通りの文言は SessionToolGuardsTests)
        XCTAssertEqual(message, MCPServer.resumeSummary(bundleID: "com.example.app", wasRunning: nil))
    }

    /// resume を付けなければ従来どおり launch(退行が無いこと)
    func testWithoutResumeStillCallsLaunch() async throws {
        let result = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        XCTAssertEqual(driver.calls, ["launch(com.example.app)"])
        // 起動の応答の末尾に「次はまとめるか」の1行が付く(呼び出しの経路を通して。DR-357)
        // (最後は call が足す所要時間の行なので、要素のどれかで見る)
        XCTAssertTrue(result.contains { $0["text"] as? String == MCPServer.batchHintAfterLaunch }, "\(result)")
    }

    /// resume でも launchedBundleIDs は更新される(以後の switchedAppNote 判定の基準)
    func testResumeUpdatesLaunchedBundleIDs() async throws {
        _ = try await server.call(
            tool: "ft_launch", args: ["bundleId": "com.example.app", "resume": true])
        XCTAssertEqual(server.launchedBundleIDs[key], "com.example.app")
    }

    /// **springboard の扱いは resume でも変わらない** —— アラートを読みに行く正規の経路なので
    /// systemAlertProbePending を立てない
    func testSpringboardRuleIsUnchangedForResume() async throws {
        _ = try await server.call(
            tool: "ft_launch", args: ["bundleId": "com.apple.springboard", "resume": true])
        XCTAssertEqual(driver.calls, ["activate(com.apple.springboard)"])
        XCTAssertFalse(server.systemAlertProbePending.contains(key))
    }
}
