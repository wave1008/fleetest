// ft_launch の iosMode の組み替え(inAppBoostUpgrade)・巻き戻し・宛先の記憶・切り戻しを、本番のコードで踏む。
// 実ブリッジが要る3か所(空きポートの採番とビルド・注入の応答・profile の in-app の生死)だけを `IOSModeSeam` で差し替える。
// 本物の注入・起動はデバイス実行で確かめる。

import XCTest
import FTCore
import FTBridgeClient
@testable import fleetest_mcp

final class IOSModeUpgradeTests: XCTestCase {

    private let xcuiKey = "direct:ios:8137:"
    private let inAppKey = "direct:ios:8200:"
    private var base: FakeDriver!
    private var injected: FakeDriver!
    private var server: MCPServer!

    override func setUp() {
        super.setUp()
        base = FakeDriver()
        injected = FakeDriver()
        let (baseDriver, injectedDriver) = (base!, injected!)
        server = MCPServer(write: { _ in }, makeDriver: { args in
            (args["port"] as? Int) == 8200 ? injectedDriver : baseDriver
        }, recordSnapshot: { _, _, _ in })
        server.iosModeSeam = MCPServer.IOSModeSeam(
            isBootedSimulator: { _ in true },
            build: { _, _, _ in (8200, injectedDriver) })
    }

    /// 同じ端末を XCUITest の鍵で駆動している状態(ft_snapshot udid:… の後)
    private func arrangeXCUITestSession() {
        server.bridges[xcuiKey] = "xcuitest"
        server.udids[xcuiKey] = "U1"
        server.connectedPorts[xcuiKey] = 8137
        server.lastExplicitIOSTarget = (8137, "U1")
        server.seenExplicitIOSPorts = [8137]
        server.seenExplicitIOSUDIDs = [8137: "U1"]
        server.everNamedIOSTarget = true
        server.lastExplicitPlatform = "ios"
    }

    private func arrangeInAppSession() {
        server.bridges[inAppKey] = "inapp"
        server.udids[inAppKey] = "U1"
        server.connectedPorts[inAppKey] = 8200
        server.hybridFallbackPorts[inAppKey] = 8137
        server.iosModes[inAppKey] = IOSModeSetting(mode: "inapp-boost", explicit: false, fallbackReason: nil)
        server.lastExplicitIOSTarget = (8200, "U1")
        server.seenExplicitIOSPorts = [8200]
        server.seenExplicitIOSUDIDs = [8200: "U1"]
        server.everNamedIOSTarget = true
        server.lastExplicitPlatform = "ios"
    }

    private func text(_ content: [[String: Any]]) -> String { content.compactMap { $0["text"] as? String }.joined(separator: "\n") }

    /// **M3: 宛先を省いた ft_launch の後も、宛先を省いた次の呼び出しは新しい in-app の鍵へ行く**
    /// (記憶から注入された呼び出しの印が残ると宛先の記憶が更新されず、古い XCUITest の鍵へ戻っていた)
    func testUpgradeUpdatesTheRememberedTargetEvenWhenTheLaunchOmittedTheTarget() async throws {
        arrangeXCUITestSession()
        let reply = text(try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"]))
        XCTAssertEqual(server.bridges[inAppKey], "inapp", reply)
        XCTAssertEqual(server.iosModes[inAppKey]?.mode, "inapp-boost")
        XCTAssertEqual(server.lastExplicitIOSTarget?.port, 8200, "名指しの記憶が新しい in-app のポートへ移る")
        XCTAssertEqual(server.seenExplicitIOSPorts, [8200])
        guard case .applied(let folded, _) = server.foldInRememberedDevice(["bundleId": "com.example.app"]) else {
            return XCTFail("宛先を省いた次の呼び出しに記憶が適用されない")
        }
        XCTAssertEqual(folded["port"] as? Int, 8200)
        XCTAssertNil(server.sessions[xcuiKey], "同じ端末の古い XCUITest のセッションは捨てる(1端末1セッション)")
        XCTAssertTrue(reply.contains(MCPServer.inAppBoostCaution), reply)
    }

    /// **M4: 同じ端末の他の直接指定セッションは組み替えで1つにまとまり、rememberedPort は in-app を返す**
    func testUpgradeLeavesOneSessionPerUDID() async throws {
        arrangeXCUITestSession()
        server.bridges["direct:ios:8150:"] = "xcuitest"
        server.udids["direct:ios:8150:"] = "U1"
        server.connectedPorts["direct:ios:8150:"] = 8150
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "port": 8137])
        XCTAssertNil(server.sessions["direct:ios:8150:"])
        XCTAssertNil(server.sessions[xcuiKey])
        XCTAssertEqual(server.rememberedPort(forUDID: "U1"), 8200)
        XCTAssertEqual(server.iosModeSetting(forUDID: "U1")?.mode, "inapp-boost")
    }

    /// 設定が inapp-boost の udid は in-app のポートを先に採る(in-app が suspend で一度答えなくても XCUITest へ固定されない)
    func testExplorationPrefersTheInAppPortOnlyWhenAsked() {
        let found = [BridgeDiscovery.Found(port: 8137, device: "d", bridge: "xcuitest", udid: "U1"),
                     BridgeDiscovery.Found(port: 8200, device: "d", bridge: "inapp", udid: "U1")]
        XCTAssertEqual(MCPServer.explorationOrder(found), [8137, 8200])
        XCTAssertEqual(MCPServer.explorationOrder(found, preferInApp: true), [8200, 8137])
    }

    func testRememberedPortPrefersTheInAppSessionWhenTheSettingIsInAppBoost() {
        arrangeInAppSession()
        server.udids[xcuiKey] = "U1"
        server.connectedPorts[xcuiKey] = 8137
        server.bridges[xcuiKey] = "xcuitest"
        XCTAssertEqual(server.rememberedPort(forUDID: "U1"), 8200)
        server.iosModes[inAppKey] = nil
        XCTAssertNil(server.rememberedPort(forUDID: "U1"), "設定が無ければ従来どおり2本は曖昧")
    }

    /// 組めない(Simulator でない)明示は、何も起動せずに断り、状態を変えない
    func testExplicitInAppBoostThatCannotBeBuiltRefusesBeforeLaunching() async throws {
        arrangeXCUITestSession()
        server.iosModeSeam?.isBootedSimulator = { _ in false }
        do {
            _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "iosMode": "inapp-boost"])
            XCTFail("断られるはず")
        } catch {
            XCTAssertTrue("\(error)".contains("cannot be built"), "\(error)")
        }
        XCTAssertFalse(base.calls.contains { $0.hasPrefix("launch") }, "断る前に起動した: \(base.calls)")
        XCTAssertNil(server.iosModes[xcuiKey], "断ったので設定は残らない")
        XCTAssertEqual(server.bridges[xcuiKey], "xcuitest")
    }

    /// 既定(省略)で組めないときは XCUITest で続け、理由を言う。設定は inapp-boost のまま(次の ft_launch でもう一度組みに行く)
    func testDefaultInAppBoostThatCannotBeBuiltFallsBackWithAReason() async throws {
        arrangeXCUITestSession()
        server.iosModeSeam?.isBootedSimulator = { _ in false }
        let reply = text(try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"]))
        XCTAssertTrue(reply.contains("could not be built"), reply)
        XCTAssertTrue(base.calls.contains("launch(com.example.app)"), "\(base.calls)")
        XCTAssertEqual(server.iosModes[xcuiKey]?.mode, "inapp-boost")
    }

    /// **巻き戻しは「組み替える前」の状態へ戻す**(控えを組み替えの後で取っていないこと)。既定なら XCUITest で起動し直して続ける
    func testFailedInjectedLaunchRestoresThePreUpgradeStateAndFallsBackWhenDefault() async throws {
        arrangeXCUITestSession()
        injected.failing = ["launch"]
        let reply = text(try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"]))
        XCTAssertTrue(reply.contains("launched it through XCUITest instead"), reply)
        XCTAssertNil(server.sessions[inAppKey], "注入側のセッションは残さない")
        XCTAssertEqual(server.bridges[xcuiKey], "xcuitest")
        XCTAssertEqual(server.lastExplicitIOSTarget?.port, 8137, "名指しの記憶も組み替える前")
        XCTAssertEqual(server.seenExplicitIOSPorts, [8137])
        XCTAssertEqual(server.iosModes[xcuiKey]?.mode, "inapp-boost", "設定は既定のまま")
        XCTAssertTrue(base.calls.contains("launch(com.example.app)"))
    }

    /// 明示の inapp-boost で注入した起動が失敗したら、巻き戻して断る(XCUITest で続けない)
    func testFailedInjectedLaunchRefusesAndRestoresWhenExplicit() async throws {
        arrangeXCUITestSession()
        injected.failing = ["launch"]
        do {
            _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "iosMode": "inapp-boost"])
            XCTFail("断られるはず")
        } catch {
            XCTAssertTrue("\(error)".contains("Could not launch"), "\(error)")
        }
        XCTAssertNil(server.sessions[inAppKey])
        XCTAssertEqual(server.bridges[xcuiKey], "xcuitest")
        XCTAssertNil(server.iosModes[xcuiKey], "巻き戻しで設定も元(無し)に戻る")
        XCTAssertFalse(base.calls.contains { $0.hasPrefix("launch") }, "XCUITest で起動し直していない")
    }

    /// inapp-boost から xcuitest へ戻す: 鍵は XCUITest のポートへ移り、宛先の記憶も移る(M3 の戻り道)
    func testSwitchBackToXCUITestMovesTheKeyAndTheRememberedTarget() async throws {
        arrangeInAppSession()
        let reply = text(try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "iosMode": "xcuitest"]))
        XCTAssertTrue(reply.contains("switched from inapp-boost to xcuitest"), reply)
        XCTAssertEqual(server.iosModes[xcuiKey], IOSModeSetting(mode: "xcuitest", explicit: true, fallbackReason: nil))
        XCTAssertNil(server.sessions[inAppKey])
        XCTAssertEqual(server.lastExplicitIOSTarget?.port, 8137)
        XCTAssertEqual(server.seenExplicitIOSPorts, [8137])
    }

    /// 切り戻しの起動が失敗したら、捨てた inapp-boost のセッションを戻す
    func testFailedSwitchBackRestoresTheInAppSession() async throws {
        arrangeInAppSession()
        base.failing = ["launch"]
        do {
            _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "iosMode": "xcuitest"])
            XCTFail("失敗するはず")
        } catch {}
        XCTAssertEqual(server.bridges[inAppKey], "inapp")
        XCTAssertEqual(server.iosModes[inAppKey]?.mode, "inapp-boost")
        XCTAssertEqual(server.lastExplicitIOSTarget?.port, 8200)
        XCTAssertNil(server.sessions[xcuiKey])
    }

    /// 明示の inapp-boost と resume は、今が XCUITest なら黙って続けず断る(resume は注入し直せない)
    func testExplicitInAppBoostWithResumeOnXCUITestRefuses() async throws {
        arrangeXCUITestSession()
        do {
            _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "iosMode": "inapp-boost", "resume": true])
            XCTFail("断られるはず")
        } catch {
            XCTAssertTrue("\(error)".contains("resume"), "\(error)")
        }
        XCTAssertTrue(base.calls.filter { $0.hasPrefix("launch") || $0.hasPrefix("activate") }.isEmpty, "\(base.calls)")
    }

    // MARK: - ブリッジを触る前の門・配線(ソース)

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func code(_ path: String) throws -> String {
        try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.drop { $0 == " " }.hasPrefix("//") ? "" : String($0) }.joined(separator: "\n")
    }

    /// **M1: inapp-boost の合成は3か所とも、アプリのプロセス照会を attach と foreignApp に入れる**(落ちたアプリを注入なしで冷間起動しない)
    func testEveryInAppBoostCompositionWiresTheAppProcessProbe() throws {
        for path in ["Sources/fleetest-mcp/MCPServer+IOSMode.swift", "Sources/FTBridgeClient/ExploreDriverResolver.swift",
                     "Sources/fleetest/ApiLiveCommand.swift"] {
            let source = try code(path)
            let parts = source.components(separatedBy: "HybridDriverComposition.inAppFirst(").dropFirst()
            XCTAssertFalse(parts.isEmpty, path)
            for part in parts {
                let window = part.split(separator: "\n").prefix(8).joined(separator: "\n")
                // 引数名があるだけでは通さない(`appIsRunning: nil` は配線を外したのと同じ)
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

    /// M1: ft_batch の手の間の確認と ft_status は SessionRecoveryDriver 固定でなく、答えられるドライバ全般へ聞く
    func testBatchAndStatusAskAnyAppProcessAnsweringDriver() throws {
        XCTAssertTrue(try code("Sources/fleetest-mcp/MCPServer+Batch.swift").contains("batchDriver as? AppProcessAnswering"))
        XCTAssertTrue(try code("Sources/fleetest-mcp/MCPServer+SessionTools.swift").contains("foregroundDriver as? AppProcessAnswering"))
        XCTAssertTrue(try code("Sources/fleetest-mcp/MCPServer+Batch.swift").contains("batchProcessCheckNeeded"))
    }

    /// **M2: ft_launch 以外・resume は起動し直さない = 答えている in-app があるときだけ inapp-boost で供給する**。実機は常に xcuitest
    func testProfileSupplyNeverRelaunchesTheAppOutsideLaunch() async throws {
        let driver = try code("Sources/fleetest-mcp/MCPServer+Driver.swift")
        XCTAssertTrue(driver.contains("let needsLiveInApp = Self.currentTool != \"ft_launch\" || args[\"resume\"] as? Bool == true"))
        XCTAssertTrue(driver.contains("inAppBoostGate: gate"))
        let dispatch = try code("Sources/fleetest-mcp/MCPServer+Dispatch.swift")
        XCTAssertTrue(dispatch.contains("Self.profileSuppliedMode("), "供給のモードは純粋関数で決める")
        // 門が使う判定(差し替え口経由)
        server.iosModeSeam?.profileInAppAlive = { udid, bundleID in udid == "U1" && bundleID == "com.example.app" }
        let alive = await server.inAppBridgeAliveForProfile(udid: "U1", bundleID: "com.example.app")
        let other = await server.inAppBridgeAliveForProfile(udid: nil, bundleID: "com.example.app")
        XCTAssertTrue(alive)
        XCTAssertFalse(other)
    }

    /// 組めない理由が事前に分かる明示は、ブリッジを触る前に断る(SpringBoard)
    func testExplicitInAppBoostOnSpringBoardRefusesBeforeAnyBridgeWork() async throws {
        do {
            _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.apple.springboard", "iosMode": "inapp-boost"])
            XCTFail("断られるはず")
        } catch {
            XCTAssertTrue("\(error)".contains("SpringBoard"), "\(error)")
        }
        XCTAssertTrue(base.calls.isEmpty, "\(base.calls)")
    }

    // MARK: - 準備段の失敗・resume・profile の門

    /// 準備段(ビルド等)の失敗は状態を書き換える前に起きる: 既定は XCUITest で続け、明示は断る
    func testPreparationFailureFoldsIntoUnavailableForDefaultAndRefusesWhenExplicit() async throws {
        arrangeXCUITestSession()
        struct Boom: Error, LocalizedError { var errorDescription: String? { "build exploded" } }
        server.iosModeSeam?.build = { _, _, _ in throw Boom() }
        let reply = text(try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"]))
        XCTAssertTrue(reply.contains("build exploded"), reply)
        XCTAssertTrue(base.calls.contains("launch(com.example.app)"), "\(base.calls)")
        XCTAssertEqual(server.bridges[xcuiKey], "xcuitest")
        XCTAssertEqual(server.iosModes[xcuiKey]?.mode, "inapp-boost")
        do {
            _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "iosMode": "inapp-boost"])
            XCTFail("断られるはず")
        } catch {
            XCTAssertTrue("\(error)".contains("build exploded"), "\(error)")
        }
        XCTAssertFalse(injected.calls.contains { $0.hasPrefix("launch") })
    }

    /// **inapp-boost の resume は起動し直さない**: 注入したプロセスが居ないなら XCUITest で組み直して activate する
    func testResumeOnInAppBoostNeverLaunchesWhenNoInjectedProcess() async throws {
        arrangeInAppSession()
        server.iosModeSeam?.resume = { _ in .noInAppProcess }
        let reply = text(try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "resume": true, "port": 8200, "snapshotAfter": true]))
        XCTAssertFalse(injected.calls.contains { $0.hasPrefix("launch") } || base.calls.contains { $0.hasPrefix("launch") },
                       "launch した: \(base.calls) \(injected.calls)")
        XCTAssertTrue(base.calls.contains("activate(com.example.app)"), "\(base.calls)")
        XCTAssertTrue(reply.contains("stays on XCUITest"), reply)
        XCTAssertEqual(server.bridges[xcuiKey], "xcuitest")
        XCTAssertNil(server.sessions[inAppKey], "組み直した後は古い in-app の鍵にセッションを作り直さない")
        XCTAssertFalse(server.sessions.keys.contains(inAppKey), "\(server.sessions.keys)")
        XCTAssertEqual(server.iosModes[xcuiKey]?.mode, "inapp-boost")
        XCTAssertNotNil(server.iosModes[xcuiKey]?.fallbackReason)
    }

    /// 前面へ出ても in-app が答えない: もう前面にいるので activate を撃ち直さず、launch もしない
    func testResumeWhenInAppIsSilentDoesNotActivateAgainOrLaunch() async throws {
        arrangeInAppSession()
        server.iosModeSeam?.resume = { _ in .foregroundedButInAppSilent }
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "resume": true, "port": 8200])
        XCTAssertFalse((base.calls + injected.calls).contains { $0.hasPrefix("launch") || $0.hasPrefix("activate") },
                       "\(base.calls) \(injected.calls)")
        XCTAssertEqual(server.bridges[xcuiKey], "xcuitest")
    }

    /// profile の供給モードの決め: 実機は常に xcuitest・門が閉じていれば xcuitest・門が無ければ要求どおり
    func testProfileSuppliedModeDecision() {
        let boost = IOSMode.inappBoost
        XCTAssertEqual(MCPServer.profileSuppliedMode(requested: boost, isPhysical: true, gateAllowsInApp: true), IOSMode.xcuitest)
        XCTAssertEqual(MCPServer.profileSuppliedMode(requested: boost, isPhysical: false, gateAllowsInApp: false), IOSMode.xcuitest)
        XCTAssertEqual(MCPServer.profileSuppliedMode(requested: boost, isPhysical: false, gateAllowsInApp: true), boost)
        XCTAssertEqual(MCPServer.profileSuppliedMode(requested: boost, isPhysical: false, gateAllowsInApp: nil), boost)
        XCTAssertEqual(MCPServer.profileSuppliedMode(requested: IOSMode.xcuitest, isPhysical: false, gateAllowsInApp: false), IOSMode.xcuitest)
    }

    /// 門が閉じた縮退は設定へ理由を書き、ft_launch 以外では1度だけ注記する。ft_launch では注記しない
    func testRecordProfileDowngradeWritesTheReasonAndNotesOutsideLaunch() {
        let setting = IOSModeSetting(mode: IOSMode.inappBoost, explicit: false, fallbackReason: nil)
        server.recordProfileDowngrade(key: "profile:p:q:ios", setting: setting, physical: false, gateDenied: true, supplyReason: nil)
        XCTAssertNotNil(server.iosModes["profile:p:q:ios"]?.fallbackReason)
        XCTAssertEqual(server.iosModes["profile:p:q:ios"]?.mode, IOSMode.inappBoost)
        let physical = server.iosModes["profile:p:q:ios"]
        server.recordProfileDowngrade(key: "profile:p:r:ios", setting: setting, physical: true, gateDenied: false, supplyReason: nil)
        XCTAssertTrue(server.iosModes["profile:p:r:ios"]?.fallbackReason?.contains("physical") == true)
        XCTAssertNil(server.pendingWarnings["profile:p:r:ios"], "実機の縮退は門の注記を出さない")
        _ = physical
    }

    /// 巻き戻しは台帳の udid・bundleID が一致しないポートを止めない(repoRoot の無い控えは何も止めない)
    func testRollbackWithoutLedgerStopsNothing() async {
        let rollback = MCPServer.InAppBoostRollback(
            key: xcuiKey, session: nil, newKey: inAppKey, newKeySession: nil, otherSessions: [:],
            targets: server.captureTargetMemory(), inAppPort: 8200, udid: "U1", repoRoot: nil)
        let stopped = await server.rollBackInAppBoostUpgrade(rollback, bundleID: "com.example.app")
        XCTAssertFalse(stopped)
    }

    /// **組み直した後の snapshotAfter・記録は新しい宛先(XCUITest の鍵)で行う**: 古い in-app の鍵にセッションを作り直さない
    func testRebuiltResumeKeepsLaterWorkOnTheNewKey() async throws {
        arrangeInAppSession()
        server.iosModeSeam?.resume = { _ in .noInAppProcess }
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "resume": true, "port": 8200, "snapshotAfter": true])
        XCTAssertNil(server.sessions[inAppKey])
        XCTAssertNotNil(server.sessions[xcuiKey])
    }

    /// 捨てていない組み替えは「記憶を捨てた」と言わない(捨てる状態が無い・forgetDeviceState を呼ばない回)
    func testModeSwitchNoteDoesNotClaimDiscardWhenNothingWasDiscarded() async throws {
        server.iosModes[xcuiKey] = IOSModeSetting(mode: "inapp-boost", explicit: false, fallbackReason: nil)
        server.udids[xcuiKey] = "U1"
        server.connectedPorts[xcuiKey] = 8137
        let reply = text(try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app", "port": 8137, "iosMode": "xcuitest"]))
        XCTAssertTrue(reply.contains("iOS mode switched from inapp-boost to xcuitest"), reply)
        XCTAssertFalse(reply.contains("discarded"), reply)
    }

    /// 既定で組めなかった理由は設定に残る(ft_status が言える)
    func testDefaultUnavailableKeepsTheReasonInTheSetting() async throws {
        arrangeXCUITestSession()
        server.iosModeSeam?.isBootedSimulator = { _ in false }
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        XCTAssertNotNil(server.iosModes[xcuiKey]?.fallbackReason)
    }

    /// ProvisionLock 相当は注入した起動が返った時点で1回だけ放す: 成功・起動の失敗の両方
    func testLockIsReleasedExactlyOnceOnSuccessAndOnFailure() async throws {
        let releases = LockedValue(0)
        server.iosModeSeam?.onLockRelease = { releases.withLock { $0 += 1 } }
        arrangeXCUITestSession()
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        XCTAssertEqual(releases.value, 1, "成功")
        server.sessions = [:]
        arrangeXCUITestSession()
        injected.failing = ["launch"]
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        XCTAssertEqual(releases.value, 2, "失敗")
    }

    /// 注入した in-app が答えているなら、起動の後段の失敗でも巻き戻さず元のエラーを投げる
    func testAnsweringInjectedBridgeIsNotRolledBackOnLaterFailure() async throws {
        arrangeXCUITestSession()
        injected.failing = ["launch"]
        server.iosModeSeam?.injectedAnswers = { _, _, _ in true }
        do {
            _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
            XCTFail("元のエラーが投げられるはず")
        } catch {
            XCTAssertFalse("\(error)".contains("Could not launch"), "巻き戻しの文言が出た: \(error)")
        }
        XCTAssertEqual(server.bridges[inAppKey], "inapp", "巻き戻していない")
        XCTAssertFalse(base.calls.contains { $0.hasPrefix("launch") }, "XCUITest で起動し直した")
    }

    /// 台帳の udid / bundleID が今回の注入と違うポートは止めない・台帳に触らない
    func testRollbackLeavesAForeignLedgerAlone() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rb-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let stateDir = root.appendingPathComponent(".fleetest")
        for (udid, bundle) in [("OTHER", "com.example.app"), ("U1", "com.other.app")] {
            InAppBridgeState.write(stateDir: stateDir, port: 8200, udid: udid, bundleID: bundle)
            let rollback = MCPServer.InAppBoostRollback(
                key: xcuiKey, session: nil, newKey: inAppKey, newKeySession: nil, otherSessions: [:],
                targets: server.captureTargetMemory(), inAppPort: 8200, udid: "U1", repoRoot: root)
            let stopped = await server.rollBackInAppBoostUpgrade(rollback, bundleID: "com.example.app")
            XCTAssertFalse(stopped, "\(udid) \(bundle)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: InAppBridgeState.url(stateDir: stateDir, port: 8200).path), "台帳が消えた")
        }
    }

    /// 別のアプリ A が inapp-boost で動く端末へ B を既定で ft_launch し、組み替えが失敗: XCUITest の構成へ組み直して続ける
    /// (bridges は xcuitest・in-app の注意書きなし・セッションの鍵は XCUITest の1つ)
    func testDefaultLaunchOfAnotherAppSettlesOnXCUITestWhenUpgradeFails() async throws {
        arrangeInAppSession()
        server.drivers[inAppKey] = HybridFallbackDriver(primary: injected, fallback: base, primaryBundleID: "com.example.A")
        struct Boom: Error, LocalizedError { var errorDescription: String? { "build exploded" } }
        server.iosModeSeam?.build = { _, _, _ in throw Boom() }
        let reply = text(try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.B", "port": 8200]))
        XCTAssertEqual(server.bridges[xcuiKey], "xcuitest", reply)
        XCTAssertNil(server.bridges[inAppKey])
        XCTAssertFalse(reply.contains(MCPServer.inAppBoostCaution), reply)
        XCTAssertFalse(server.sessions.keys.contains(inAppKey), "\(server.sessions.keys)")
        XCTAssertEqual(server.sessions.keys.filter { $0.hasPrefix("direct:ios:") }.count, 1, "\(server.sessions.keys)")
        XCTAssertTrue(base.calls.contains("launch(com.example.B)"), "\(base.calls)")
    }
}
