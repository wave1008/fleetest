// **MCP の iOS のモードは ft_launch の iosMode だけで決まる**ことを固定する(初回の省略は inapp-boost・以後の省略は引き継ぎ・
// 他のツールは断る)。決め方は純粋関数 `IOSModeDecision` の表で、組み立ての配線(profile 供給のモード・inapp-boost の構成を
// 作る場所)はソースで固定する。
//
// **実ブリッジに触らない**: iosDriver / ExploreDriverResolver は XCUIBridgeResolver でブリッジを探し、無ければ
// 起動まで試みる(ユニットテストから手元のデバイスを動かしうる)。実際の注入・巻き戻しはデバイス実行で確かめる。

import XCTest
import FTCore
import FTBridgeClient
@testable import fleetest_mcp

final class MCPBridgeFollowingTests: XCTestCase {

    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// コメントを落としたコード行(doc コメントや経緯の説明に型名が出ても数えない)
    private func code(_ relativePath: String) throws -> String {
        try String(contentsOf: Self.repoRoot.appendingPathComponent(relativePath), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> Substring in
                let trimmed = line.drop { $0 == " " }
                return trimmed.hasPrefix("//") ? "" : line
            }
            .joined(separator: "\n")
    }

    /// **inapp-boost の構成(InAppDriver / ハイブリッド合成)を作る場所は決まっている**: MCPServer+Driver.swift の
    /// 素の経路(XCUITest = iosDriver)に無く、ExploreDriverResolver では inapp-boost モードの条件の内側にだけ在る。
    /// 変異: Driver.swift に合成を戻す / 条件を外すと落ちる
    func testInAppBoostCompositionOnlyWhereTheModeAsksForIt() throws {
        let driverSource = try code("Sources/fleetest-mcp/MCPServer+Driver.swift")
        for forbidden in ["InAppDriver(", "HybridFallbackDriver(", "HybridDriverComposition."] {
            XCTAssertFalse(driverSource.contains(forbidden), "MCPServer+Driver.swift が \(forbidden) を組んでいる(組む場所は MCPServer+IOSMode.swift)")
        }
        let resolver = try code("Sources/FTBridgeClient/ExploreDriverResolver.swift")
        let guardRange = try XCTUnwrap(resolver.range(of: "if mode == IOSMode.inappBoost"), "inapp-boost モードの条件が無い")
        let composeRange = try XCTUnwrap(resolver.range(of: "HybridDriverComposition.inAppFirst("))
        XCTAssertLessThan(guardRange.lowerBound, composeRange.lowerBound, "合成が inapp-boost モードの条件より前に在る")
        let mode = try code("Sources/fleetest-mcp/MCPServer+IOSMode.swift")
        XCTAssertTrue(mode.contains("HybridDriverComposition.inAppFirst("), "profile 供給の inapp-boost の構成が無い")
    }

    /// **profile 経路の供給モードは呼び手が渡す**(ft_run_scenario は常に xcuitest・直接操作は ft_launch の設定)。
    /// プロファイルの mode は使わない
    func testProfileProvisioningTakesTheModeFromTheCaller() throws {
        let source = try code("Sources/fleetest-mcp/MCPServer+Dispatch.swift")
        XCTAssertTrue(source.contains("requested: mode") && source.contains("spec.mode = suppliedMode"), "供給のモードを呼び手の引数にしていない")
        XCTAssertFalse(source.contains("spec.mode = \"xcuitest\""), "モードを固定している")
        XCTAssertTrue(source.contains("devices: [(device.name, spec)]"), "差し替えた spec を供給へ渡していない")
        let scenario = try code("Sources/fleetest-mcp/MCPServer+ScenarioTools.swift")
        XCTAssertTrue(scenario.contains("mode: IOSMode.xcuitest"), "ft_run_scenario が xcuitest を渡していない")
        let driver = try code("Sources/fleetest-mcp/MCPServer+Driver.swift")
        XCTAssertTrue(driver.contains("mode: modeSetting?.mode ?? IOSMode.xcuitest"), "ft_launch の前は xcuitest で供給する")
    }

    // MARK: - モードの決め方(純粋関数の表)

    private typealias D = IOSModeDecision

    private func decide(_ requested: String?, _ previous: IOSModeSetting?,
                        _ availability: D.Availability = .available) -> D.Result {
        D.decide(requested: requested, previous: previous, availability: availability)
    }

    func testFirstLaunchDefaultsToInAppBoost() {
        let result = decide(nil, nil)
        XCTAssertEqual(result.setting, IOSModeSetting(mode: "inapp-boost", explicit: false, fallbackReason: nil))
        XCTAssertEqual(result.runMode, "inapp-boost")
        XCTAssertNil(result.switchedFrom)
        XCTAssertNil(result.refusal)
    }

    func testOmittedLaunchInheritsThePreviousModeAndItsOrigin() {
        let explicit = IOSModeSetting(mode: "xcuitest", explicit: true, fallbackReason: nil)
        let result = decide(nil, explicit)
        XCTAssertEqual(result.setting, explicit)
        XCTAssertEqual(result.runMode, "xcuitest")
        XCTAssertNil(result.switchedFrom)
        // 既定の inapp-boost の引き継ぎは既定のまま
        XCTAssertFalse(decide(nil, IOSModeSetting(mode: "inapp-boost", explicit: false, fallbackReason: nil)).setting.explicit)
    }

    func testExplicitDifferentModeSwitchesAndSaysFrom() {
        let result = decide("xcuitest", IOSModeSetting(mode: "inapp-boost", explicit: false, fallbackReason: nil))
        XCTAssertEqual(result.setting.mode, "xcuitest")
        XCTAssertTrue(result.setting.explicit)
        XCTAssertEqual(result.switchedFrom, "inapp-boost")
        // 同じモードの明示は切り替えではない(印だけ明示に変わる)
        let same = decide("inapp-boost", IOSModeSetting(mode: "inapp-boost", explicit: false, fallbackReason: nil))
        XCTAssertNil(same.switchedFrom)
        XCTAssertTrue(same.setting.explicit)
        // 初回の明示も切り替えではない
        XCTAssertNil(decide("xcuitest", nil).switchedFrom)
    }

    /// 引き継いだ明示(前回 iosMode で決めた inapp-boost)も明示として扱う: 組めなければ断る(「既定」と言って黙って続けない)
    func testInheritedExplicitInAppBoostRefusesWhenUnavailable() {
        let previous = IOSModeSetting(mode: "inapp-boost", explicit: true, fallbackReason: nil)
        let result = decide(nil, previous, .unavailable("only a booted Simulator can be injected without a profile"))
        XCTAssertNotNil(result.refusal)
        XCTAssertNil(result.fallbackReason)
        XCTAssertTrue(result.setting.explicit)
    }

    func testModeSwitchedNoteClaimsDiscardOnlyWhenSomethingWasDiscarded() {
        XCTAssertTrue(MCPServer.modeSwitchedNote(from: "a", to: "b", discardedState: true).contains("discarded"))
        XCTAssertFalse(MCPServer.modeSwitchedNote(from: "a", to: "b", discardedState: false).contains("discarded"))
    }

    /// 組めない inapp-boost: 既定なら XCUITest で続けて理由を言う(設定は inapp-boost のまま)・明示なら断る
    func testUnavailableInAppBoostFallsBackWhenDefaultAndRefusesWhenExplicit() {
        let unavailable = D.Availability.unavailable("a physical device needs a profile")
        let fallback = decide(nil, nil, unavailable)
        XCTAssertEqual(fallback.runMode, "xcuitest")
        XCTAssertEqual(fallback.setting.mode, "inapp-boost")
        XCTAssertEqual(fallback.fallbackReason, "a physical device needs a profile")
        XCTAssertNil(fallback.refusal)
        // 引き継ぎの既定も同じ(前回が既定の inapp-boost)
        XCTAssertNotNil(decide(nil, IOSModeSetting(mode: "inapp-boost", explicit: false, fallbackReason: nil), unavailable).fallbackReason)
        let refused = decide("inapp-boost", nil, unavailable)
        XCTAssertNotNil(refused.refusal)
        XCTAssertTrue(refused.refusal?.contains("a physical device needs a profile") == true, "\(refused.refusal ?? "")")
        // xcuitest は組めないことがない
        XCTAssertNil(decide("xcuitest", nil, unavailable).refusal)
        XCTAssertNil(decide("xcuitest", nil, unavailable).fallbackReason)
    }

    // MARK: - 他のツールは iosMode を受けない

    func testEveryToolButLaunchRefusesIOSMode() throws {
        for definition in MCPServer.toolDefinitions {
            let tool = try XCTUnwrap(definition["name"] as? String)
            let refusal = MCPServer.iosModeOnOtherToolRefusal(tool: tool, args: ["iosMode": "xcuitest"])
            if tool == "ft_launch" {
                XCTAssertNil(refusal)
            } else {
                XCTAssertTrue(refusal?.contains("ft_launch") == true, "\(tool): \(refusal ?? "nil")")
            }
        }
        XCTAssertNil(MCPServer.iosModeOnOtherToolRefusal(tool: "ft_tap", args: [:]))
    }

    /// 入口で断る(デバイスの駆動に入る前)。ft_snapshot のように読むだけのツールも断る
    func testCallRefusesIOSModeOnOtherToolsBeforeDriving() async {
        let drove = LockedValue(false)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in drove.value = true; return FakeDriver() },
                               recordSnapshot: { _, _, _ in })
        for tool in ["ft_tap", "ft_snapshot", "ft_status"] {
            do {
                _ = try await server.call(tool: tool, args: ["iosMode": "xcuitest"])
                XCTFail("\(tool) が iosMode を受けた")
            } catch {
                XCTAssertTrue("\(error)".contains("ft_launch"), "\(tool): \(error)")
            }
        }
        XCTAssertFalse(drove.value, "断る前にドライバを作った")
    }

    func testLaunchSchemaOffersExactlyTheTwoModes() throws {
        let launch = try XCTUnwrap(MCPServer.toolDefinitions.first { $0["name"] as? String == "ft_launch" })
        let schema = try XCTUnwrap(launch["inputSchema"] as? [String: Any])
        let properties = try XCTUnwrap(schema["properties"] as? [String: Any])
        let iosMode = try XCTUnwrap(properties["iosMode"] as? [String: Any])
        XCTAssertEqual(iosMode["enum"] as? [String], ["inapp-boost", "xcuitest"])
        XCTAssertNotNil(MCPServer.enumValueRefusal(tool: "ft_launch", args: ["iosMode": "boost"]))
    }

    // MARK: - 巻き戻し・台帳の再利用

    private func status(bridge: String, bundle: String, udid: String?) -> StatusResponse {
        StatusResponse(ready: true, device: "iPhone", osVersion: "27.0", sessionBundleID: bundle,
                       bridge: bridge, udid: udid)
    }

    /// 台帳のポートは、使っているのが自分だと言えるときだけ使い回す(台帳は古いまま残りポートは端末をまたいで再利用される)
    func testLedgerPortIsReusedOnlyWhenItIsVerifiablyOurs() {
        let reuse = MCPServer.ledgerPortIsReusable
        XCTAssertTrue(reuse(true, nil, "U1", "com.apple.Maps"), "誰も待ち受けていない")
        XCTAssertTrue(reuse(false, status(bridge: "inapp", bundle: "com.apple.Maps", udid: "u1"), "U1", "com.apple.Maps"))
        XCTAssertFalse(reuse(false, nil, "U1", "com.apple.Maps"), "答えない相手は区別できない")
        XCTAssertFalse(reuse(false, status(bridge: "xcuitest", bundle: "com.apple.Maps", udid: "U1"), "U1", "com.apple.Maps"))
        XCTAssertFalse(reuse(false, status(bridge: "inapp", bundle: "com.apple.Maps", udid: "U2"), "U1", "com.apple.Maps"))
        XCTAssertFalse(reuse(false, status(bridge: "inapp", bundle: "com.example", udid: "U1"), "U1", "com.apple.Maps"))
        XCTAssertFalse(reuse(false, status(bridge: "inapp", bundle: "com.apple.Maps", udid: nil), "U1", "com.apple.Maps"))
    }

    /// 起動に失敗したら組み替える前の記憶(設定を含む)・名指しの記憶・同じ端末の他セッションへ戻す
    func testRollbackRestoresTheSessionTheSettingAndTheNamedTargetMemory() async {
        let server = MCPServer(write: { _ in }, makeDriver: nil, recordSnapshot: { _, _, _ in })
        var old = DeviceSession()
        old.bridge = "xcuitest"
        old.iosMode = IOSModeSetting(mode: "xcuitest", explicit: true, fallbackReason: nil)
        server.sessions["old"] = old
        var other = DeviceSession()
        other.bridge = "xcuitest"
        server.sessions["other"] = other
        server.lastExplicitIOSTarget = (8137, "U1")
        server.seenExplicitIOSPorts = [8137]
        server.seenExplicitIOSUDIDs = [8137: "U1"]
        server.everNamedIOSTarget = true
        server.lastExplicitPlatform = "ios"
        let rollback = MCPServer.InAppBoostRollback(
            key: "old", session: server.sessions["old"], newKey: "new", newKeySession: nil,
            otherSessions: ["other": other], targets: server.captureTargetMemory(), inAppPort: 8123, udid: "U1", repoRoot: nil)
        server.sessions["old"] = nil
        server.sessions["other"] = nil
        var upgraded = DeviceSession()
        upgraded.bridge = "inapp"
        upgraded.iosMode = IOSModeSetting(mode: "inapp-boost", explicit: true, fallbackReason: nil)
        server.sessions["new"] = upgraded
        server.lastExplicitIOSTarget = (8123, "U1")
        server.seenExplicitIOSPorts = [8123]
        server.seenExplicitIOSUDIDs = [8123: "U1"]
        server.lastExplicitPlatform = "android"
        server.everNamedIOSTarget = false

        await server.rollBackInAppBoostUpgrade(rollback, bundleID: "com.example.app")

        XCTAssertEqual(server.sessions["old"]?.bridge, "xcuitest")
        XCTAssertEqual(server.sessions["old"]?.iosMode?.mode, "xcuitest", "巻き戻しで設定も元に戻る")
        XCTAssertNotNil(server.sessions["other"], "捨てた同じ端末の他セッションも戻る")
        XCTAssertNil(server.sessions["new"])
        XCTAssertEqual(server.lastExplicitIOSTarget?.port, 8137)
        XCTAssertEqual(server.seenExplicitIOSPorts, [8137])
        XCTAssertEqual(server.seenExplicitIOSUDIDs, [8137: "U1"], "名指しの記憶の udid 表も戻る")
        XCTAssertTrue(server.everNamedIOSTarget)
        XCTAssertEqual(server.lastExplicitPlatform, "ios")
    }

    // MARK: - 設定の記憶

    /// 接続断(同じ機)では設定を残し、機の入れ替わり・モードの組み替え(forgetDeviceState)では捨てる
    func testSettingSurvivesConnectionLossButNotDeviceForget() {
        let server = MCPServer(write: { _ in }, makeDriver: nil, recordSnapshot: { _, _, _ in })
        let key = "direct:ios:8128:"
        let setting = IOSModeSetting(mode: "inapp-boost", explicit: false, fallbackReason: nil)
        server.iosModes[key] = setting
        server.drivers[key] = FakeDriver()
        server.connectedPorts[key] = 8128
        server.udids[key] = "AAA"
        server.forgetConnection(key)
        XCTAssertNil(server.drivers[key])
        XCTAssertEqual(server.iosModes[key], setting, "同じ機の接続断では設定を覚えている")
        XCTAssertEqual(server.udids[key] ?? nil, "AAA")
        server.forgetDeviceState(key)
        XCTAssertNil(server.iosModes[key], "機・モードを捨てるときは設定も捨てる")
    }

    // MARK: - 下書き・バッチ・状態表示

    private func entry(_ mode: String?) -> InteractionLog.Entry {
        var entry = InteractionLog.Entry(step: nil, unresolved: nil, summary: "tap x")
        entry.iosMode = mode
        return entry
    }

    func testDraftIsRefusedWhenAnyStepRanInAppBoost() {
        XCTAssertNil(MCPServer.inAppBoostDraftRefusal([entry("xcuitest"), entry(nil)]))
        let refusal = MCPServer.inAppBoostDraftRefusal([entry("xcuitest"), entry("inapp-boost")])
        XCTAssertTrue(refusal?.contains("xcuitest") == true, "\(refusal ?? "nil")")
        XCTAssertTrue(refusal?.contains("1 of the recorded steps") == true, "\(refusal ?? "nil")")
    }

    func testBatchVerdictOmitsTheScenarioLineSentenceInAppBoost() {
        let plain = MCPServer.batchVerdict(stepCount: 3, suspects: [2], unobservedTouches: [])
        XCTAssertTrue(plain.contains("As scenario lines"), plain)
        let boosted = MCPServer.batchVerdict(stepCount: 3, suspects: [2], unobservedTouches: [], inAppBoost: true)
        XCTAssertFalse(boosted.contains("scenario lines"), boosted)
    }

    func testStatusSuffixShowsSettingAndActualComposition() {
        let server = MCPServer(write: { _ in }, makeDriver: nil, recordSnapshot: { _, _, _ in })
        let key = "direct:ios:8128:"
        server.bridges[key] = "inapp"
        server.iosModes[key] = IOSModeSetting(mode: "inapp-boost", explicit: false, fallbackReason: nil)
        XCTAssertEqual(server.iosModeStatusSuffix(key: key), " (mode: inapp-boost (default))")
        server.bridges[key] = "xcuitest"
        server.iosModes[key] = IOSModeSetting(mode: "inapp-boost", explicit: true, fallbackReason: "a physical device needs a profile")
        XCTAssertEqual(server.iosModeStatusSuffix(key: key),
                       " (mode: inapp-boost (set by iosMode), running as xcuitest: a physical device needs a profile)")
        server.iosModes[key] = nil
        XCTAssertTrue(server.iosModeStatusSuffix(key: key).contains("no ft_launch yet"))
    }

    /// **profile の autoInstall は MCP でも効く**: 供給が先に入れるのは inapp-boost のときだけなので、XCUITest で供給する
    /// 回は MCP が自分で入れる(入っていないときだけ。入れ直しは動いているアプリを終了させる)。差し替えドライバでは
    /// profile 経路を通れないので、配線をソースで固定する
    func testProfilePathInstallsTheAppWhenAutoInstallIsSetAndItIsAbsent() throws {
        let source = try code("Sources/fleetest-mcp/MCPServer+Driver.swift")
        // enforceVersion は profile 経路(先)と直接ポート経路(後)の2箇所で呼ぶ。その間が profile 経路の末尾
        let parts = source.components(separatedBy: "try await enforceVersion(driver: created, key: key, args: args)")
        XCTAssertEqual(parts.count, 3, "enforceVersion の呼び出しが2箇所から変わった(目印を見直す)")
        let profileTail = parts.count >= 2 ? parts[1] : ""
        XCTAssertTrue(profileTail.contains("iosApp.autoInstall"), "profile 経路が autoInstall を見ていない")
        XCTAssertTrue(profileTail.contains("provisioned.mode != IOSMode.inappBoost"), "inapp-boost の供給済みまで入れている")
        XCTAssertTrue(profileTail.contains("== .notInstalled"), "入っているアプリまで入れ直している(動いているアプリが終了する)")
        XCTAssertTrue(profileTail.contains("created.install(packagePath: packagePath)"), "profile 経路がアプリを入れていない")
    }

    /// **実機には probePort を出さない**。実機のブリッジは loopback ではないので、
    /// ポート番号だけで 127.0.0.1 を叩くと**無関係なシミュレータのブリッジを読む** ——
    /// `deviceIdentityChanged` が別の機の udid を見て、正しい呼び出しを拒否し記憶まで捨てる
    func testProbePortIsOnlyForLoopbackSimulators() {
        let loopback = BridgeEndpoint(port: 8137)
        XCTAssertEqual(MCPServer.probePort(physical: false, endpoint: loopback), 8137)
        XCTAssertNil(MCPServer.probePort(physical: true, endpoint: loopback), "実機に loopback の probe ポートを出した")
    }
}
