// MCP の iOS のモード(inapp-boost / xcuitest)。**決めるのは ft_launch の `iosMode` だけ**(他のツールは断る)。
// 既定は xcuitest。inapp-boost になるのは **profile を渡した ft_launch がそのプロファイルの iOS アプリを起動したとき**だけ
// (省略で inapp-boost・以後の省略は前回を引き継ぐ)。profile 無し・別のアプリ・SpringBoard は常に xcuitest で、
// inapp-boost を頼まれたら何もする前に断る。記憶は DeviceSession.iosMode(プロセスの生存中)。

import Foundation
import FTBridgeClient
import FTCore

/// 機ごとに覚えるモードの設定。実際の構成(`bridges[key]`)とは別: 既定の inapp-boost が組めず XCUITest で動いていても
/// 設定は inapp-boost のまま(次の ft_launch でもう一度組みに行く)
struct IOSModeSetting: Equatable {
    var mode: String
    /// iosMode を明示して決めたか(false = 既定・引き継ぎの既定)
    var explicit: Bool
    /// 設定どおりに組めなかったときの理由(profile 経路で供給側が縮退した場合。ft_status が言う)
    var fallbackReason: String?
}

/// モードの決め方(純粋関数。`MCPBridgeFollowingTests` が表で固定する)
/// profile の iOS の台が実機か・プロファイルの iOS アプリの bundleID・その台のモード(プロファイルの iosMode。読めなければ nil)
typealias ProfileIOSFacts = (physical: Bool?, appBundleID: String?, mode: String?)

enum IOSModeDecision {
    enum Availability: Equatable {
        case available
        case unavailable(String)
    }

    struct Result: Equatable {
        var setting: IOSModeSetting
        /// 今回実際に組むモード(inapp-boost が組めない既定は xcuitest)
        var runMode: String
        /// 既定の inapp-boost を組めず XCUITest で続ける理由
        var fallbackReason: String?
        /// 明示した inapp-boost が組めないときの断り
        var refusal: String?
        /// 明示で前と別のモードへ切り替えるとき、切り替え前のモード
        var switchedFrom: String?
    }

    /// ft_launch がどのモードの決め方に入るか(純粋関数。`MCPBridgeFollowingTests` が表で固定する)
    enum LaunchScope: Equatable {
        /// profile のプロファイルの iOS アプリ: `decide` で決める(省略 = inapp-boost)
        case profileApp
        /// それ以外: 常に xcuitest(`iosMode: "xcuitest"` は受けるだけ)
        case xcuitestOnly
        /// inapp-boost を頼まれたが組めない場所: 何もする前に断る
        case refused(String)
    }

    static let notProfileAppRefusal = "iosMode \"inapp-boost\" is only for the run profile's own app — pass profile and launch its app;"
        + " other apps always run through XCUITest. Nothing was launched."

    /// - Parameter profileAppBundleID: プロファイルの iOS アプリの bundleID(profile 無し・読めない・iOS のアプリ無しは nil)
    static func launchScope(hasProfile: Bool, bundleID: String, profileAppBundleID: String?, requested: String?) -> LaunchScope {
        if hasProfile, let profileAppBundleID, profileAppBundleID == bundleID, bundleID != MCPServer.springboardBundleID {
            return .profileApp
        }
        return requested == IOSMode.inappBoost ? .refused(notProfileAppRefusal) : .xcuitestOnly
    }

    /// `profileMode` = プロファイルの iosMode(nil = 書いていない)。省略の既定をこれに合わせる = `ft_run_scenario` と同じモードで作る
    /// (`scenarioIOSMode`。xcuitest のプロファイルで inapp-boost の探索をすると、セレクタの数え方が実行と割れる)
    static func decide(requested: String?, previous: IOSModeSetting?, profileMode: String?, availability: Availability) -> Result {
        let mode = requested ?? previous?.mode ?? profileMode ?? IOSMode.inappBoost
        let explicit = requested != nil ? true : (previous?.explicit ?? false)
        let switched = requested != nil && previous != nil && previous?.mode != requested ? previous?.mode : nil
        var result = Result(setting: IOSModeSetting(mode: mode, explicit: explicit, fallbackReason: nil),
                            runMode: mode, fallbackReason: nil, refusal: nil, switchedFrom: switched)
        // 引き継いだ明示(前回 iosMode で決めた inapp-boost)も明示として扱う: 組めないときに黙って XCUITest で続けない
        if mode == IOSMode.inappBoost, case .unavailable(let reason) = availability {
            if explicit {
                result.refusal = "iosMode \"inapp-boost\" cannot be built here: \(reason). Nothing was launched."
                    + " Use iosMode: \"xcuitest\", or fix the cause first."
            } else {
                result.runMode = IOSMode.xcuitest
                result.fallbackReason = reason
            }
        }
        return result
    }
}

extension MCPServer {

    /// inapp-boost の応答に付ける1行(英語のみ)
    /// 注意の1行を付けるか: in-app の構成で、**起動したのがその構成のアプリのとき**だけ(profile のセッションで別のアプリを起動すると
    /// HybridFallbackDriver が XCUITest へ回すので、合成タッチの注意は事実と違う)。起動の記録が無ければ構成のアプリとみなす
    func inAppBoostDrivesItsOwnApp(key: String) -> Bool {
        guard bridges[key] == "inapp" else { return false }
        guard let launched = launchedBundleIDs[key], let own = (drivers[key] as? HybridFallbackDriver)?.ownBundleID else { return true }
        return launched == own
    }

    static let inAppBoostCaution = "ℹ️ inapp-boost mode: taps are synthesized inside the app, so a tap can report ok"
        + " without any effect — if a step seems to do nothing, relaunch with ft_launch iosMode: \"xcuitest\" and compare."

    /// profile の ft_launch の前の呼び出しは XCUITest ブリッジだけで答える(inapp-boost はアプリへの注入が要り、
    /// プロファイルの自アプリを起動する ft_launch でしか組めない)
    /// profile の inapp-boost の供給が、答えない in-app を見てプロファイルのアプリを注入付きで起動し直してよいか:
    /// **resume でない ft_launch がプロファイルのアプリそのものを起動するときだけ**(別のアプリ・SpringBoard の ft_launch で
    /// 自アプリを起動し直すと、起動するつもりの無いアプリが状態を失う)
    static func inAppSupplyMayRelaunch(tool: String?, args: [String: Any], profileAppBundleID: String?) -> Bool {
        guard tool == "ft_launch", args["resume"] as? Bool != true, let profileAppBundleID else { return false }
        return args["bundleId"] as? String == profileAppBundleID
    }

    static let noLaunchYetModeNote = "ℹ️ No ft_launch yet on this profile, so this call is answered through the XCUITest"
        + " bridge only. ft_launch of the profile's own app builds the profile's iOS mode (inapp-boost unless the profile sets"
        + " xcuitest; pass iosMode: \"xcuitest\" to stay on XCUITest)."

    /// profile の供給が inapp-boost で返したとき、シナリオ実行と同じ構成(in-app 先頭・XCUITest が予備)を組む。
    /// **Simulator だけ**: 実機は resolveProfileTarget が XCUITest で供給を頼むので来ない(来たら内部の食い違いとして断る)。
    /// 戻りの probePort は同一性を確かめに行ってよい loopback の in-app ポート
    static func inAppBoostDriver(provisioned: ProvisionedIOSDevice, bundleID: String) async throws
        -> (driver: AppDriver, probePort: UInt16?) {
        guard !provisioned.physical else {
            throw MCPError("a physical device was supplied in inapp-boost mode, which MCP does not compose (internal error)")
        }
        let repoRoot = try RepoRoot.find()
        guard let xcuiPort = provisioned.xcuiPort else {
            throw MCPError("the inapp-boost supply returned no XCUITest bridge port (internal error)")
        }
        let composed = composeInAppBoost(repoRoot: repoRoot, udid: provisioned.udid, inAppPort: provisioned.port,
                                         xcuiPort: xcuiPort, bundleID: bundleID)
        return (composed, provisioned.port)
    }

    /// ft_launch の内部の印(再帰で呼ぶときだけ付ける。MCP の引数ではないので call() の入口を通らない)
    static let skipsModeUpgrade = "__skipsModeUpgrade"

    /// 実際の主ブリッジ("inapp" / "xcuitest")が表すモード
    static func iosMode(forBridge bridge: String?) -> String? {
        switch bridge {
        case "inapp": IOSMode.inappBoost
        case "xcuitest": IOSMode.xcuitest
        default: nil
        }
    }

    /// `iosMode` を ft_launch 以外が受けたら、撃つ前に断る(未知の引数と同じ作法・行き先を言う)
    static func iosModeOnOtherToolRefusal(tool: String, args: [String: Any]) -> String? {
        guard tool != "ft_launch", args["iosMode"] != nil else { return nil }
        return "\(tool) does not take iosMode — the iOS mode is chosen only by ft_launch (iosMode: \"inapp-boost\" |"
            + " \"xcuitest\") and each device keeps it. Nothing was sent. Pass iosMode to ft_launch instead."
    }

    /// ft_status の1行(設定と実際の構成)
    func iosModeStatusSuffix(key: String) -> String {
        guard let setting = iosModes[key] else {
            return bridges[key] == "xcuitest" ? " (mode: xcuitest)" : ""
        }
        let origin = setting.explicit ? "set by iosMode" : "the profile's mode"
        let actual = Self.iosMode(forBridge: bridges[key])
        var out = " (mode: \(setting.mode) (\(origin))"
        if let actual, actual != setting.mode {
            out += ", running as \(actual)"
            if let reason = setting.fallbackReason { out += ": \(reason)" }
        }
        return out + ")"
    }

    // MARK: - テストの継ぎ目

    /// 実ブリッジを要する箇所の差し替え口(ユニットテストが profile 経路の注入の判定・resume を本番のコードで踏むため)。
    /// **本番では nil**
    struct IOSModeSeam {
        /// 注入した in-app が同じ端末・同じアプリとして答えるか
        var injectedAnswers: (_ port: UInt16, _ udid: String, _ bundleID: String) async -> Bool = { _, _, _ in false }
        /// profile の台で、そのアプリの in-app ブリッジが今答えているか(ft_launch 以外・resume が起動し直さないための門)
        var profileInAppAlive: (_ udid: String?, _ bundleID: String?) async -> Bool = { _, _ in false }
        /// profile の台の事実。nil = 本番の `profileIOSFacts`(プロファイルを読む)
        var profileFacts: ProfileIOSFacts?
        /// inapp-boost の resume の結果(nil = 本番の `resumeOnInAppBoost` を撃つ)
        var resume: ((_ bundleID: String) async throws -> ResumeOutcome)?
    }

    /// inapp-boost の resume の結果。**どれも起動し直しへは落とさない**(`rebuildOnXCUITest` で XCUITest の構成へ組み直して続ける)
    enum ResumeOutcome: Equatable {
        case resumed
        /// in-app のポートが接続を断った(注入したプロセスが居ない)。まだ何も撃っていない = 呼び手が XCUITest の activate を撃つ
        case noInAppProcess
        /// XCUITest で前面へ出したが、in-app が答えない。もう前面に出ている = activate を撃ち直さない
        case foregroundedButInAppSilent
    }

    /// ブロッキングの I/O(simctl・プロセス表・ソケット接続・ビルド)を協調スレッドプールの外で走らせる
    static func offPool<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await Task.detached { body() }.value
    }

    /// 本番の合成(シナリオ実行と同じ形。アプリのプロセス照会を attach と foreignApp の両方へ入れる)
    static func composeInAppBoost(repoRoot: URL, udid: String, inAppPort: UInt16, xcuiPort: UInt16, bundleID: String) -> AppDriver {
        let xcuiEndpoint = BridgeEndpoint.load(port: xcuiPort, repoRoot: repoRoot)
        let attach = AppAttachDriver(port: xcuiPort, host: xcuiEndpoint.host, bundleID: bundleID, physicalUDID: nil)
        let probe = SimulatorAppProcess.recoveryProbe(simulatorUDID: udid)
        return HybridDriverComposition.inAppFirst(
            inApp: InAppDriver(repoRoot: repoRoot, udid: udid, port: inAppPort), attach: attach,
            foreignApp: SessionRecoveryDriver(base: BridgeClient(endpoint: xcuiEndpoint), appIsRunning: probe,
                                              openURLAttachWaitSeconds: nil),
            bundleID: bundleID, appIsRunning: probe)
    }

    /// 注入した in-app が、同じ端末・同じアプリとして答えるか(= 起動は通った)
    func injectedBridgeAnswers(port: UInt16, udid: String, bundleID: String, repoRoot: URL?) async -> Bool {
        if let seam = iosModeSeam { return await seam.injectedAnswers(port, udid, bundleID) }
        guard let repoRoot,
              let status = try? await BridgeClient(endpoint: BridgeEndpoint.load(port: port, repoRoot: repoRoot)).status(timeout: 2)
        else { return false }
        return Self.ledgerPortIsReusable(refused: false, status: status, udid: udid, bundleID: bundleID)
    }

    /// profile の台で、そのアプリの in-app ブリッジが今答えているか。**ft_launch 以外・resume は起動し直さない**ので、
    /// 答えているときだけ供給を inapp-boost にする(供給は答えない in-app を見ると注入し直してアプリを起こす)
    func inAppBridgeAliveForProfile(udid: String?, bundleID: String?) async -> Bool {
        if let seam = iosModeSeam { return await seam.profileInAppAlive(udid, bundleID) }
        guard let udid, let bundleID, let repoRoot = try? RepoRoot.find() else { return false }
        return await Self.liveInAppPort(bundleID: bundleID, udid: udid, repoRoot: repoRoot) != nil
    }

    /// 台帳にある同じ端末・同じアプリの in-app のうち、今答えているポート
    static func liveInAppPort(bundleID: String, udid: String, repoRoot: URL) async -> UInt16? {
        let stateDir = repoRoot.appendingPathComponent(".fleetest")
        for port in BridgeDiscovery.portRange {
            guard let record = InAppBridgeState.record(stateDir: stateDir, port: port),
                  record.udid.caseInsensitiveCompare(udid) == .orderedSame, record.bundleID == bundleID else { continue }
            let refused = await offPool { BridgeDiscovery.connectProbe(port: port, repoRoot: repoRoot) == .refused }
            guard !refused, let status = try? await BridgeClient(
                endpoint: BridgeEndpoint.load(port: port, repoRoot: repoRoot)).status(timeout: 2) else { continue }
            if ledgerPortIsReusable(refused: false, status: status, udid: udid, bundleID: bundleID) { return port }
        }
        return nil
    }

    /// 台帳のポートを使い回してよいか(純粋関数)。台帳はポートしか持たず古いまま残るので、番号だけで自分のものと決めない。
    /// よいのは ①誰も待ち受けていない ②同じ端末・同じアプリの in-app が答える、の2つだけ(答えない相手は使わない)
    static func ledgerPortIsReusable(refused: Bool, status: StatusResponse?, udid: String, bundleID: String) -> Bool {
        if refused { return true }
        guard let status else { return false }
        return status.bridge == "inapp" && status.sessionBundleID == bundleID
            && status.udid?.caseInsensitiveCompare(udid) == .orderedSame
    }

    /// 応答の先頭の text に1行足す
    static func prependingText(_ line: String, to content: [[String: Any]]) -> [[String: Any]] {
        guard let index = content.firstIndex(where: { $0["text"] is String }) else {
            return [["type": "text", "text": line]] + content
        }
        var out = content
        out[index]["text"] = line + (out[index]["text"] as? String ?? "")
        return out
    }

    /// inapp-boost の `resume: true`(状態を保ったまま前面へ)。自アプリは XCUITest で前面へ出してから attach で向け直す
    /// (in-app の activate は既定実装から launch = 注入付きの起動し直しへ落ちる)。**起動し直しへは落とさない**:
    /// 注入したプロセスが居ない・前面へ出ても in-app が答えないときは結果で返し、呼び手が XCUITest の構成へ組み直して続ける
    func resumeOnInAppBoost(bundleID: String, driver: AppDriver, key: String) async throws -> ResumeOutcome {
        if let resume = iosModeSeam?.resume { return try await resume(bundleID) }
        guard let hybrid = driver as? HybridFallbackDriver, hybrid.ownBundleID == bundleID else {
            try await driver.activate(bundleID: bundleID)
            return .resumed
        }
        guard let xcuiPort = hybridFallbackPorts[key] ?? nil, let inAppPort = connectedPorts[key],
              let repoRoot = try? RepoRoot.find() else { return .noInAppProcess }
        // 待受が無ければ注入したプロセスは居ない(ここで XCUITest の activate を撃つと注入の無い起動が1回挟まる)
        guard await Self.offPool({ BridgeDiscovery.connectProbe(port: inAppPort, repoRoot: repoRoot) }) != .refused else {
            return .noInAppProcess
        }
        try await BridgeClient(endpoint: BridgeEndpoint.load(port: xcuiPort, repoRoot: repoRoot))
            .activate(bundleID: bundleID)
        guard (try? await BridgeClient(endpoint: BridgeEndpoint.load(port: inAppPort, repoRoot: repoRoot))
            .status(timeout: 3)) != nil else { return .foregroundedButInAppSilent }
        try await driver.attach(bundleID: bundleID)
        return .resumed
    }

    /// この profile の鍵を XCUITest の構成で組み直す(inapp-boost の resume が続けられないとき)。
    /// **設定は inapp-boost のまま**(`fallbackReason` を付ける = 次の起動でもう一度組みに行く)。鍵は変わらない
    func rebuildOnXCUITest(args: [String: Any], key: String, reason: String) async throws {
        let setting = iosModes[key] ?? IOSModeSetting(mode: IOSMode.inappBoost, explicit: false, fallbackReason: nil)
        iosModes[key] = IOSModeSetting(mode: IOSMode.xcuitest, explicit: false, fallbackReason: nil)
        forgetDeviceState(key, keepingIOSMode: true)
        do { _ = try await driver(args) } catch {
            iosModes[key] = setting
            throw error
        }
        iosModes[key] = IOSModeSetting(mode: setting.mode, explicit: setting.explicit, fallbackReason: reason)
    }

    // MARK: - profile 供給のモード(純粋な判定と記録)

    /// profile の供給を頼むモード。実機は常に xcuitest。inapp-boost は ft_launch 以外・resume が起動し直さないため、門
    /// (`gateAllowsInApp` = in-app が今答えている)が true のときだけ。門が無ければ(nil)要求どおり
    static func profileSuppliedMode(requested: String, isPhysical: Bool, gateAllowsInApp: Bool?) -> String {
        if isPhysical { return IOSMode.xcuitest }
        if requested == IOSMode.inappBoost, gateAllowsInApp == false { return IOSMode.xcuitest }
        return requested
    }

    /// inapp-boost を頼んだのに xcuitest で供給された理由(事実だけ)
    static func profileDowngradeReason(physical: Bool, gateDenied: Bool, supplyReason: String?) -> String {
        if physical { return "inapp-boost is available for Simulators only (this profile's device is a physical device)" }
        if gateDenied {
            return "no in-app bridge of this app could be confirmed answering on this device (ft_launch without resume rebuilds inapp-boost)"
        }
        return supplyReason ?? "the profile's app package could not be injected"
    }

    /// 縮退を設定へ書く。ft_launch 以外では、アプリを起動し直さないことを1度だけ言う
    func recordProfileDowngrade(key: String, setting: IOSModeSetting, physical: Bool, gateDenied: Bool, supplyReason: String?) {
        let reason = Self.profileDowngradeReason(physical: physical, gateDenied: gateDenied, supplyReason: supplyReason)
        if gateDenied, !physical, Self.currentTool != "ft_launch" {
            pendingWarnings[key, default: []].append("ℹ️ " + reason.prefix(1).uppercased() + reason.dropFirst()
                + " — this call is answered through the XCUITest bridge; this tool never relaunches the app.")
        }
        iosModes[key] = IOSModeSetting(mode: setting.mode, explicit: setting.explicit, fallbackReason: reason)
    }
}
