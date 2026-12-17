// ft_launch resume: true(activate without terminating)。
//
// AppDriver.activate(bundleID:) は実装済み(BridgeClient → POST /session LaunchRequest(activate:
// true)・ランナー・Android も)だったが MCP は一度も呼んでいなかった。inapp-boost モード(in-app ブリッジ)は
// activate に override が無く AppDriver の既定実装(= launch)へ落ちる。MCP の inapp-boost は
// XCUITest で前面へ出して向け直す(`resumeOnInAppBoost`)ので、in-app 単独の構成は作らない。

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

    /// **resume: true は activate を撃つ**(launch ではない)。既定のモード(差し替えドライバは
    /// xcuitest を名乗る)なので拒否されない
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
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        XCTAssertEqual(driver.calls, ["launch(com.example.app)"])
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

    /// **bridge = inapp だが合成ドライバでない(差し替え)ときの resume**: `resumeOnInAppBoost` の「自アプリの合成でなければ
    /// activate するだけ」の枝。合成ドライバの本体(XCUITest で前面へ→in-app の応答を待つ→attach)は実ブリッジが要るので
    /// デバイス実行で確かめる。応答は inapp-boost の注意書きを持つ
    func testResumeWithANonCompositeDriverOnInAppBridgeActivatesAndCarriesTheCaution() async throws {
        server.bridges[key] = "inapp"
        let result = try await server.call(
            tool: "ft_launch", args: ["bundleId": "com.example.app", "resume": true])
        XCTAssertEqual(driver.calls, ["activate(com.example.app)"], "起動し直してはいけない")
        let message = try XCTUnwrap(result.first?["text"] as? String)
        XCTAssertTrue(message.contains(MCPServer.inAppBoostCaution), message)
    }

    /// 起動の記録に実際のブリッジのモードが付く(inapp-boost の手を下書きから外す印)
    func testLaunchEntryIsTaggedWithTheActualMode() async throws {
        server.bridges[key] = "inapp"
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        XCTAssertEqual(server.interactions.entries.last?.iosMode, "inapp-boost")
        server.bridges[key] = "xcuitest"
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        XCTAssertEqual(server.interactions.entries.last?.iosMode, "xcuitest")
    }
}
