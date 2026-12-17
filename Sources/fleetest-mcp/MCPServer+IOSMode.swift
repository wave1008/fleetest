// MCP の iOS のモード(inapp-boost / xcuitest)。**決めるのは ft_launch の `iosMode` だけ**(他のツールは断る)。
// 初回の省略は inapp-boost・以後の省略は機ごとの前回を引き継ぐ。記憶は DeviceSession.iosMode(プロセスの生存中)。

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

    static func decide(requested: String?, previous: IOSModeSetting?, availability: Availability) -> Result {
        let mode = requested ?? previous?.mode ?? IOSMode.inappBoost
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
    static let inAppBoostCaution = "ℹ️ inapp-boost mode: taps are synthesized inside the app, so a tap can report ok"
        + " without any effect — if a step seems to do nothing, relaunch with ft_launch iosMode: \"xcuitest\" and compare."

    /// ft_launch の前の呼び出しは XCUITest ブリッジだけで答える(inapp-boost はアプリへの注入が要り、起動する ft_launch でしか組めない)
    static let noLaunchYetModeNote = "ℹ️ No ft_launch yet on this device, so this call is answered through the XCUITest"
        + " bridge only. ft_launch builds the iOS mode (default inapp-boost; pass iosMode: \"xcuitest\" when writing a scenario)."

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

    /// このデバイスの設定。同じ udid の別セッション(in-app のポートへ鍵が移った後など)も引く
    func iosModeSetting(key: String, udid: String?) -> IOSModeSetting? {
        if let setting = iosModes[key] { return setting }
        return iosModeSetting(forUDID: udid)
    }

    /// 同じ udid の別セッション(in-app のポートへ鍵が移った後など)の設定。**鍵の順で決める**(辞書の順に依らない)
    func iosModeSetting(forUDID udid: String?) -> IOSModeSetting? {
        guard let udid, !udid.isEmpty else { return nil }
        for key in sessions.keys.sorted() {
            if let session = sessions[key], session.iosMode != nil, session.udid == .some(.some(udid)) { return session.iosMode }
        }
        return nil
    }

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

    /// inapp-boost で撃った手を含む下書きは作らない(inapp-boost は撃った手が効いていなくても ok を返しうるので、
    /// 緑のまま空振りする行を書いてしまう)。作り直しの手順まで言う
    static func inAppBoostDraftRefusal(_ entries: [InteractionLog.Entry]) -> String? {
        let count = entries.filter { $0.iosMode == IOSMode.inappBoost }.count
        guard count > 0 else { return nil }
        return "Refusing to draft a scenario: \(count) of the recorded steps ran in inapp-boost mode, where a step can report ok"
            + " without any effect. Relaunch with ft_launch iosMode: \"xcuitest\", redo the steps, then call"
            + " ft_draft_scenario again (steps recorded before the relaunch can be left out with all: false)."
    }

    /// ft_status の1行(設定と実際の構成)
    func iosModeStatusSuffix(key: String) -> String {
        guard let setting = iosModes[key] else {
            return bridges[key] == "xcuitest" ? " (mode: xcuitest — no ft_launch yet)" : ""
        }
        let origin = setting.explicit ? "set by iosMode" : "default"
        let actual = Self.iosMode(forBridge: bridges[key])
        var out = " (mode: \(setting.mode) (\(origin))"
        if let actual, actual != setting.mode {
            out += ", running as \(actual)"
            if let reason = setting.fallbackReason { out += ": \(reason)" }
        }
        return out + ")"
    }

    // MARK: - 宛先の記憶の控え

    /// `rememberResolvedTarget` が触る名指しの記憶を丸ごと控える(組み替えの巻き戻し用。欄を1つずつ並べると、
    /// 記憶に欄が増えたとき戻し漏れる)
    struct TargetMemory {
        let lastExplicitIOSTarget: (port: UInt16, udid: String?)?
        let lastExplicitAndroidSerial: String?
        let seenExplicitIOSPorts: Set<UInt16>
        let seenExplicitIOSUDIDs: [UInt16: String]
        let seenExplicitAndroidSerials: Set<String>
        let everNamedIOSTarget: Bool
        let everNamedAndroidTarget: Bool
        let lastExplicitPlatform: String?
    }

    func captureTargetMemory() -> TargetMemory {
        TargetMemory(lastExplicitIOSTarget: lastExplicitIOSTarget, lastExplicitAndroidSerial: lastExplicitAndroidSerial,
                     seenExplicitIOSPorts: seenExplicitIOSPorts, seenExplicitIOSUDIDs: seenExplicitIOSUDIDs,
                     seenExplicitAndroidSerials: seenExplicitAndroidSerials, everNamedIOSTarget: everNamedIOSTarget,
                     everNamedAndroidTarget: everNamedAndroidTarget, lastExplicitPlatform: lastExplicitPlatform)
    }

    func restoreTargetMemory(_ memory: TargetMemory) {
        lastExplicitIOSTarget = memory.lastExplicitIOSTarget
        lastExplicitAndroidSerial = memory.lastExplicitAndroidSerial
        seenExplicitIOSPorts = memory.seenExplicitIOSPorts
        seenExplicitIOSUDIDs = memory.seenExplicitIOSUDIDs
        seenExplicitAndroidSerials = memory.seenExplicitAndroidSerials
        everNamedIOSTarget = memory.everNamedIOSTarget
        everNamedAndroidTarget = memory.everNamedAndroidTarget
        lastExplicitPlatform = memory.lastExplicitPlatform
    }

    // MARK: - テストの継ぎ目

    /// 実ブリッジを要する3か所の差し替え口(ユニットテストが組み替え・巻き戻し・記憶の更新を本番のコードで踏むため)。
    /// **本番では nil**。入っているときは `makeDriver != nil` の門(差し替えドライバは組み替えない)も外す
    struct IOSModeSeam {
        /// 起動済みの Simulator か
        var isBootedSimulator: (String) -> Bool = { _ in true }
        /// 注入先のポートと合成ドライバを作る(本番: 空きポート採番 + dylib のビルド + 合成)
        var build: (_ bundleID: String, _ udid: String, _ xcuiPort: UInt16) async throws -> (port: UInt16, driver: AppDriver)
        /// 注入した in-app が同じ端末・同じアプリとして答えるか
        var injectedAnswers: (_ port: UInt16, _ udid: String, _ bundleID: String) async -> Bool = { _, _, _ in false }
        /// ProvisionLock を放した回数を数える(本番の ProvisionLock の代わりに、差し替え口の経路が持つ解放の記録)
        var onLockRelease: () -> Void = {}
        /// profile の台で、そのアプリの in-app ブリッジが今答えているか(ft_launch 以外・resume が起動し直さないための門)
        var profileInAppAlive: (_ udid: String?, _ bundleID: String?) async -> Bool = { _, _ in false }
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

    static func offPoolThrowing<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached { try body() }.value
    }

    // MARK: - inapp-boost への組み替え(直接指定の経路)

    /// 組み替える前へ戻すための控え(記憶・名指しの記憶・同じ udid の他セッション・注入した側の後始末)
    struct InAppBoostRollback {
        let key: String
        let session: DeviceSession?
        let newKey: String
        let newKeySession: DeviceSession?
        /// 同じ端末の他の直接指定セッション(組み替えで捨てた分)
        let otherSessions: [String: DeviceSession]
        let targets: TargetMemory
        let inAppPort: UInt16
        let udid: String
        let repoRoot: URL?
    }

    /// 採番から注入した起動の完了まで持つ ProvisionLock の解放。**何度呼んでも1回しか放さない**
    /// (起動の直後と失敗経路の両方から呼ぶ)
    final class LockHold: @unchecked Sendable {   // 不変条件: released は LockedValue でだけ触る
        private let onRelease: () -> Void
        private let released = LockedValue(false)
        init(_ onRelease: @escaping () -> Void) { self.onRelease = onRelease }
        func release() {
            let first = released.withLock { (done: inout Bool) -> Bool in
                defer { done = true }
                return !done
            }
            if first { onRelease() }
        }
    }

    enum InAppBoostUpgrade {
        case alreadyInApp
        /// `lock`: 空きポートの採番から注入した起動の完了まで持つ ProvisionLock(呼び手が起動の後で解く。nil = 取らなかった)
        case upgraded(args: [String: Any], rollback: InAppBoostRollback, lock: LockHold?)
        /// 組めない。reason が nil = 差し替えドライバ(テスト)で何も言わない
        case unavailable(String?)
    }

    /// `bundleID` を起動する前に、それへ注入する inapp-boost へ組み替える。**鍵は主(in-app)のポート**に移り、
    /// 記憶は移さず捨てる(ref と木はブリッジをまたがない)。**同じ端末のセッションは1つにする**(他の直接指定の鍵は捨てる)。
    /// 組み替え後の宛先は名指しの記憶へ書く —— 呼び手の args の「記憶から注入した」印は外す
    /// (印が残ると記録が飛び、宛先を省いた次の呼び出しが古い XCUITest の鍵へ戻る)
    func inAppBoostUpgrade(bundleID: String, args: [String: Any], current: AppDriver) async throws -> InAppBoostUpgrade {
        if makeDriver != nil, iosModeSeam == nil { return .unavailable(nil) }
        guard Self.platformName(args) == "ios", args["profile"] == nil else { return .unavailable(nil) }
        let key = Self.sessionKey(args)
        guard let udid = udids[key] ?? nil else { return .unavailable("the device's UDID is not known") }
        let booted: Bool
        if let seam = iosModeSeam { booted = seam.isBootedSimulator(udid) } else { booted = await Self.offPool { Self.isBootedSimulator(udid) } }
        guard booted else { return .unavailable("only a booted Simulator can be injected without a profile") }
        let bridge = bridges[key]
        if bridge == "inapp", (current as? HybridFallbackDriver)?.ownBundleID == bundleID { return .alreadyInApp }
        let xcuiPort: UInt16? = switch bridge {
        case "xcuitest": connectedPorts[key]
        case "inapp": hybridFallbackPorts[key] ?? nil
        default: nil
        }
        guard let xcuiPort else { return .unavailable("no XCUITest bridge is attached to this device") }

        // **準備段の失敗は状態を書き換える前に起きる**(ここまで何も変えていない)ので、「組めない」に畳む。
        // 既定なら XCUITest で続け、明示なら呼び手が断る
        var lock: LockHold?
        let built: (port: UInt16, driver: AppDriver)
        let repoRoot: URL?
        if let seam = iosModeSeam {
            repoRoot = nil
            do { built = try await seam.build(bundleID, udid, xcuiPort) } catch { return .unavailable(error.localizedDescription) }
            lock = LockHold { seam.onLockRelease() }
        } else {
            do {
                let root = try RepoRoot.find()
                repoRoot = root
                // dylib のビルドはロックの外(長い。空きポートの採番だけを排他する)
                try await Self.offPoolThrowing { try InAppLauncher(repoRoot: root, udid: udid, port: xcuiPort).buildIfNeeded() }
                // **採番から注入した起動の完了までロックを持つ**(別プロセスの供給が同じ空きポートを選ぶと bindFailed(48))。
                // 作れなければ黙って進まず「組めない」にする
                let acquired = try ProvisionLock(stateDir: root.appendingPathComponent(".fleetest"))
                lock = LockHold { acquired.release() }
                await acquired.acquire(onWait: { Self.logStderr($0) })
                let port = try await Self.inAppPort(for: bundleID, udid: udid, xcuiPort: xcuiPort, repoRoot: root)
                built = (port, Self.composeInAppBoost(repoRoot: root, udid: udid, inAppPort: port, xcuiPort: xcuiPort,
                                                      bundleID: bundleID))
            } catch {
                lock?.release()
                return .unavailable(error.localizedDescription)
            }
        }
        var out = args
        out["port"] = Int(built.port)
        out[Self.deviceFromMemoryKey] = nil
        let newKey = Self.sessionKey(out)
        let oldPort = connectedPorts[key]
        // 同じ端末の他の直接指定セッション(XCUITest のポートの鍵など)。組み替えの後に残すと同じ端末が2つの鍵で並ぶ
        let others = sessions.filter { entry in
            entry.key != key && entry.key != newKey && entry.key.hasPrefix("direct:ios:") && entry.value.udid == .some(.some(udid))
        }
        let rollback = InAppBoostRollback(
            key: key, session: sessions[key], newKey: newKey, newKeySession: sessions[newKey],
            otherSessions: others, targets: captureTargetMemory(), inAppPort: built.port, udid: udid, repoRoot: repoRoot)
        forgetDeviceState(key)
        forgetDeviceState(newKey)
        for other in others.keys { forgetDeviceState(other) }
        drivers[newKey] = built.driver
        bridges[newKey] = "inapp"
        udids[newKey] = udid
        connectedPorts[newKey] = built.port
        hybridFallbackPorts[newKey] = xcuiPort
        connections[newKey] = Self.connectionLabel(port: built.port, udid: udid)
        if let oldPort, oldPort != built.port { seenExplicitIOSPorts.remove(oldPort) }
        rememberResolvedTarget(platform: "ios", args: out, iosPort: built.port, iosUDID: udid, androidSerial: nil)
        Self.logStderr("launching \(bundleID) in inapp-boost mode: in-app bridge on port \(built.port),"
            + " XCUITest bridge (port \(xcuiPort)) as fallback")
        return .upgraded(args: out, rollback: rollback, lock: lock)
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

    func injectedBridgeAnswers(_ rollback: InAppBoostRollback, bundleID: String) async -> Bool {
        await injectedBridgeAnswers(port: rollback.inAppPort, udid: rollback.udid, bundleID: bundleID, repoRoot: rollback.repoRoot)
    }

    /// 組み替える前へ戻す(記憶・名指しの記憶・同じ端末の他セッション・注入した側の後始末)。
    /// **止めるのは台帳の udid と bundleID が今回の注入と一致するときだけ**(ポートは別の端末・別のアプリへ使い回される =
    /// 一致しなければ止めず台帳にも触らない)。ブロッキングなので協調プールの外で行う。戻り値 = アプリを止めたか
    @discardableResult
    func rollBackInAppBoostUpgrade(_ rollback: InAppBoostRollback, bundleID: String) async -> Bool {
        sessions[rollback.newKey] = rollback.newKeySession
        sessions[rollback.key] = rollback.session
        for (otherKey, session) in rollback.otherSessions { sessions[otherKey] = session }
        restoreTargetMemory(rollback.targets)
        guard let repoRoot = rollback.repoRoot else { return false }
        let udid = rollback.udid, port = rollback.inAppPort
        return await Self.offPool {
            let stateDir = repoRoot.appendingPathComponent(".fleetest")
            guard let record = InAppBridgeState.record(stateDir: stateDir, port: port),
                  record.udid.caseInsensitiveCompare(udid) == .orderedSame, record.bundleID == bundleID else { return false }
            InAppBridgeState.terminateAndRemove(at: InAppBridgeState.url(stateDir: stateDir, port: port))
            return true
        }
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

    /// 注入先のポート。同じ端末・同じアプリの台帳があり、今使っているのが自分だと言えるときだけ使い回す
    /// (`ledgerPortIsReusable`)。無ければ空きポートを、誰も待ち受けていないと確かめてから採る。
    /// **呼び手が ProvisionLock を持っている間に呼ぶ**
    static func inAppPort(for bundleID: String, udid: String, xcuiPort: UInt16, repoRoot: URL) async throws -> UInt16 {
        let stateDir = repoRoot.appendingPathComponent(".fleetest")
        for port in BridgeDiscovery.portRange where port != xcuiPort {
            guard let record = InAppBridgeState.record(stateDir: stateDir, port: port),
                  record.udid.caseInsensitiveCompare(udid) == .orderedSame, record.bundleID == bundleID else { continue }
            let refused = await offPool { BridgeDiscovery.connectProbe(port: port, repoRoot: repoRoot) == .refused }
            let status = refused ? nil : try? await BridgeClient(
                endpoint: BridgeEndpoint.load(port: port, repoRoot: repoRoot)).status(timeout: 2)
            if ledgerPortIsReusable(refused: refused, status: status, udid: udid, bundleID: bundleID) { return port }
        }
        if let port = await offPool({ freeInAppPort(xcuiPort: xcuiPort, repoRoot: repoRoot) }) { return port }
        throw MCPError("no free port for the in-app bridge of \(bundleID) — stop unused bridges"
            + " (fleetest bridge down --port <N>) and try again")
    }

    /// 空きポートの採番(同期。`offPool` の中で呼ぶ)
    static func freeInAppPort(xcuiPort: UInt16, repoRoot: URL) -> UInt16? {
        var occupied: Set<UInt16> = [xcuiPort]
        while let candidate = XCUIBridgeResolver.freePort(
            repoRoot: repoRoot, occupied: occupied,
            refusesConnection: { BridgeDiscovery.connectProbe(port: $0, repoRoot: repoRoot) == .refused }) {
            if BridgeDiscovery.connectProbe(port: candidate, repoRoot: repoRoot) == .refused { return candidate }
            occupied.insert(candidate)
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

    static func isBootedSimulator(_ udid: String) -> Bool {
        ((try? SimulatorCatalog.devices()) ?? []).contains { $0.booted && $0.udid == udid }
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

    /// この鍵を XCUITest の構成で組み直す(inapp-boost の resume が続けられないとき。切り戻しと同じ後始末)。
    /// **設定は inapp-boost のまま**(`fallbackReason` を付ける = 次の起動でもう一度組みに行く)。戻り = 以後使う args と鍵。
    /// 直接指定は鍵が XCUITest のポートへ移り、記憶・セッションは1つに保つ。profile は鍵が同じ
    func rebuildOnXCUITest(args: [String: Any], key: String, reason: String) async throws -> (args: [String: Any], key: String) {
        let setting = iosModes[key] ?? IOSModeSetting(mode: IOSMode.inappBoost, explicit: false, fallbackReason: nil)
        let kept = IOSModeSetting(mode: setting.mode, explicit: setting.explicit, fallbackReason: reason)
        if args["profile"] != nil {
            iosModes[key] = IOSModeSetting(mode: IOSMode.xcuitest, explicit: false, fallbackReason: nil)
            forgetDeviceState(key, keepingIOSMode: true)
            do { _ = try await driver(args) } catch {
                iosModes[key] = setting
                throw error
            }
            iosModes[key] = kept
            return (args, key)
        }
        guard let xcuiPort = hybridFallbackPorts[key] ?? nil else {
            throw MCPError("could not find this device's XCUITest bridge to continue on — relaunch with port or udid.")
        }
        let oldPort = connectedPorts[key]
        let udid = udids[key] ?? nil
        forgetDeviceState(key)
        if let oldPort { seenExplicitIOSPorts.remove(oldPort) }
        var effective = args
        effective["port"] = Int(xcuiPort)
        effective["udid"] = nil
        effective[Self.deviceFromMemoryKey] = nil
        rememberResolvedTarget(platform: "ios", args: effective, iosPort: xcuiPort, iosUDID: udid, androidSerial: nil)
        let newKey = Self.sessionKey(effective)
        iosModes[newKey] = kept
        return (effective, newKey)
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
