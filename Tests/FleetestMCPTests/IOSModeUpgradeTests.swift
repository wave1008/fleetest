// ft_launch の iosMode の入口(profile の自アプリだけ inapp-boost・他は xcuitest で inapp-boost の明示は断る)と、
// profile 経路の resume・失敗時の巻き戻し・供給の門を、本番のコードで踏む。
// 実ブリッジが要る3か所(注入した in-app の応答・profile の in-app の生死・resume の結果)と、profile の台の事実だけを
// `IOSModeSeam` で差し替える。本物の注入・起動はデバイス実行で確かめる。

import XCTest
import FTCore
import FTBridgeClient
@testable import fleetest_mcp

final class IOSModeUpgradeTests: XCTestCase {

    private let app = "com.example.app"
    private let profileArgs: [String: Any] = ["bundleId": "com.example.app", "profile": "p", "project": "q"]
    private var profileKey: String { MCPServer.sessionKey(profileArgs) }
    private var base: FakeDriver!
    private var server: MCPServer!

    override func setUp() {
        super.setUp()
        base = FakeDriver()
        let baseDriver = base!
        server = MCPServer(write: { _ in }, makeDriver: { _ in baseDriver }, recordSnapshot: { _, _, _ in })
        server.iosModeSeam = MCPServer.IOSModeSeam(profileFacts: (physical: false, appBundleID: "com.example.app", mode: nil))
    }

    private func text(_ content: [[String: Any]]) -> String { content.compactMap { $0["text"] as? String }.joined(separator: "\n") }

    /// profile の鍵に「inapp-boost で動いている」状態を作る(差し替えドライバは bridges を自分で決めないので先に置く)
    private func arrangeInAppProfileSession(explicit: Bool = false) {
        server.bridges[profileKey] = "inapp"
        server.udids[profileKey] = "U1"
        server.connectedPorts[profileKey] = 8200
        server.hybridFallbackPorts[profileKey] = 8137
        server.iosModes[profileKey] = IOSModeSetting(mode: "inapp-boost", explicit: explicit, fallbackReason: nil)
    }

    private struct Boom: Error, LocalizedError { var errorDescription: String? { "boom" } }

    /// profile のセッションで別のアプリを起動すると、操作は HybridFallbackDriver が XCUITest へ回す = 合成タッチの注意は付けない
    func testInAppCautionOnlyWhileTheCompositionsOwnAppIsLaunched() {
        arrangeInAppProfileSession()
        server.drivers[profileKey] = HybridDriverComposition.inAppFirst(
            inApp: FakeDriver(), attach: FakeDriver(), foreignApp: FakeDriver(), bundleID: app, appIsRunning: nil)
        XCTAssertTrue(server.inAppBoostDrivesItsOwnApp(key: profileKey), "起動の記録が無ければ構成のアプリとみなす")
        server.launchedBundleIDs[profileKey] = app
        XCTAssertTrue(server.inAppBoostDrivesItsOwnApp(key: profileKey))
        server.launchedBundleIDs[profileKey] = "com.apple.Maps"
        XCTAssertFalse(server.inAppBoostDrivesItsOwnApp(key: profileKey), "別のアプリにも in-app の注意を付けている")
        server.bridges[profileKey] = "xcuitest"
        server.launchedBundleIDs[profileKey] = app
        XCTAssertFalse(server.inAppBoostDrivesItsOwnApp(key: profileKey))
    }

    // MARK: - profile 無し: 既定 xcuitest・inapp-boost は断る

    func testDirectLaunchDefaultsToXCUITestWithoutTouchingTheMode() async throws {
        let reply = text(try await server.call(tool: "ft_launch", args: ["bundleId": app, "port": 8137]))
        XCTAssertTrue(base.calls.contains("launch(\(app))"), "\(base.calls)")
        XCTAssertEqual(server.bridges["direct:ios:8137:"], "xcuitest", reply)
        XCTAssertNil(server.iosModes["direct:ios:8137:"], "直接指定はモードを覚えない")
        XCTAssertFalse(reply.contains(MCPServer.inAppBoostCaution), reply)
    }

    func testDirectLaunchAcceptsExplicitXCUITestAndDoesNothingExtra() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": app, "port": 8137, "iosMode": "xcuitest"])
        XCTAssertTrue(base.calls.contains("launch(\(app))"), "\(base.calls)")
        XCTAssertNil(server.iosModes["direct:ios:8137:"])
    }

    /// 直接指定の inapp-boost は何もする前に断る(ドライバも作らない)
    func testDirectLaunchRefusesInAppBoostBeforeAnything() async throws {
        for udid in [false, true] {
            var args: [String: Any] = ["bundleId": app, "iosMode": "inapp-boost"]
            if udid { args["udid"] = "U1" } else { args["port"] = 8137 }
            do {
                _ = try await server.call(tool: "ft_launch", args: args)
                XCTFail("断られるはず")
            } catch {
                XCTAssertTrue("\(error)".contains("is only for the run profile"), "\(error)")
                XCTAssertTrue("\(error)".contains("Nothing was launched"), "\(error)")
            }
        }
        XCTAssertTrue(base.calls.isEmpty, "断る前に操作した: \(base.calls)")
    }

    func testSpringBoardRefusesInAppBoostBeforeAnyBridgeWork() async throws {
        do {
            _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.springboard", "iosMode": "inapp-boost"])
            XCTFail("断られるはず")
        } catch {
            XCTAssertTrue("\(error)".contains("is only for the run profile"), "\(error)")
        }
        XCTAssertTrue(base.calls.isEmpty, "\(base.calls)")
    }

    // MARK: - profile: 自アプリだけ inapp-boost・別の bundleID は xcuitest

    /// profile の別アプリで inapp-boost を頼むと断る(何も起動しない)
    func testProfileOtherAppRefusesInAppBoost() async throws {
        var args = profileArgs
        args["bundleId"] = "com.other.app"
        args["iosMode"] = "inapp-boost"
        do {
            _ = try await server.call(tool: "ft_launch", args: args)
            XCTFail("断られるはず")
        } catch {
            XCTAssertTrue("\(error)".contains("is only for the run profile"), "\(error)")
        }
        XCTAssertTrue(base.calls.isEmpty, "\(base.calls)")
        XCTAssertNil(server.iosModes[profileKey])
    }

    /// profile の別アプリを省略で起動してもモードの設定は書かない(自アプリの次の起動が既定の inapp-boost のまま)
    func testProfileOtherAppLaunchLeavesTheModeSettingAlone() async throws {
        var args = profileArgs
        args["bundleId"] = "com.other.app"
        _ = try await server.call(tool: "ft_launch", args: args)
        XCTAssertTrue(base.calls.contains("launch(com.other.app)"), "\(base.calls)")
        XCTAssertNil(server.iosModes[profileKey])
    }

    /// 別のアプリへの xcuitest の明示も設定に写さない(写すと自アプリの次の省略まで xcuitest に変わる)
    func testProfileOtherAppExplicitXCUITestLeavesTheModeSettingAlone() async throws {
        _ = try await server.call(tool: "ft_launch", args: profileArgs)
        let before = server.iosModes[profileKey]
        var args = profileArgs
        args["bundleId"] = "com.other.app"
        args["iosMode"] = "xcuitest"
        _ = try await server.call(tool: "ft_launch", args: args)
        XCTAssertTrue(base.calls.contains("launch(com.other.app)"), "\(base.calls)")
        XCTAssertEqual(server.iosModes[profileKey], before)
    }

    /// 答えない in-app を見た供給がプロファイルのアプリを起動し直してよいのは、resume でない ft_launch でそのアプリを起動するときだけ
    func testInAppSupplyRelaunchesOnlyForAFreshLaunchOfTheProfileApp() {
        let may = { (tool: String?, args: [String: Any]) in MCPServer.inAppSupplyMayRelaunch(tool: tool, args: args, profileAppBundleID: self.app) }
        XCTAssertTrue(may("ft_launch", ["bundleId": app]))
        XCTAssertFalse(may("ft_launch", ["bundleId": "com.apple.Preferences"]), "別のアプリの起動で自アプリを起動し直している")
        XCTAssertFalse(may("ft_launch", ["bundleId": "com.apple.springboard"]))
        XCTAssertFalse(may("ft_launch", ["bundleId": app, "resume": true]))
        XCTAssertFalse(may("ft_tap", ["bundleId": app]))
        XCTAssertFalse(MCPServer.inAppSupplyMayRelaunch(tool: "ft_launch", args: ["bundleId": app], profileAppBundleID: nil))
    }

    /// profile の自アプリは既定で inapp-boost(設定は inapp-boost・非明示)。差し替えドライバは XCUITest しか組めないので
    /// 縮退の注記が付く(供給が inapp-boost を組んだ実際の構成はデバイス実行で確かめる)
    func testProfileOwnAppDefaultsToInAppBoostSetting() async throws {
        let reply = text(try await server.call(tool: "ft_launch", args: profileArgs))
        XCTAssertEqual(server.iosModes[profileKey]?.mode, "inapp-boost")
        XCTAssertEqual(server.iosModes[profileKey]?.explicit, false)
        XCTAssertTrue(reply.contains("could not be built"), reply)
    }

    /// プロファイルが xcuitest なら、自アプリの省略は xcuitest(ft_run_scenario と同じモードで作る)
    func testProfileOwnAppOmittedFollowsTheProfilesMode() async throws {
        server.iosModeSeam?.profileFacts = (physical: false, appBundleID: app, mode: "xcuitest")
        let reply = text(try await server.call(tool: "ft_launch", args: profileArgs))
        XCTAssertEqual(server.iosModes[profileKey], IOSModeSetting(mode: "xcuitest", explicit: false, fallbackReason: nil))
        XCTAssertFalse(reply.contains("could not be built"), reply)
    }

    /// 自アプリで iosMode: xcuitest を明示すると xcuitest(以後の省略は引き継ぐ)
    func testProfileOwnAppExplicitXCUITestIsInheritedByLaterOmittedLaunches() async throws {
        var args = profileArgs
        args["iosMode"] = "xcuitest"
        _ = try await server.call(tool: "ft_launch", args: args)
        XCTAssertEqual(server.iosModes[profileKey], IOSModeSetting(mode: "xcuitest", explicit: true, fallbackReason: nil))
        _ = try await server.call(tool: "ft_launch", args: profileArgs)
        XCTAssertEqual(server.iosModes[profileKey]?.mode, "xcuitest")
    }

    /// 実機の profile は既定の inapp-boost を組めず xcuitest で続け、明示は断る
    func testProfilePhysicalDeviceFallsBackWhenDefaultAndRefusesWhenExplicit() async throws {
        server.iosModeSeam?.profileFacts = (physical: true, appBundleID: app, mode: nil)
        let reply = text(try await server.call(tool: "ft_launch", args: profileArgs))
        XCTAssertTrue(reply.contains("Simulators only"), reply)
        XCTAssertFalse(reply.contains("make this an error"), "実機では明示しても必ず断られる: \(reply)")
        XCTAssertEqual(server.iosModes[profileKey]?.mode, "inapp-boost")
        var explicit = profileArgs
        explicit["iosMode"] = "inapp-boost"
        server.forgetDeviceState(profileKey)
        do {
            _ = try await server.call(tool: "ft_launch", args: explicit)
            XCTFail("断られるはず")
        } catch {
            XCTAssertTrue("\(error)".contains("Simulators only"), "\(error)")
        }
    }

    // MARK: - profile の resume(続けられなければ起動し直さず XCUITest の構成で続ける)

    private var resumeArgs: [String: Any] { var args = profileArgs; args["resume"] = true; return args }

    func testResumeOnInAppBoostNeverLaunchesWhenNoInjectedProcess() async throws {
        arrangeInAppProfileSession()
        server.iosModeSeam?.resume = { _ in .noInAppProcess }
        var args = resumeArgs
        args["snapshotAfter"] = true
        let reply = text(try await server.call(tool: "ft_launch", args: args))
        XCTAssertFalse(base.calls.contains { $0.hasPrefix("launch") }, "launch した: \(base.calls)")
        XCTAssertTrue(base.calls.contains("activate(\(app))"), "\(base.calls)")
        XCTAssertTrue(reply.contains("stays on XCUITest"), reply)
        XCTAssertEqual(server.bridges[profileKey], "xcuitest")
        XCTAssertEqual(server.iosModes[profileKey]?.mode, "inapp-boost")
        XCTAssertNotNil(server.iosModes[profileKey]?.fallbackReason)
        XCTAssertEqual(server.sessions.keys.filter { $0.hasPrefix("profile:") }.count, 1, "\(server.sessions.keys)")
    }

    /// 前面へ出ても in-app が答えない: もう前面にいるので activate を撃ち直さず、launch もしない
    func testResumeWhenInAppIsSilentDoesNotActivateAgainOrLaunch() async throws {
        arrangeInAppProfileSession()
        server.iosModeSeam?.resume = { _ in .foregroundedButInAppSilent }
        _ = try await server.call(tool: "ft_launch", args: resumeArgs)
        XCTAssertFalse(base.calls.contains { $0.hasPrefix("launch") || $0.hasPrefix("activate") }, "\(base.calls)")
        XCTAssertEqual(server.bridges[profileKey], "xcuitest")
    }

    // MARK: - profile の起動の失敗(巻き戻し・撃ち直さない)

    /// 注入した in-app が答えているなら、起動の後段の失敗でも組み直さず元のエラーを投げる
    func testAnsweringInAppIsNotRebuiltOnLaterFailure() async throws {
        arrangeInAppProfileSession()
        base.failing = ["launch"]
        server.iosModeSeam?.injectedAnswers = { _, _, _ in true }
        do {
            _ = try await server.call(tool: "ft_launch", args: profileArgs)
            XCTFail("元のエラーが投げられるはず")
        } catch {
            XCTAssertFalse("\(error)".contains("launched it through XCUITest"), "\(error)")
        }
        XCTAssertEqual(server.bridges[profileKey], "inapp", "組み直していない")
    }

    /// 答えていないなら、既定は XCUITest で組み直して起動し直す(明示は断る)
    func testFailedInAppLaunchFallsBackToXCUITestWhenDefault() async throws {
        arrangeInAppProfileSession()
        base.failing = ["launch"]
        do {
            _ = try await server.call(tool: "ft_launch", args: profileArgs)
            XCTFail("XCUITest の起動し直しも失敗するはず")
        } catch {}
        XCTAssertEqual(server.bridges[profileKey], "xcuitest", "XCUITest の構成へ組み直した")
        XCTAssertEqual(server.iosModes[profileKey]?.mode, "inapp-boost")
        XCTAssertNotNil(server.iosModes[profileKey]?.fallbackReason)
    }

    func testFailedInAppLaunchRefusesWhenExplicit() async throws {
        arrangeInAppProfileSession(explicit: true)
        base.failing = ["launch"]
        do {
            _ = try await server.call(tool: "ft_launch", args: profileArgs)
            XCTFail("断られるはず")
        } catch {
            XCTAssertTrue("\(error)".contains("not relaunched through XCUITest"), "\(error)")
        }
        XCTAssertEqual(server.iosModes[profileKey], IOSModeSetting(mode: "inapp-boost", explicit: true, fallbackReason: nil), "断った後も設定は前のまま")
    }

    /// **resume の失敗は組み直して撃ち直さない**(届いたか分からない activate): 元のエラーのまま・設定は元のまま
    func testFailedResumeRethrowsWithoutRebuildingOrRetrying() async throws {
        arrangeInAppProfileSession()
        let before = server.iosModes[profileKey]
        server.iosModeSeam?.resume = { _ in throw Boom() }
        do {
            _ = try await server.call(tool: "ft_launch", args: resumeArgs)
            XCTFail("元のエラーが投げられるはず")
        } catch {
            XCTAssertTrue("\(error)".contains("Boom"), "\(error)")
        }
        XCTAssertTrue(base.calls.filter { $0.hasPrefix("launch") || $0.hasPrefix("activate") }.isEmpty, "\(base.calls)")
        XCTAssertEqual(server.iosModes[profileKey], before)
        XCTAssertEqual(server.bridges[profileKey], "inapp", "組み直していない")
    }

    /// XCUITest で組み直す途中で driver(args) が投げたら、設定を元へ戻して再投げする
    func testRebuildFailureRestoresTheSetting() async throws {
        let baseDriver = base!
        server = MCPServer(write: { _ in }, makeDriver: { _ in
            if baseDriver.calls.contains(where: { $0.hasPrefix("launch") }) { throw Boom() }
            return baseDriver
        }, recordSnapshot: { _, _, _ in })
        server.iosModeSeam = MCPServer.IOSModeSeam(profileFacts: (physical: false, appBundleID: app, mode: nil))
        arrangeInAppProfileSession()
        let before = server.iosModes[profileKey]
        baseDriver.failing = ["launch"]
        do {
            _ = try await server.call(tool: "ft_launch", args: profileArgs)
            XCTFail("投げるはず")
        } catch {}
        XCTAssertEqual(server.iosModes[profileKey], before, "設定が元に戻っていない")
    }

    // MARK: - profile 供給の門・縮退の記録(純粋関数)

    /// 実機は常に xcuitest・門が閉じていれば xcuitest・門が無ければ要求どおり
    func testProfileSuppliedModeDecision() {
        let boost = IOSMode.inappBoost
        XCTAssertEqual(MCPServer.profileSuppliedMode(requested: boost, isPhysical: true, gateAllowsInApp: true), IOSMode.xcuitest)
        XCTAssertEqual(MCPServer.profileSuppliedMode(requested: boost, isPhysical: false, gateAllowsInApp: false), IOSMode.xcuitest)
        XCTAssertEqual(MCPServer.profileSuppliedMode(requested: boost, isPhysical: false, gateAllowsInApp: true), boost)
        XCTAssertEqual(MCPServer.profileSuppliedMode(requested: boost, isPhysical: false, gateAllowsInApp: nil), boost)
        XCTAssertEqual(MCPServer.profileSuppliedMode(requested: IOSMode.xcuitest, isPhysical: false, gateAllowsInApp: false), IOSMode.xcuitest)
    }

    func testRecordProfileDowngradeWritesTheReason() {
        let setting = IOSModeSetting(mode: IOSMode.inappBoost, explicit: false, fallbackReason: nil)
        server.recordProfileDowngrade(key: "profile:p:q:ios", setting: setting, physical: false, gateDenied: true, supplyReason: nil)
        XCTAssertNotNil(server.iosModes["profile:p:q:ios"]?.fallbackReason)
        XCTAssertEqual(server.iosModes["profile:p:q:ios"]?.mode, IOSMode.inappBoost)
        server.recordProfileDowngrade(key: "profile:p:r:ios", setting: setting, physical: true, gateDenied: false, supplyReason: nil)
        XCTAssertTrue(server.iosModes["profile:p:r:ios"]?.fallbackReason?.contains("physical") == true)
        XCTAssertNil(server.pendingWarnings["profile:p:r:ios"], "実機の縮退は門の注記を出さない")
    }

    /// 門が使う判定(差し替え口経由)
    func testProfileGateAsksTheSeam() async {
        server.iosModeSeam?.profileInAppAlive = { udid, bundleID in udid == "U1" && bundleID == "com.example.app" }
        let alive = await server.inAppBridgeAliveForProfile(udid: "U1", bundleID: "com.example.app")
        let other = await server.inAppBridgeAliveForProfile(udid: nil, bundleID: "com.example.app")
        XCTAssertTrue(alive)
        XCTAssertFalse(other)
    }

    // MARK: - 配線(ソース)

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func code(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.drop { $0 == " " }.hasPrefix("//") ? "" : String($0) }.joined(separator: "\n")
    }

    /// inapp-boost の合成は、アプリのプロセス照会を attach と foreignApp の両方に入れる(落ちたアプリを注入なしで冷間起動しない)
    func testEveryInAppBoostCompositionWiresTheAppProcessProbe() throws {
        for path in ["Sources/fleetest-mcp/MCPServer+IOSMode.swift", "Sources/fleetest/ApiLiveCommand.swift"] {
            let source = try code(path)
            let parts = source.components(separatedBy: "HybridDriverComposition.inAppFirst(").dropFirst()
            XCTAssertFalse(parts.isEmpty, path)
            for part in parts {
                let window = part.split(separator: "\n").prefix(8).joined(separator: "\n")
                XCTAssertTrue(window.contains("appIsRunning:"), "\(path) の合成がプロセス照会を渡していない")
                XCTAssertFalse(window.contains("appIsRunning: nil)"), "\(path) の合成がプロセス照会に nil を渡している")
            }
        }
        XCTAssertTrue(try code("Sources/fleetest-mcp/MCPServer+IOSMode.swift").contains("SessionRecoveryDriver(base: BridgeClient(endpoint: xcuiEndpoint), appIsRunning: probe"))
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

    /// プロファイルのアプリを起動する ft_launch 以外は起動し直さない = 答えている in-app があるときだけ inapp-boost で供給する
    /// (門は inapp-boost の設定なら常に掛け、起動し直してよいかは `inAppSupplyMayRelaunch` が決める)
    func testProfileSupplyNeverRelaunchesTheAppOutsideLaunch() throws {
        let driver = try code("Sources/fleetest-mcp/MCPServer+Driver.swift")
        XCTAssertTrue(driver.contains("let gate: ((String?) async -> Bool)? = modeSetting?.mode == IOSMode.inappBoost\n"), "門に条件が足されている")
        XCTAssertTrue(driver.contains("if Self.inAppSupplyMayRelaunch(tool: tool, args: args, profileAppBundleID: bundleID) { return true }"))
        XCTAssertTrue(driver.contains("inAppBoostGate: gate"))
        XCTAssertTrue(try code("Sources/fleetest-mcp/MCPServer+Dispatch.swift").contains("Self.profileSuppliedMode("))
    }

    /// 直接指定の inapp-boost の経路(組み替え・巻き戻し・空きポートの採番・ProvisionLock)は無い
    func testDirectInAppBoostPathIsGone() throws {
        let all = try ["Sources/fleetest-mcp/MCPServer+IOSMode.swift", "Sources/fleetest-mcp/MCPServer+IOSModeLaunch.swift",
                       "Sources/fleetest-mcp/MCPServer+Driver.swift"].map(code).joined(separator: "\n")
        for name in ["inAppBoostUpgrade", "InAppBoostRollback", "rollBackInAppBoostUpgrade", "freeInAppPort", "ProvisionLock(", "LockHold"] {
            XCTAssertFalse(all.contains(name), "\(name) が残っている(直接指定は常に xcuitest)")
        }
    }
}
