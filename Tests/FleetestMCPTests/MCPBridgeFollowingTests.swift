// **MCP の iOS のモードは ft_launch の iosMode だけで決まる**ことを固定する(既定は xcuitest・inapp-boost は profile を渡して
// そのプロファイルの自アプリを起動したときだけ・他のツールは断る)。入口の分け方は純粋関数 `IOSModeDecision.launchScope`、
// 自アプリの決め方は `IOSModeDecision.decide` の表で、組み立ての配線(profile 供給のモード・inapp-boost の構成を作る場所)は
// ソースで固定する。
//
// **実ブリッジに触らない**: iosDriver / ExploreDriverResolver は XCUIBridgeResolver でブリッジを探し、無ければ
// 起動まで試みる(ユニットテストから手元のデバイスを動かしうる)。実際の注入はデバイス実行で確かめる。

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

    /// **inapp-boost の構成(InAppDriver / ハイブリッド合成)を作る場所は決まっている**: profile 供給の MCPServer+IOSMode.swift だけ。
    /// MCPServer+Driver.swift の素の経路(XCUITest = iosDriver)にも ExploreDriverResolver(profile 無し = 常に xcuitest)にも無い。
    /// 変異: Driver.swift や ExploreDriverResolver に合成を戻すと落ちる
    func testInAppBoostCompositionOnlyWhereTheModeAsksForIt() throws {
        let driverSource = try code("Sources/fleetest-mcp/MCPServer+Driver.swift")
        for forbidden in ["InAppDriver(", "HybridFallbackDriver(", "HybridDriverComposition."] {
            XCTAssertFalse(driverSource.contains(forbidden), "MCPServer+Driver.swift が \(forbidden) を組んでいる(組む場所は MCPServer+IOSMode.swift)")
        }
        let resolver = try code("Sources/FTBridgeClient/ExploreDriverResolver.swift")
        XCTAssertFalse(resolver.contains("HybridDriverComposition"), "profile 無し(ExploreDriverResolver)は inapp-boost を組まない")
        XCTAssertFalse(resolver.contains("mode:"), "ExploreDriverResolver がモードを受けている(profile 無しは常に xcuitest)")
        let mode = try code("Sources/fleetest-mcp/MCPServer+IOSMode.swift")
        XCTAssertTrue(mode.contains("HybridDriverComposition.inAppFirst("), "profile 供給の inapp-boost の構成が無い")
    }

    /// **profile 経路の供給モードは呼び手が渡す**(直接操作は ft_launch の設定・ft_run_scenario はプロファイル自身のモード)
    func testProfileProvisioningTakesTheModeFromTheCaller() throws {
        let source = try code("Sources/fleetest-mcp/MCPServer+Dispatch.swift")
        XCTAssertTrue(source.contains("requested: requestedMode") && source.contains("spec.mode = suppliedMode"), "供給のモードを呼び手の引数にしていない")
        XCTAssertTrue(source.contains("mode ?? Self.scenarioIOSMode(device: device)"), "mode が nil のときプロファイルのモードを使っていない")
        XCTAssertFalse(source.contains("spec.mode = \"xcuitest\""), "モードを固定している")
        XCTAssertTrue(source.contains("devices: [(device.name, spec)]"), "差し替えた spec を供給へ渡していない")
        let scenario = try code("Sources/fleetest-mcp/MCPServer+ScenarioTools.swift")
        XCTAssertTrue(scenario.contains("deviceName: chosenDeviceName, mode: nil,"), "ft_run_scenario がプロファイルのモードで供給していない")
        XCTAssertFalse(scenario.contains("mode: IOSMode.xcuitest,"), "ft_run_scenario が xcuitest を渡している")
        let driver = try code("Sources/fleetest-mcp/MCPServer+Driver.swift")
        XCTAssertTrue(driver.contains("mode: modeSetting?.mode ?? IOSMode.xcuitest"), "ft_launch の前は xcuitest で供給する")
        let deviceRequirements = try code("Sources/fleetest-mcp/MCPServer+DeviceRequirements.swift")
        XCTAssertTrue(deviceRequirements.contains("withIOSMode(MCPServer.scenarioIOSMode(device: $0))"), "台選びの iosMode がプロファイルのモードでない")
        XCTAssertTrue(deviceRequirements.contains("withIOSMode(IOSMode.xcuitest)"), "profile 無しの台選びが xcuitest でない")
    }

    // MARK: - ft_launch の入口(profile の自アプリだけ inapp-boost)

    private typealias Scope = IOSModeDecision.LaunchScope

    private func scope(profile: Bool, _ bundle: String, appBundle: String?, _ requested: String?) -> Scope {
        IOSModeDecision.launchScope(hasProfile: profile, bundleID: bundle, profileAppBundleID: appBundle, requested: requested)
    }

    /// 決定表: inapp-boost になりうるのは「profile あり・bundleID がプロファイルの iOS アプリと一致」だけ。
    /// それ以外は xcuitest(省略・明示とも)で、inapp-boost の明示は断る
    func testLaunchScopeTable() {
        let app = "com.example.app"
        for requested in [nil, "xcuitest", "inapp-boost"] as [String?] {
            XCTAssertEqual(scope(profile: true, app, appBundle: app, requested), .profileApp, "own app / \(requested ?? "nil")")
        }
        let refusal = IOSModeDecision.notProfileAppRefusal
        // profile 無し: 既定 xcuitest・inapp-boost は断る
        XCTAssertEqual(scope(profile: false, app, appBundle: nil, nil), .xcuitestOnly)
        XCTAssertEqual(scope(profile: false, app, appBundle: nil, "xcuitest"), .xcuitestOnly)
        XCTAssertEqual(scope(profile: false, app, appBundle: app, "inapp-boost"), .refused(refusal), "profile 無しは bundleID が合っても断る")
        // profile でも別の bundleID
        XCTAssertEqual(scope(profile: true, "com.other.app", appBundle: app, nil), .xcuitestOnly)
        XCTAssertEqual(scope(profile: true, "com.other.app", appBundle: app, "xcuitest"), .xcuitestOnly)
        XCTAssertEqual(scope(profile: true, "com.other.app", appBundle: app, "inapp-boost"), .refused(refusal))
        // プロファイルの iOS アプリが読めない
        XCTAssertEqual(scope(profile: true, app, appBundle: nil, nil), .xcuitestOnly)
        XCTAssertEqual(scope(profile: true, app, appBundle: nil, "inapp-boost"), .refused(refusal))
        // SpringBoard は常に xcuitest
        XCTAssertEqual(scope(profile: true, MCPServer.springboardBundleID, appBundle: MCPServer.springboardBundleID, nil), .xcuitestOnly)
        XCTAssertEqual(scope(profile: true, MCPServer.springboardBundleID, appBundle: nil, "inapp-boost"), .refused(refusal))
        XCTAssertTrue(refusal.contains("Nothing was launched"))
    }

    /// ft_run_scenario の台選び・供給の iOS のモード: profile はプロファイルの台の mode(省略 = inapp-boost)・実機は xcuitest
    func testScenarioIOSModeFollowsTheProfileDeviceAndTreatsPhysicalAsXCUITest() {
        func device(_ mode: String?, physical: Bool) -> ResolvedDevice {
            var spec = DeviceSpec(name: "d")
            spec.mode = mode
            if physical { spec.kind = .physical }
            return ResolvedDevice(platform: "ios", spec: spec)
        }
        XCTAssertEqual(MCPServer.scenarioIOSMode(device: device("xcuitest", physical: false)), "xcuitest")
        XCTAssertEqual(MCPServer.scenarioIOSMode(device: device("inapp-boost", physical: false)), "inapp-boost")
        XCTAssertEqual(MCPServer.scenarioIOSMode(device: device(nil, physical: false)), "inapp-boost")
        XCTAssertEqual(MCPServer.scenarioIOSMode(device: device("inapp-boost", physical: true)), "xcuitest")
    }

    /// ft_run_scenario の台選び(`@RequiresDevice(.iosMode(...))` の照合): profile の候補はプロファイルのモード、profile 無しは xcuitest
    func testRunScenarioCandidatesCarryTheProfileModeAndDirectIsXCUITest() {
        func device(_ name: String, _ mode: String?) -> ResolvedDevice {
            var spec = DeviceSpec(name: name)
            spec.mode = mode
            return ResolvedDevice(platform: "ios", spec: spec)
        }
        let traits = DeviceTraits(platform: "ios", physical: false)
        let candidates = ["a": device("a", "inapp-boost"), "b": device("b", "xcuitest")].map { name, device in
            (name, traits.withIOSMode(MCPServer.scenarioIOSMode(device: device)))
        }.sorted { $0.0 < $1.0 }
        XCTAssertEqual(candidates.map(\.1.iosMode), ["inapp-boost", "xcuitest"])
        let direct = ScenarioDeviceSelection.directCandidate(DriverConnection(platform: "ios", port: 8137, mode: "inapp-boost", udid: "U1"))
        XCTAssertEqual(direct.traits?.iosMode, "xcuitest", "profile 無しの台選びは常に xcuitest")
    }

    // MARK: - モードの決め方(純粋関数の表)

    private typealias D = IOSModeDecision

    private func decide(_ requested: String?, _ previous: IOSModeSetting?,
                        _ availability: D.Availability = .available, profileMode: String? = nil) -> D.Result {
        D.decide(requested: requested, previous: previous, profileMode: profileMode, availability: availability)
    }

    /// 省略の既定はプロファイルの iosMode(`ft_run_scenario` が回すモード)。前回の設定と明示はそれより先
    func testOmittedFirstLaunchFollowsTheProfilesMode() {
        let result = decide(nil, nil, profileMode: "xcuitest")
        XCTAssertEqual(result.runMode, "xcuitest", "xcuitest のプロファイルで inapp-boost の探索をしている")
        XCTAssertEqual(result.setting, IOSModeSetting(mode: "xcuitest", explicit: false, fallbackReason: nil))
        XCTAssertEqual(decide(nil, nil, profileMode: "inapp-boost").runMode, "inapp-boost")
        XCTAssertEqual(decide("inapp-boost", nil, profileMode: "xcuitest").runMode, "inapp-boost", "明示がプロファイルより先")
        let previous = IOSModeSetting(mode: "inapp-boost", explicit: true, fallbackReason: nil)
        XCTAssertEqual(decide(nil, previous, profileMode: "xcuitest").runMode, "inapp-boost", "引き継いだ設定がプロファイルより先")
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

    /// 台帳のポートは、使っているのが自分だと言えるときだけ使い回す(台帳は古いまま残りポートは端末をまたいで再利用される)
    func testLedgerPortIsReusedOnlyWhenItIsVerifiablyOurs() {
        let reuse = MCPServer.ledgerPortIsReusable
        func status(bridge: String, bundle: String, udid: String?) -> StatusResponse {
            StatusResponse(ready: true, device: "iPhone", osVersion: "27.0", sessionBundleID: bundle, bridge: bridge, udid: udid)
        }
        XCTAssertTrue(reuse(true, nil, "U1", "com.apple.Maps"), "誰も待ち受けていない")
        XCTAssertTrue(reuse(false, status(bridge: "inapp", bundle: "com.apple.Maps", udid: "u1"), "U1", "com.apple.Maps"))
        XCTAssertFalse(reuse(false, nil, "U1", "com.apple.Maps"), "答えない相手は区別できない")
        XCTAssertFalse(reuse(false, status(bridge: "xcuitest", bundle: "com.apple.Maps", udid: "U1"), "U1", "com.apple.Maps"))
        XCTAssertFalse(reuse(false, status(bridge: "inapp", bundle: "com.apple.Maps", udid: "U2"), "U1", "com.apple.Maps"))
        XCTAssertFalse(reuse(false, status(bridge: "inapp", bundle: "com.example", udid: "U1"), "U1", "com.apple.Maps"))
        XCTAssertFalse(reuse(false, status(bridge: "inapp", bundle: "com.apple.Maps", udid: nil), "U1", "com.apple.Maps"))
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
        XCTAssertEqual(server.iosModeStatusSuffix(key: key), " (mode: inapp-boost (the profile's mode))")
        server.bridges[key] = "xcuitest"
        server.iosModes[key] = IOSModeSetting(mode: "inapp-boost", explicit: true, fallbackReason: "a physical device needs a profile")
        XCTAssertEqual(server.iosModeStatusSuffix(key: key),
                       " (mode: inapp-boost (set by iosMode), running as xcuitest: a physical device needs a profile)")
        server.iosModes[key] = nil
        XCTAssertEqual(server.iosModeStatusSuffix(key: key), " (mode: xcuitest)")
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
