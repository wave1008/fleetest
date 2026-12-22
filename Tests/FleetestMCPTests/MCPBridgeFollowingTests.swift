// **MCP の画面操作(ft_run_scenario 以外の ft_*)は iOS では常に XCUITest で動く**ことを固定する(DR-363)。
// in-app の構成を組む場所が MCP に無い・モードを選ぶ引数がどのツールにも無い・シナリオの実行だけがプロファイルのモードに従う、の3つ。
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

    /// **in-app の構成(InAppDriver / ハイブリッド合成)を組む場所は MCP に無い**(ファイル名で名指しせず全ファイルを見る)。
    /// profile 無しの宛先を解く ExploreDriverResolver も同じ
    func testNoInAppCompositionIsBuiltAnywhereInTheMCP() throws {
        let directory = Self.repoRoot.appendingPathComponent("Sources/fleetest-mcp")
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".swift") }
        XCTAssertGreaterThan(names.count, 20, "走査の対象が空に近い(置き場が変わった)")
        for path in names.map({ "Sources/fleetest-mcp/\($0)" }) + ["Sources/FTBridgeClient/ExploreDriverResolver.swift"] {
            let source = try code(path)
            for forbidden in ["InAppDriver(", "HybridFallbackDriver(", "HybridDriverComposition."] {
                XCTAssertFalse(source.contains(forbidden), "\(path) が \(forbidden) を組んでいる(MCP の画面操作は XCUITest だけ = DR-363)")
            }
        }
        XCTAssertFalse(try code("Sources/FTBridgeClient/ExploreDriverResolver.swift").contains("mode:"),
                       "ExploreDriverResolver がモードを受けている(常に xcuitest)")
    }

    /// 実機は常に xcuitest(MCP は実機へ注入しない)・Simulator は頼まれたモードのまま
    func testSuppliedIOSModeTable() {
        XCTAssertEqual(MCPServer.suppliedIOSMode(requested: "inapp-boost", isPhysical: true), "xcuitest")
        XCTAssertEqual(MCPServer.suppliedIOSMode(requested: "xcuitest", isPhysical: true), "xcuitest")
        XCTAssertEqual(MCPServer.suppliedIOSMode(requested: "inapp-boost", isPhysical: false), "inapp-boost")
        XCTAssertEqual(MCPServer.suppliedIOSMode(requested: "xcuitest", isPhysical: false), "xcuitest")
    }

    /// **profile 経路の供給モードは呼び手が渡す**(画面操作は xcuitest・ft_run_scenario はプロファイル自身のモード)
    func testProfileProvisioningTakesTheModeFromTheCaller() throws {
        let source = try code("Sources/fleetest-mcp/MCPServer+Dispatch.swift")
        XCTAssertTrue(source.contains("spec.mode = Self.suppliedIOSMode(requested: mode ?? Self.scenarioIOSMode(device: device), isPhysical:"),
                      "供給のモードが「呼び手の引数・nil ならプロファイルのモード」でない")
        XCTAssertFalse(source.contains("spec.mode = \"xcuitest\""), "モードを固定している")
        XCTAssertTrue(source.contains("devices: [(device.name, spec)]"), "差し替えた spec を供給へ渡していない")
        let scenario = try code("Sources/fleetest-mcp/MCPServer+ScenarioTools.swift")
        XCTAssertTrue(scenario.contains("deviceName: chosenDeviceName, mode: nil,"), "ft_run_scenario がプロファイルのモードで供給していない")
        XCTAssertFalse(scenario.contains("mode: IOSMode.xcuitest,"), "ft_run_scenario が xcuitest を渡している")
        let driver = try code("Sources/fleetest-mcp/MCPServer+Driver.swift")
        XCTAssertTrue(driver.contains("mode: IOSMode.xcuitest, prologue: &prologue)"), "画面操作を xcuitest で供給していない")
        let deviceRequirements = try code("Sources/fleetest-mcp/MCPServer+DeviceRequirements.swift")
        XCTAssertTrue(deviceRequirements.contains("withIOSMode(MCPServer.scenarioIOSMode(device: $0))"), "台選びの iosMode がプロファイルのモードでない")
        XCTAssertTrue(deviceRequirements.contains("withIOSMode(IOSMode.xcuitest)"), "profile 無しの台選びが xcuitest でない")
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

    // MARK: - モードを選ぶ引数は無い

    func testNoToolSchemaOffersAnIOSMode() throws {
        XCTAssertGreaterThan(MCPServer.toolDefinitions.count, 20)
        for definition in MCPServer.toolDefinitions {
            let tool = try XCTUnwrap(definition["name"] as? String)
            let schema = try XCTUnwrap(definition["inputSchema"] as? [String: Any], tool)
            let properties = schema["properties"] as? [String: Any] ?? [:]
            XCTAssertNil(properties["iosMode"], "\(tool) がモードの引数を出している(DR-363)")
        }
    }

    /// 渡されたら黙って落とさない(無視すると、inapp-boost で動いたと思ったまま続く)。端末を動かすツールはデバイスに触る前に断り、
    /// 読むだけのツールは注記して続ける(`refusesUnknownArguments`)
    func testIOSModeIsRefusedOrNotedNeverSilentlyDropped() async throws {
        let drove = LockedValue(false)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in drove.value = true; return FakeDriver() },
                               recordSnapshot: { _, _, _ in })
        for (tool, args) in [("ft_launch", ["bundleId": "com.example.app"]), ("ft_tap", ["selector": "a"])] as [(String, [String: Any])] {
            do {
                _ = try await server.call(tool: tool, args: args.merging(["iosMode": "inapp-boost"]) { $1 })
                XCTFail("\(tool) が iosMode を受けた")
            } catch {
                XCTAssertTrue("\(error)".contains("iosMode"), "\(tool): \(error)")
            }
        }
        XCTAssertFalse(drove.value, "断る前にドライバを作った")
        let read = try await server.call(tool: "ft_snapshot", args: ["iosMode": "inapp-boost"])
        XCTAssertTrue(read.contains { ($0["text"] as? String)?.contains("ignored unknown argument(s): iosMode") == true }, "\(read)")
    }

    // MARK: - アプリのプロセスの照会

    /// 合成ドライバを組むライブ操作は、アプリのプロセス照会を渡す(落ちたアプリを注入なしで冷間起動しない)
    func testLiveControlCompositionWiresTheAppProcessProbe() throws {
        let parts = try code("Sources/fleetest/ApiLiveCommand.swift").components(separatedBy: "HybridDriverComposition.inAppFirst(").dropFirst()
        XCTAssertFalse(parts.isEmpty)
        for part in parts {
            let window = part.split(separator: "\n").prefix(8).joined(separator: "\n")
            XCTAssertTrue(window.contains("appIsRunning:"), "合成がプロセス照会を渡していない")
            XCTAssertFalse(window.contains("appIsRunning: nil)"), "合成がプロセス照会に nil を渡している")
        }
    }

    func testCompositionAnswersAboutTheAppProcessAndGivesTheProbeToAttach() async throws {
        let probe: @Sendable (String) async -> Bool? = { _ in false }
        let attach = AppAttachDriver(port: 9, host: "127.0.0.1", bundleID: "com.x", physicalUDID: nil)
        let composed = HybridDriverComposition.inAppFirst(
            inApp: FakeDriver(), attach: attach,
            foreignApp: SessionRecoveryDriver(base: FakeDriver(), appIsRunning: probe, openURLAttachWaitSeconds: nil),
            bundleID: "com.x", appIsRunning: probe)
        XCTAssertNotNil(attach.appIsRunning.withLock { $0 }, "attach にプロセス照会が入っていない")
        let answer = await (composed as? AppProcessAnswering)?.appProcessRunning(bundleID: "com.x")
        XCTAssertEqual(answer, false, "ft_batch の手の間の確認・ft_status が合成ドライバ越しに聞けない")
    }

    /// ft_batch の手の間の確認と ft_status は SessionRecoveryDriver 固定でなく、答えられるドライバ全般へ聞く
    func testBatchAndStatusAskAnyAppProcessAnsweringDriver() throws {
        XCTAssertTrue(try code("Sources/fleetest-mcp/MCPServer+Batch.swift").contains("batchDriver as? AppProcessAnswering"))
        XCTAssertTrue(try code("Sources/fleetest-mcp/MCPServer+SessionTools.swift").contains("foregroundDriver as? AppProcessAnswering"))
        XCTAssertTrue(try code("Sources/fleetest-mcp/MCPServer+Batch.swift").contains("batchProcessCheckNeeded"))
    }

    // MARK: - プロファイル供給のアプリの用意と台の確認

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
