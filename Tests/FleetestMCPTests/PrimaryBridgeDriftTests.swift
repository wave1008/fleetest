// MN-51.10(2026-09-25): キャッシュ命中では主(primary)ポートのブリッジも確かめる。`deviceIdentityChanged` は udid しか見ず、
// ref を使う呼び出し(`usesRememberedDeviceState`)にしか効かないので、ref を使わない
// `ft_terminate` のような呼び出しでは効かせようがない。同じ udid のまま run のたびの起動し直しで
// ブリッジ(xcuitest ⇄ inapp)だけが入れ替わった形を見逃し、その bridge には無い操作
// (in-app には /terminate が無い)を撃って 501、逆向きなら別の ref 体系へ黙って撃つ。
//
// 判定そのもの(`FTCore.BridgeIdentityCheck.hybridFallbackDrift`)と probe の配線
// (`FTBridgeClient.HybridFallbackIdentity.drifted`)は MCP とライブ操作(api live serve)の
// 共有部品なので、それぞれ Tests/FTCoreTests・Tests/FTBridgeClientTests 側で固定する。
// ここで見るのは **MCP のキャッシュ配線**(no-op・両経路での呼び出し・
// `primaryBridgeOutcome` の拒否/黙って作り直し/**differentDevice はrefの有無を問わず拒否**の振り分け)だけ。

import XCTest
@testable import fleetest_mcp
import FTCore

final class PrimaryBridgeDriftTests: XCTestCase {

    private let key = "direct:ios:8123:"

    // MARK: - I/O 込みの入口。材料が欠けていれば撃たずに false(不明を「変わった」と読まない)

    /// MN-51.10: primary の port/udid/bridge のどれかが無ければ撃たずに .none
    /// (`connectedPorts`/`udids`/`bridges` は Android のキーには揃わないので、
    /// この no-op が Android の呼び出しを毎回 probe しないことも兼ねて守る)
    func testPrimaryBridgeDriftIsNoOpWithoutAllThreeOfPortUDIDBridge() async {
        let server = MCPServer()
        server.connectedPorts[key] = 8123
        server.udids[key] = "SIM-1"
        // bridges[key] を書かない

        let drift = await server.primaryBridgeDrift(key)

        XCTAssertEqual(drift, .none, "bridge を覚えていないのに判定を撃った")
    }

    // MARK: - primaryBridgeOutcome(MN-51.10。純粋関数): drift していなければ現状維持、
    // sameDeviceBridgeChanged は「記憶に依る呼び出しだけ拒否・依らなければ黙って作り直し」、
    // differentDevice は ref の有無を問わず常に拒否

    /// profile は台を名指す(udid と併用できない)ので、ポートが別の台へ移っていてもプロファイルの台へ解き直す。
    /// 名指しの無い呼び出し(port だけ・記憶だけ)は今まで通り断る
    func testProfileCountsAsNamingTheDeviceButPortAloneDoesNot() {
        XCTAssertTrue(MCPServer.callerNamesDevice(["profile": "duo-device", "project": "p"]))
        XCTAssertTrue(MCPServer.callerNamesDevice(["udid": "SIM-1"]))
        XCTAssertFalse(MCPServer.callerNamesDevice(["port": 8123]))
        XCTAssertFalse(MCPServer.callerNamesDevice(["profile": "", "udid": ""]))
        XCTAssertFalse(MCPServer.callerNamesDevice([:]))
    }

    func testPrimaryBridgeOutcomeIsUnchangedWithoutDrift() {
        let outcome = MCPServer.primaryBridgeOutcome(
            drift: .none, usesRememberedDeviceState: true, port: 8123, expectedBridge: "xcuitest",
            expectedUDID: "SIM-1", callerNamedUDID: false)
        XCTAssertEqual(outcome, .unchanged)
    }

    /// **本命**: ref を使わない呼び出し(`ft_terminate` の実測)は同じ機のブリッジだけが
    /// 変わっていても黙って作り直させる —— 拒否して「撮り直せ」と言う理由が無い
    /// (その call 自身が新しいドライバで正しく処理される)
    func testPrimaryBridgeOutcomeRebuildsSilentlyWhenTheCallDoesNotUseRememberedState() {
        let outcome = MCPServer.primaryBridgeOutcome(
            drift: .sameDeviceBridgeChanged, usesRememberedDeviceState: false, port: 8123,
            expectedBridge: "xcuitest", expectedUDID: "SIM-1", callerNamedUDID: false)
        XCTAssertEqual(outcome, .rebuildSilently)
    }

    /// ref を使う呼び出しは同じ機のブリッジの入れ替わりだけでも拒否する(ref は旧ブリッジのものなので無効)
    func testPrimaryBridgeOutcomeRefusesWhenTheCallUsesRememberedState() {
        let outcome = MCPServer.primaryBridgeOutcome(
            drift: .sameDeviceBridgeChanged, usesRememberedDeviceState: true, port: 8123,
            expectedBridge: "xcuitest", expectedUDID: "SIM-1", callerNamedUDID: false)
        guard case .refuse(let message) = outcome else {
            return XCTFail("記憶に依る呼び出しは拒否のはず: \(outcome)")
        }
        XCTAssertTrue(message.contains("8123"), message)
        XCTAssertTrue(message.contains("xcuitest"), message)
        XCTAssertTrue(message.contains("ft_snapshot"), message)
    }

    /// **本題**: ポートの中身が別のデバイスに替わった(differentDevice)なら、ref を使わない
    /// 呼び出しでも黙って作り直さず断る —— 別の実体を黙って操作し続けさせない
    func testPrimaryBridgeOutcomeRefusesDifferentDeviceEvenWithoutRememberedState() {
        let outcome = MCPServer.primaryBridgeOutcome(
            drift: .differentDevice, usesRememberedDeviceState: false, port: 8123,
            expectedBridge: "xcuitest", expectedUDID: "SIM-1", callerNamedUDID: false)
        guard case .refuse(let message) = outcome else {
            return XCTFail("別の台に替わっていたら ref の有無を問わず拒否のはず: \(outcome)")
        }
        XCTAssertTrue(message.contains("8123"), message)
        XCTAssertTrue(message.contains("SIM-1"), message)
    }

    /// ref を使う呼び出しも同様に differentDevice で拒否する
    func testPrimaryBridgeOutcomeRefusesDifferentDeviceWithRememberedState() {
        let outcome = MCPServer.primaryBridgeOutcome(
            drift: .differentDevice, usesRememberedDeviceState: true, port: 8123,
            expectedBridge: "xcuitest", expectedUDID: "SIM-1", callerNamedUDID: false)
        guard case .refuse = outcome else {
            return XCTFail("別の台に替わっていたら拒否のはず: \(outcome)")
        }
    }

    /// 呼び手が udid を明示したら(記憶の補完は port しか書かない)今そのポートのデバイスへの同意なので作り直す。
    /// これが無いと断り続けて抜けられない
    func testPrimaryBridgeOutcomeRebuildsDifferentDeviceWhenTheCallerNamedAUDID() {
        let outcome = MCPServer.primaryBridgeOutcome(
            drift: .differentDevice, usesRememberedDeviceState: false, port: 8123,
            expectedBridge: "xcuitest", expectedUDID: "SIM-1", callerNamedUDID: true)
        XCTAssertEqual(outcome, .rebuildSilently)
    }

    // MARK: - primaryBridgeCheck(I/O 込みの入口): 材料が無ければ .unchanged で、
    // forgetDeviceState は呼ばない(既存の記憶を無用に捨てない)

    func testPrimaryBridgeCheckIsUnchangedAndKeepsStateWithoutMaterial() async {
        let server = MCPServer()
        server.launchedBundleIDs[key] = "com.example.app"  // primaryBridgeDrift には無関係の記憶が残っていること

        let outcome = await server.primaryBridgeCheck(key, args: [:])

        XCTAssertEqual(outcome, .unchanged)
        XCTAssertEqual(server.launchedBundleIDs[key], "com.example.app", "材料が無いのに forgetDeviceState を呼んだ")
    }

    // MARK: - 配線: 両方のキャッシュ命中(profile 経路・直接ポート経路)が確認を呼ぶこと
    // (DeviceStateInvalidationTests.testEveryDriverCacheHitVerifiesDeviceIdentity と対)

    func testEveryDriverCacheHitAlsoChecksThePrimaryBridge() throws {
        let source = try String(contentsOf: Self.driverSourceURL(), encoding: .utf8)
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var hits = 0
        for (index, line) in lines.enumerated() where line.contains("if let cached = drivers[key]") {
            hits += 1
            let window = lines[index..<min(index + 30, lines.count)].joined(separator: "\n")
            XCTAssertTrue(window.contains("primaryBridgeCheck"),
                          "\(index + 1) 行目のキャッシュ命中がブリッジの入れ替わりを"
                          + "確かめていない —— MN-51.10 と同じ穴(udid だけ・ref を使う呼び出しだけ)が残る")
        }
        XCTAssertEqual(hits, 2, "キャッシュ命中の箇所数が変わった(実測 \(hits))。増えたなら確認も入れる")
    }

    private static func driverSourceURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest-mcp/MCPServer+Driver.swift")
    }
}
