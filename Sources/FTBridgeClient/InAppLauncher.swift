// in-app ブリッジ(シミュレータのアプリに dylib 注入)の起動・再起動器。
// in-app ブリッジは注入先アプリのプロセス内に常駐するため自己再起動できない。
// 状態リセット(シナリオ毎の fresh 起動)はこのホスト/サブプロセス側が simctl で担う。

import Foundation
import FTCore

public struct InAppLauncher: Sendable {
    public let repoRoot: URL
    public let udid: String
    public let port: UInt16
    /// 実機(物理 iPhone)なら true。true のとき simctl/CoreSimulator ではなく devicectl + iproxy で注入起動する
    public let physical: Bool
    /// 実機で注入する dylib の署名に使う証明書を割り出すアプリバンドル(appPathPhysical ?? appPath)。
    /// 署名可否は呼び手(供給)が `InAppCodeSign.inspect` で先に確かめてから渡す。シミュレータでは nil
    public let appBundle: String?
    /// USB(iproxy)で張るか。実機のみ参照(シミュレータはループバック共有)。
    /// **nil = 不明(供給の経路ではない)**: シナリオ実行プロセスの起こし直しは接続の種類を知らない。Wi-Fi の断り(`== false`)は
    /// 供給(`sim.wired` を渡す)だけで効かせる = 不明の起こし直しが USB の実機に「Wi-Fi only」と言って本当の理由を消さない
    public let wired: Bool?
    /// inapp-boost モードの実機で、相方(xcuitest)のトンネルのポート。in-app の establish がこれを消さないように残す
    public let keepPeerPort: UInt16?

    var stateDir: URL { repoRoot.appendingPathComponent(".fleetest") }

    public init(repoRoot: URL, udid: String, port: UInt16,
                physical: Bool = false, appBundle: String? = nil, wired: Bool? = nil,
                keepPeerPort: UInt16? = nil) {
        self.repoRoot = repoRoot
        self.udid = udid
        self.port = port
        self.physical = physical
        self.appBundle = appBundle
        self.wired = wired
        self.keepPeerPort = keepPeerPort
    }

    /// 注入する dylib(InAppBridge/build.sh の出力)。実機は iphoneos 版(未署名・署名は relaunch 時に per-app)
    public static func dylibPath(repoRoot: URL, physical: Bool = false) -> URL {
        repoRoot.appendingPathComponent(
            physical ? "InAppBridge/build/libFTInAppBridge-device.dylib"
                     : "InAppBridge/build/libFTInAppBridge.dylib")
    }

    /// dylib が未ビルド**または古い**なら InAppBridge/build.sh でビルドする
    /// (BridgeLauncher の buildForTesting 相当)。
    /// **存在チェックだけにしてはいけない**: build/ は gitignore・手動ビルドなので、ブリッジの
    /// ソースを直しても注入されるのは古いバイナリのままになる。実害として、isChecked 追加と型の
    /// 役割正規化(b8a408c)がビルドされず ios-inapp-boost/ios-heal だけ「checked が取れない」
    /// 「switch 型が出ない」で落ち続けた(判明した実例)。SUT の再ビルド判定(Scripts/e2e.sh の
    /// needs_rebuild)・シナリオの BuildFingerprint と同じ考え方を、ここにも置く。
    public func buildIfNeeded() throws {
        let deviceStale = physical && Self.deviceDylibStale(repoRoot: repoRoot)
        guard Self.needsBuild(repoRoot: repoRoot) || deviceStale else { return }
        let script = repoRoot.appendingPathComponent("InAppBridge/build.sh").path
        // script 不在は「repoRoot が受け手パッケージを指している」典型症状。bash の
        // "No such file or directory" だけでは原因に辿り着けないので、ここで言い当てる
        guard FileManager.default.fileExists(atPath: script) else {
            throw InAppLauncherError.repoRootInvalid(repoRoot.path)
        }
        let result = try Shell.run(["bash", script], abortable: true)
        guard result.status == 0 else {
            if BuildAbort.isAborted { throw InAppLauncherError.buildInterrupted }
            throw InAppLauncherError.buildFailed(result.tail)
        }
        // 実機は iphoneos 版も作る(署名は relaunch 時に per-app)
        if physical {
            let deviceResult = try Shell.run(["bash", script, "device"], abortable: true)
            guard deviceResult.status == 0 else {
                if BuildAbort.isAborted { throw InAppLauncherError.buildInterrupted }
                throw InAppLauncherError.buildFailed(deviceResult.tail)
            }
        }
        ToolchainFingerprint.store(at: Self.fingerprintPath(repoRoot: repoRoot))
    }

    /// dylib をどの Xcode/SDK で作ったかの記録(build/ 配下 = dylib と一緒に消える場所)
    static func fingerprintPath(repoRoot: URL) -> URL {
        repoRoot.appendingPathComponent("InAppBridge/build/.toolchain")
    }

    /// dylib が無い / 入力より古い / 判定不能 なら true(再ビルドが要る)
    static func needsBuild(repoRoot: URL, toolchain: String? = ToolchainFingerprint.current()) -> Bool {
        guard let built = modifiedAt(dylibPath(repoRoot: repoRoot)),
              let newest = newestSourceTimestamp(repoRoot: repoRoot) else { return true }
        if newest > built { return true }
        // Xcode/SDK を上げてもソースの mtime は動かない。指紋が変わっていたら作り直す
        // (旧 SDK でリンクした dylib を新ランタイムへ注入すると実行時に落ちる)
        return !ToolchainFingerprint.matches(
            storedAt: fingerprintPath(repoRoot: repoRoot), current: toolchain)
    }

    /// 実機 dylib が無い / 入力より古いなら true(simulator 用とは別物なので別に見る)
    static func deviceDylibStale(repoRoot: URL) -> Bool {
        guard let built = modifiedAt(dylibPath(repoRoot: repoRoot, physical: true)),
              let newest = newestSourceTimestamp(repoRoot: repoRoot) else { return true }
        return newest > built
    }

    /// dylib の入力(build.sh がコンパイルするソース一式 + build.sh 自身)の最終更新時刻。
    /// 一覧は BridgeSourceSet.inApp が唯一の定義元(ここに再掲するとズレる。実害: 共有 DTO の
    /// WebViewDOMSnapshot.swift が build.sh の SWIFT_SOURCES にあるのにこちらから漏れていた)。
    /// 取得できない場合は nil = 「判定不能」として再ビルドさせる(古いまま走らせるより安全)
    static func newestSourceTimestamp(repoRoot: URL) -> Date? {
        guard let paths = try? BridgeSourceSet.inApp.files(repoRoot: repoRoot) else { return nil }
        let inputs = paths.map { repoRoot.appendingPathComponent($0) }
        let dates = inputs.compactMap(modifiedAt)
        return dates.count == inputs.count ? dates.max() : nil
    }

    private static func modifiedAt(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    /// シミュレータが Shutdown なら boot して待つ(ブート済みなら即返るが ~200ms かかるため
    /// プロビジョニング時のみ呼ぶ。relaunch には入れない=シナリオ毎の launch を遅くしない)。
    /// XCUITest 経路は xcodebuild が自動ブートするが、simctl launch はブート済みが前提。
    public func ensureBooted(log: (String) -> Void) throws {
        do { try SimulatorBoot.ensureBooted(udid: udid, log: log) } catch SimulatorBoot.Error.failed(_, let detail) {
            throw InAppLauncherError.bootFailed(detail)
        }
    }

    /// アプリを dylib 注入付きで再起動 → /status 到達待ち。
    /// シナリオ開始時の fresh 状態確保(launchApp/relaunchApp)に使う。
    /// 戻り値は AppDriver.lastLaunchTiming 用の内訳(actionMs=launchViaCoreSimOrDevicectl・
    /// waitMs=waitUntilReady())。BridgeProvisioner からは戻り値を使わず呼ぶ
    @discardableResult
    public func relaunch(bundleID: String) async throws -> LaunchTiming {
        if physical { return try await relaunchPhysical(bundleID: bundleID) }
        let dylib = Self.dylibPath(repoRoot: repoRoot)
        guard FileManager.default.fileExists(atPath: dylib.path) else {
            throw InAppLauncherError.dylibMissing(dylib.path)
        }
        // dylib 注入とブリッジポートの指定。**接頭辞なし**の名前で持つ(simctl 経路のときだけ
        // launchViaCoreSimOrDevicectl が SIMCTL_CHILD_ を前置する。CoreSimulator・devicectl 経路にこの接頭辞は無い
        // ので剥がし忘れると dylib が注入されずブリッジが上がらない=in-app ブリッジが丸ごと死ぬ)。
        // DOM 経路の殺しスイッチはホスト側の環境変数で受けて注入先へ引き渡す
        // (dylib はアプリのプロセスで動くので、そこへ伝えないと効かない)
        var env = [
            "DYLD_INSERT_LIBRARIES": dylib.path,
            ProcessEnvironmentKey.port: "\(port)",
            // 起動元の自己申告(/status の ownerRepo。doctor の刈り取り判定が依存)
            ProcessEnvironmentKey.ownerRepo: repoRoot.path,
        ]
        if let webViewDOM = ProcessInfo.processInfo.environment[ProcessEnvironmentKey.webViewDOM] {
            env[ProcessEnvironmentKey.webViewDOM] = webViewDOM
        }
        // 起動は前のプロセスを止めるので、居たかはこの前にしか分からない
        let refusedBefore = Self.bridgeRefused(port: port, repoRoot: repoRoot)
        let clock = ContinuousClock()
        let actionStart = clock.now
        let relaunchedAfterUnconfirmed = try launchViaCoreSimOrDevicectl(bundleID: bundleID, environment: env)
        let actionMs = DurationConversion.milliseconds(clock.now - actionStart)
        // pid ファイルを持たない in-app ブリッジを bridge down 系コマンドが後始末できるよう記録。
        // **ready を待つ前に書く**: 待っている間に run が中断される・アプリの起動が
        // 遅れて期限を超えると、注入済みで後から待受を始めるアプリが**記録の無い残骸**として
        // 残り、次の供給がそのポートを空きと誤認して衝突する(受け手報告の never joined)。
        // 失敗時は呼び手(BridgeProvisioner)が terminate と記録の削除まで行う。
        // **sourceDigest も残す**: これが無いと、次の run が「ソースが変わったのに稼働中の
        // ブリッジを再利用する」= 変更が1度も実行されないまま緑になる(InAppBridgeState 冒頭)
        InAppBridgeState.write(stateDir: stateDir, port: port, udid: udid, bundleID: bundleID,
                               sourceDigest: try? BridgeSourceSet.inApp.digest(repoRoot: repoRoot))
        let waitStart = clock.now
        do {
            let probe = SimulatorAppProcess.recoveryProbe(simulatorUDID: udid)
            let appIsRunning: (@Sendable () async -> Bool?)? = probe.map { probe in
                { @Sendable () async -> Bool? in await probe(bundleID) }
            }
            try await waitUntilReady(appIsRunning: appIsRunning)
        } catch let InAppLauncherError.notReady(detail) {
            // **一次原因を添える**: 「did not respond in time: connection refused」の裏が
            // アプリの即死(例: ランタイム共有キャッシュ破損の dyld エラー = OS_REASON_DYLD。
            // simctl shutdown→boot で回復)でも、素の文言からは見えず simctl のログを手で
            // 掘ることになる(受け手報告)。ここは bundleID を知っている唯一の層。
            // 30 秒待った後なので .ips の書き込み遅延(約2秒)はもう待たなくてよい
            throw InAppLauncherError.notReady(crashAnnotated(detail, bundleID: bundleID))
        }
        let waitMs = DurationConversion.milliseconds(clock.now - waitStart)
        return LaunchTiming(actionMs: actionMs, waitMs: waitMs, relaunchedAfterUnconfirmedLaunch: relaunchedAfterUnconfirmed,
                            inAppBridgeRefusedBeforeLaunch: refusedBefore)
    }

    /// 「誰も待ち受けていない」と確定できたときだけ true。根拠は connect の `.refused` だけ(時間切れ・溢れた待受は
    /// 一時停止・高負荷でも起きる = `BridgeDiscovery.connectProbe`)
    static func bridgeRefused(port: UInt16, repoRoot: URL) -> Bool {
        BridgeDiscovery.connectProbe(port: port, repoRoot: repoRoot) == .refused
    }

    /// 起こし直しに要る供給の記録のうち無いもの(順序は固定)。純粋関数
    static func missingRelaunchRecords(port: UInt16, signedDylibName: String, signedDylibExists: Bool,
                                       hasEndpointToken: Bool) -> [String] {
        [signedDylibExists ? nil : "the signed dylib \(signedDylibName)",
         hasEndpointToken ? nil : "the bridge endpoint with its token (.fleetest/bridge-\(port).endpoint)"].compactMap { $0 }
    }

    /// 実機 in-app。**署名・配置・iproxy は供給(親プロセス)でだけ行い**、シナリオ(サンドボックスの中)の
    /// 起こし直しは devicectl の起動だけにする —— サンドボックスはキーチェーン(codesign)も iproxy の
    /// spawn も通さないため。初回(台帳が無い)は full、以降は token と container パスを台帳から再利用する。
    @discardableResult
    private func relaunchPhysical(bundleID: String) async throws -> LaunchTiming {
        // 再利用: 供給で署名済みの dylib がホストに残っていれば、**毎回コンテナへコピーし直して**起動する。
        // clearAppData は実機ではアプリの再インストール = データコンテナごと消えるので、置きっぱなしの
        // パスを使い回すと注入なしで起動して落ちる。コピーはサンドボックスでも許す(codesign は供給だけ)
        let signed = Self.signedDylibPath(repoRoot: repoRoot, port: port)
        // Wi-Fi だけの実機は供給(`wired` を渡す経路)なら、署名済み dylib と endpoint の再利用より前に断る(古い記録が残っていると素通りした)。
        // 供給の署名と端末への書き込み(`copyDylibToContainer`)より前でもある(断る回に端末へ書かない)。in-app は宣言を書かないので待っても来ない
        if wired == false { throw IOSDeviceTransportError.inAppNeedsUSB(port: port) }
        if FileManager.default.fileExists(atPath: signed.path),
           let endpoint = BridgeEndpoint.recorded(port: port, repoRoot: repoRoot), let token = endpoint.token {
            let clock = ContinuousClock()
            let copyStart = clock.now
            let containerPath = try copyDylibToContainer(signed: signed, bundleID: bundleID)
            let copyMs = DurationConversion.milliseconds(clock.now - copyStart)
            return try await launchPhysical(bundleID: bundleID, containerPath: containerPath,
                                            token: token, endpoint: endpoint, setupMs: copyMs)
        }
        // 初回(供給・親): 署名(か発行側の署名済みの写し)→ データコンテナへ配置 → iproxy トンネル → 起動 → 到達待ち
        guard let appBundle else {
            // 起こし直し(シナリオ)なら供給の記録が欠けたときにだけ来る。初回の供給からも来るので帰属は言わず、無い記録だけを並べる
            let missing = Self.missingRelaunchRecords(
                port: port, signedDylibName: signed.lastPathComponent,
                signedDylibExists: FileManager.default.fileExists(atPath: signed.path),
                hasEndpointToken: BridgeEndpoint.recorded(port: port, repoRoot: repoRoot)?.token != nil)
            if missing.isEmpty { throw InAppLauncherError.launchFailed("no app bundle to sign the in-app dylib against") }
            throw InAppLauncherError.relaunchRecordsMissing(port: port, missing: missing)
        }
        // 初回の供給は接続の種類を渡される(渡されていなければ張れない = 上の断りは供給の経路だけで効く)
        guard let wired else {
            throw InAppLauncherError.launchFailed("the first-time supply needs to know whether the device is connected by USB or Wi-Fi")
        }
        let info = InAppCodeSign.inspect(appBundle: appBundle,
                                         sourceDigest: try? BridgeSourceSet.inApp.digest(repoRoot: repoRoot))
        let clock = ContinuousClock()
        let setupStart = clock.now
        let signedNew: URL
        if let identity = info.identitySHA1 {
            let deviceDylib = Self.dylibPath(repoRoot: repoRoot, physical: true)
            guard FileManager.default.fileExists(atPath: deviceDylib.path) else {
                throw InAppLauncherError.dylibMissing(deviceDylib.path)
            }
            signedNew = try InAppCodeSign.signedCopy(
                deviceDylib: deviceDylib, identitySHA1: identity,
                outputDir: Self.signedDylibPath(repoRoot: repoRoot, port: port).deletingLastPathComponent(),
                basename: "libFTInAppBridge-\(port).dylib")
        } else if let presigned = info.presignedDylib {
            // シナリオの起こし直しは per-port の置き場から再コピーするので、同じ場所へ写す
            signedNew = Self.signedDylibPath(repoRoot: repoRoot, port: port)
            try FileManager.default.createDirectory(at: signedNew.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: signedNew)
            try FileManager.default.copyItem(at: presigned, to: signedNew)
        } else {
            // 供給が inspect で注入可を確かめてから in-app を選ぶので、ここへは来ない(保険)
            throw InAppLauncherError.launchFailed("the app is not injectable (\(info.reason ?? "unknown")); it should have fallen back to XCUITest")
        }
        let containerPath = try copyDylibToContainer(signed: signedNew, bundleID: bundleID)
        let setupMs = DurationConversion.milliseconds(clock.now - setupStart)
        let token = BridgeAPI.makeBridgeToken()
        // iproxy トンネルを張り endpoint(token 入り)を台帳へ記録する。XCUITest 実機と同じ経路を流用。
        // **起動より先に張る**(起動は devicectl なのでトンネルに依らず、以降の到達待ちにトンネルが要る)
        let endpoint = try await IOSDeviceTransport.establish(
            port: port, deviceUDID: udid, repoRoot: repoRoot, wired: wired, token: token,
            keepPeerPorts: keepPeerPort.map { [$0] } ?? [])
        return try await launchPhysical(bundleID: bundleID, containerPath: containerPath,
                                        token: token, endpoint: endpoint, setupMs: setupMs)
    }

    /// 署名済み dylib(供給が per-port で署名して残す。シナリオの起こし直しはこれをコンテナへ再コピーする)
    static func signedDylibPath(repoRoot: URL, port: UInt16) -> URL {
        repoRoot.appendingPathComponent("InAppBridge/build/signed/libFTInAppBridge-\(port).dylib")
    }

    /// devicectl で注入起動して /status 到達を待つ(供給・シナリオの共通部分)。
    /// `setupMs` は供給の署名・配置ぶん(再利用時は 0)で actionMs に足す
    private func launchPhysical(bundleID: String, containerPath: String, token: String,
                                endpoint: BridgeEndpoint, setupMs: Int) async throws -> LaunchTiming {
        let clock = ContinuousClock()
        let actionStart = clock.now
        var env = [
            "DYLD_INSERT_LIBRARIES": containerPath,
            ProcessEnvironmentKey.port: "\(port)",
            ProcessEnvironmentKey.ownerRepo: repoRoot.path,
            BridgeAPI.bindAllEnvKey: "1",
            BridgeAPI.bridgeTokenEnvKey: token,
        ]
        if let webViewDOM = ProcessInfo.processInfo.environment[ProcessEnvironmentKey.webViewDOM] {
            env[ProcessEnvironmentKey.webViewDOM] = webViewDOM
        }
        try deviceLaunch(bundleID: bundleID, environment: env)
        let actionMs = setupMs + DurationConversion.milliseconds(clock.now - actionStart)
        InAppBridgeState.write(stateDir: stateDir, port: port, udid: udid, bundleID: bundleID,
                               sourceDigest: try? BridgeSourceSet.inApp.digest(repoRoot: repoRoot))
        let waitStart = clock.now
        do {
            try await waitUntilReady(endpoint: endpoint)
        } catch let InAppLauncherError.notReady(detail) {
            throw InAppLauncherError.notReady(crashAnnotated(detail, bundleID: bundleID))
        }
        return LaunchTiming(actionMs: actionMs, waitMs: DurationConversion.milliseconds(clock.now - waitStart))
    }


    /// 署名済み dylib をアプリのデータコンテナ(`tmp/`)へ置き、デバイス上の絶対パスを返す。
    /// **コマンド形は固定**(サンドボックスの DevicectlPolicy の許可表と1対1)
    private func copyDylibToContainer(signed: URL, bundleID: String) throws -> String {
        let result = try Shell.run([
            "xcrun", "devicectl", "device", "copy", "to", "--device", udid,
            "--source", signed.path, "--destination", "tmp/libFTInAppBridge.dylib",
            "--domain-type", "appDataContainer", "--domain-identifier", bundleID,
            "--json-output", "-", "-q",
        ], timeout: 120)
        guard result.status == 0 else {
            let message = "devicectl copy to failed:\n\(result.tail)"
            throw Self.copyFailure(message, output: result.output)
        }
        guard let data = result.output.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let r = json["result"] as? [String: Any],
              let dest = r["destination"] as? String else {
            throw InAppLauncherError.launchFailed("devicectl copy to: could not read the destination path")
        }
        return dest.replacingOccurrences(of: "file://", with: "")
    }

    /// devicectl で注入起動(既存プロセスは終了)。**コマンド形は固定**(DevicectlPolicy の許可表と1対1)。
    /// `--environment-variables` は JSON 1引数(値にスペースを含まないので引用は不要)
    private func deviceLaunch(bundleID: String, environment: [String: String]) throws {
        let envJSON = String(data: try JSONSerialization.data(withJSONObject: environment, options: [.sortedKeys]),
                             encoding: .utf8) ?? "{}"
        let result = try Shell.run([
            "xcrun", "devicectl", "device", "process", "launch", "--device", udid,
            "--terminate-existing", "--environment-variables", envJSON, bundleID, "-q",
        ], timeout: 120)
        guard result.status == 0 else { throw InAppLauncherError.launchFailed("devicectl process launch failed:\n\(result.tail)") }
    }

    /// InAppDriver.crashAnnotated と同型(あちらは切断直後なのでポーリングが要る。こちらは
    /// waitUntilReady のタイムアウト後 = クラッシュから数十秒経っているので1回だけ引く。
    /// 窓は待った時間ぶん広くとる — 即死は待ちの先頭で起きている)
    private func crashAnnotated(_ detail: String, bundleID: String) -> String {
        // .ips はこの Mac の Simulator のものしか引けない(実機で探すと確かめないまま「落ちたかも」と言う)
        guard !physical else { return detail }
        guard let hit = SimulatorCrashReport.findRecent(bundleID: bundleID,
                                                        udid: udid == "booted" ? nil : udid,
                                                        within: 60) else {
            if udid != "booted",
               let rewritten = SimulatorAppProcess.rewrittenReportCrash(bundleID: bundleID, udid: udid, within: 60) {
                LastAppCrash.shared.record(rewritten)
                return detail + " / " + (rewritten.summary ?? "")
            }
            return detail + " (\(bundleID): " + SimulatorAppProcess.noCrashReportYet(withinSeconds: 60) + ")"
        }
        let suffix = hit.reason.map { " (\($0))" } ?? ""
        LastAppCrash.shared.record(AppCrashRecord(evidence: .crashReport, path: hit.path, summary: hit.reason))
        return detail + " / the app crashed on launch: \(hit.path)\(suffix)"
    }

    /// CoreSimulator 直叩き優先(simctl launch 883〜909ms → ほぼ0ms・実測)。次点は devicectl(simctl 1.05 秒 → 0.54 秒・7台同時の中央値)。
    /// **フォールバックするのは「シムが使えない」ときだけ**(nil)。起動そのものの失敗は投げる
    /// (撃ち直すと、届いていた場合に二重起動になる = DR-136)。
    /// **simctl へ倒すのは devicectl が「デバイスを知らない」と答えたときと、10004 の後にアプリが居ないと確かめたときだけ**
    /// (どちらも何も届いていないと確定している)。
    /// FT_SIMULATOR_CONTROL=simctl は直叩きを止めるだけ(devicectl へ進む。simctl へ戻す口は無い)。
    /// 環境変数は接頭辞なしで持つ(CoreSimulator・devicectl はそのまま。simctl だけ SIMCTL_CHILD_ を前置する)。
    /// **コマンド形は固定**(`DevicectlPolicy` の許可表と1対1。`--environment-variables` の中身は許可表が検める)
    /// **devicectl が pid を取れなかった(10004)ときは到達待ちで救わない** —— in-app ブリッジは起動ごとの印を /status に持たないので、
    /// `--terminate-existing` が効かずに残った前のインスタンスが ready を答えると、前の状態のまま緑になる。
    /// アプリのプロセスが居ず、落ちた記録も無いと確かめたときだけ simctl で1回起こし直す(`unconfirmedLaunchFollowUp`・DR-260)。
    /// 戻り値は起こし直したか(注記の材料)
    private func launchViaCoreSimOrDevicectl(bundleID: String, environment: [String: String]) throws -> Bool {
        if let result = CoreSimAppControl.launch(
            udid: udid, bundleID: bundleID, environment: environment, terminateRunningProcess: true) {
            guard result.success else {
                throw Self.launchFailure(tail: result.error ?? "unknown", bundleID: bundleID, udid: udid)
            }
            return false
        }
        let envJSON = String(data: try JSONSerialization.data(withJSONObject: environment, options: [.sortedKeys]),
                             encoding: .utf8) ?? "{}"
        let viaDevicectl: Shell.Result
        if Self.injectsUnconfirmedLaunch(ProcessInfo.processInfo.environment) {
            // 届かなかった 10004 の形を作る: 撃たずにアプリを止め、10004 の出力を返す
            try BridgeClient.stopOnSimulator(bundleID: bundleID, target: udid, purpose: "for \(Self.unconfirmedLaunchInjectionKey)")
            viaDevicectl = Shell.Result(status: 1, output: Self.injectedUnconfirmedLaunchOutput)
        } else {
            do {
                viaDevicectl = try Shell.run([
                    "xcrun", "devicectl", "device", "process", "launch", "--device", udid,
                    "--terminate-existing", "--environment-variables", envJSON, bundleID, "-q",
                ], timeout: Self.simulatorDevicectlLaunchTimeoutSeconds)
            } catch ShellError.timedOut {
                throw Self.launchFailure(
                    tail: "devicectl process launch did not finish within \(Int(Self.simulatorDevicectlLaunchTimeoutSeconds))s;"
                        + " not retried, since the launch may have reached the app", bundleID: bundleID, udid: udid)
            }
        }
        var relaunched = false
        switch Self.devicectlLaunchDisposition(status: viaDevicectl.status, output: viaDevicectl.output) {
        case .launched: return false
        case .unconfirmed:
            switch Self.followUpAfterUnconfirmedLaunch(udid: udid, bundleID: bundleID) {
            case .relaunch: relaunched = true
            case .fail(let why):
                throw Self.launchFailure(
                    tail: "devicectl could not determine the launched process (CoreDeviceError 10004); not retried, since \(why):"
                        + " \(viaDevicectl.tail)", bundleID: bundleID, udid: udid)
            }
        case .failed: throw Self.launchFailure(tail: viaDevicectl.tail, bundleID: bundleID, udid: udid)
        case .unknownDevice: break
        }
        // --terminate-running-process で terminate+launch を1コールに。
        // Shell.run は /usr/bin/env 経由なので、先頭に NAME=VALUE を置けば launch されるアプリへ
        // SIMCTL_CHILD_* が伝わる
        let simctlEnv = environment.map { "SIMCTL_CHILD_\($0.key)=\($0.value)" }
        var finished: Shell.Result?
        var why = "it timed out after \(Int(SimctlTimeout.launch))s"
        do {
            finished = try Shell.run(simctlEnv + [
                "xcrun", "simctl", "launch", "--terminate-running-process", udid, bundleID,
            ], timeout: SimctlTimeout.launch)
        } catch ShellError.timedOut {}
        // サンドボックスの中の時間切れは代行の終了コードで来る
        if let status = finished?.status, status == SandboxBroker.didNotCompleteStatus {
            why = finished?.tail ?? why
            finished = nil
        }
        guard let result = finished else {
            throw Self.launchFailure(
                tail: "simctl launch did not complete (\(why));"
                    + " not retried, since the launch may have reached the app", bundleID: bundleID, udid: udid)
        }
        guard result.status == 0 else {
            let prefix = relaunched ? "simctl launch after devicectl's CoreDeviceError 10004 failed: " : ""
            throw Self.launchFailure(tail: prefix + result.tail, bundleID: bundleID, udid: udid)
        }
        return relaunched
    }

    /// 陽性対照の注入口(DR-260 の起こし直しは 10004 が狙って出せないので、緑の run では1度も通らない)。"1" のとき Simulator の
    /// devicectl の起動を撃たず、アプリを止めてから 10004 が返ったものとして扱う。CoreSimulator 直叩きが効く経路(供給の親)には効かない
    static let unconfirmedLaunchInjectionKey = "FT_FAKE_DEVICECTL_10004"
    static let injectedUnconfirmedLaunchOutput = "ERROR: The process identifier of the launched application could not be determined."
        + " It may have already terminated. (com.apple.dt.CoreDeviceError error 10004 (0x2714)) [injected by FT_FAKE_DEVICECTL_10004]"

    static func injectsUnconfirmedLaunch(_ environment: [String: String]) -> Bool {
        environment[unconfirmedLaunchInjectionKey] == "1"
    }

    /// 10004 の後に落ちた記録を探す窓(秒)。根拠: 起動のコマンド自体は 1 秒未満(PT-13)で、報告の待ちが最大 4 秒
    /// (`SimulatorAppProcess.awaitCrashReport`)。その和を覆い、前のシナリオの落ちた記録は拾いにくい長さ。拾ったら起こし直さない側に倒れる
    static let unconfirmedLaunchCrashWindowSeconds: TimeInterval = 10

    /// 10004 の後に聞く(同期で最大 4 秒 + launchctl の 5 秒 × 2)。落ちたアプリはクラッシュの報告を書く間(0.2〜0.5 秒)プロセスが
    /// 残るので、報告を待ってから生死を聞く
    static func followUpAfterUnconfirmedLaunch(udid: String, bundleID: String) -> UnconfirmedLaunchFollowUp {
        let crashed = SimulatorAppProcess.awaitCrashReport(
            bundleID: bundleID, udid: udid, within: unconfirmedLaunchCrashWindowSeconds) != nil
            || SimulatorAppProcess.rewrittenReportCrash(
                bundleID: bundleID, udid: udid, within: unconfirmedLaunchCrashWindowSeconds) != nil
        return unconfirmedLaunchFollowUp(running: SimulatorAppProcess.isRunning(udid: udid, bundleID: bundleID), crashed: crashed)
    }

    enum UnconfirmedLaunchFollowUp: Equatable {
        case relaunch
        /// 起こし直さない理由(失敗の文に入る)
        case fail(String)
    }

    /// 10004 の後の扱い(純粋関数)。**起こし直すのは、アプリのプロセスが居ない(false)と答え、落ちた記録も無いときだけ** ——
    /// 居る・答えが無いなら届いたか分からない(DR-136)。落ちた記録があれば起動は届いて落ちた(起こし直すと2回目の起動になり、
    /// 起動の失敗がクラッシュとして残らない)
    static func unconfirmedLaunchFollowUp(running: Bool?, crashed: Bool) -> UnconfirmedLaunchFollowUp {
        if crashed { return .fail("the app left a crash report after the launch") }
        switch running {
        case .some(false): return .relaunch
        case .some(true): return .fail("the app process is running, so the launch may have reached it")
        case .none: return .fail("whether the app process is running could not be read, so the launch may have reached it")
        }
    }

    /// Simulator への devicectl の起動の上限(秒)。根拠: 中央値は 0.54 秒(7台同時・PT-13)だが、Simulator の起動直後は全コア 100% が
    /// 約 1.5 分続く(M1Max の実測)ので、その間のコールド起動を切らない長さ。置き換える前の simctl には上限が無かった。
    /// 尽きたら子を止め、時間切れを名指す起動の失敗にする(撃ち直さない = 届いていたかもしれない)
    static let simulatorDevicectlLaunchTimeoutSeconds: Double = 120

    enum DevicectlLaunchDisposition: Equatable {
        case launched
        /// pid を取れなかった(10004)。扱いは `unconfirmedLaunchFollowUp`
        case unconfirmed
        /// 何も届いていないと確定(デバイスを知らない)。simctl で撃ってよい
        case unknownDevice
        case failed
    }

    /// devicectl `process launch` の結果の分類(純粋関数)。最上位のエラーのコードだけで決める
    static func devicectlLaunchDisposition(status: Int32, output: String) -> DevicectlLaunchDisposition {
        if status == 0 { return .launched }
        if DevicectlErrorDomains.indicatesLaunchedProcessUnknown(output) { return .unconfirmed }
        return DevicectlErrorDomains.indicatesUnknownDevice(output) ? .unknownDevice : .failed
    }

    /// 実機の `copy to` の失敗の分類。devicectl のエラーのドメインがコンテナ不在なら入っていないと名指す(取れなければ従来の文)
    static func copyFailure(_ message: String, output: String) -> InAppLauncherError {
        DevicectlErrorDomains.indicatesNotInstalled(output) ? .appNotInstalled(message) : .launchFailed(message)
    }

    /// Simulator の起動失敗の分類。**失敗の経路でだけ**インストールの有無を照会する(終了コードで判定。確かめられなければ従来の文)
    static func launchFailure(tail: String, bundleID: String, udid: String) -> InAppLauncherError {
        launchFailure(tail: tail, verdict: InstalledAppCheck.simulatorInstallVerdict(udid: udid, bundleID: bundleID))
    }

    /// 純粋関数: 入っていないと確かめられたときだけ `appNotInstalled`(`.unknown` は従来の `launchFailed`)
    static func launchFailure(tail: String, verdict: InstalledAppCheck.InstallVerdict) -> InAppLauncherError {
        verdict == .notInstalled ? .appNotInstalled(tail) : .launchFailed(tail)
    }

    /// **止まったと言えるのは simctl が 0 を返したか、失敗の後に「居ない」と確かめられたときだけ**(simctl は動いていない
    /// アプリにも非 0 を返すので、非 0 だけでは失敗と言えない)。居る・確かめられない(nil)は投げる —— 飲むと terminateApp が
    /// 止まっていないアプリのまま緑になる。後始末の呼び手は `try?` で飲む
    public func terminate(bundleID: String) throws {
        if physical {
            do { _ = try IOSPhysicalRunningApps.terminate(udid: udid, bundleID: bundleID, timeout: 15) }
            catch { throw InAppLauncherError.terminateFailed("\(error)") }
            return
        }
        let result = try? Shell.run(["xcrun", "simctl", "terminate", udid, bundleID], timeout: 15)
        let udid = self.udid
        if let failure = Self.terminateFailure(status: result?.status, tail: result?.tail ?? "simctl did not answer",
                                               stillRunning: { SimulatorAppProcess.isRunning(udid: udid, bundleID: bundleID) }) {
            throw InAppLauncherError.terminateFailed(failure)
        }
    }

    /// 純粋関数(生死の照会は失敗のときだけ撃つ): nil = 止まった・文字列 = 止まったと言えない理由
    static func terminateFailure(status: Int32?, tail: String, stillRunning: () -> Bool?) -> String? {
        if status == 0 { return nil }
        switch stillRunning() {
        case .some(false): return nil
        case .some(true): return "simctl terminate failed and the app is still running: \(tail)"
        case nil: return "simctl terminate failed and whether the app stopped could not be confirmed"
            + " (launchctl list did not answer): \(tail)"
        }
    }

    /// 失敗は飲む(呼び手は後始末・撃ち直しの前段で、止められなくても次の手が理由を言う)。実体は IOSPhysicalRunningApps.terminate
    public static func terminateOnPhysicalDevice(udid: String, bundleID: String) {
        _ = try? IOSPhysicalRunningApps.terminate(udid: udid, bundleID: bundleID, timeout: 15)
    }

    /// 実機は endpoint(iproxy のループバック + token)へ、シミュレータはループバックへ到達待ちする
    /// 待ちの途中でアプリのプロセスの生死を聞く間隔(秒)と、「居ない」を確定するのに要る連続回数。
    /// 間隔: 照会は `simctl spawn launchctl list`(同期・最大 5 秒)で毎周(80ms)撃つと重い。死が分かるのが 1 秒遅れても、
    /// 30 秒待ち切るより十分早い。回数: 起こし直しの直後は launchd の表に新旧のラベルが入れ替わる瞬間がありうるので、
    /// 1 回の「居ない」では確定しない(2 回続いて初めて死と言う = 最短で 1 秒後)
    static let processProbeIntervalSeconds: TimeInterval = 1
    static let processGoneConfirmations = 2

    /// 待ちの途中で「アプリが死んでいる」と確定したときの文(`notReady` の detail)
    static let appExitedDetail = "the app process exited before the in-app bridge answered"
        + " (launchd lists no running process for it) — it was killed or crashed right after launch"

    public func waitUntilReady(endpoint: BridgeEndpoint? = nil, timeout: TimeInterval = 30,
                               appIsRunning: (@Sendable () async -> Bool?)? = nil) async throws {
        let client: BridgeClient
        if let endpoint {
            client = BridgeClient(endpoint: endpoint, timeoutSeconds: 3, physicalUDID: physical ? udid : nil)
        } else {
            client = BridgeClient(port: port, timeoutSeconds: 3)
        }
        let deadline = Date().addingTimeInterval(timeout)
        var lastError: Error?
        var nextProbe = Date().addingTimeInterval(Self.processProbeIntervalSeconds)
        var goneCount = 0
        while Date() < deadline {
            // **プロセスの死は launchd の事実で確かめ、ブリッジの応答だけを待って 30 秒使い切らない**。
            // 判定できない(nil)ときは生きているとも死んでいるとも言わず、待ち続ける
            if let appIsRunning, Date() >= nextProbe {
                nextProbe = Date().addingTimeInterval(Self.processProbeIntervalSeconds)
                if await appIsRunning() == false {
                    goneCount += 1
                    if goneCount >= Self.processGoneConfirmations { throw InAppLauncherError.notReady(Self.appExitedDetail) }
                } else {
                    goneCount = 0
                }
            }
            do {
                // **答えた相手が自分の注入先かも見る**: ポートが別の端末のブリッジに使われていると、その `ready` で
                // 起動できたと読み、以後の操作が別の端末へ届く(ポートは端末をまたいで使い回され、台帳は古いまま残る)。
                // udid を申告しない旧ブリッジは従来どおり ready だけで判断する
                let status = try await client.status()
                if status.ready, Self.isOwnBridge(reportedUDID: status.udid, udid: udid) { return }
                if status.ready { lastError = InAppLauncherError.notReady("port \(port) is answered by another device (\(status.udid ?? "?"))") }
            } catch { lastError = error }
            // 80ms 間隔(ready 検知の遅れは平均でこの半分。300ms だと最大 +300ms 遅れる)
            try await Task.sleep(nanoseconds: 80_000_000)
        }
        throw InAppLauncherError.notReady(lastError.map(BridgeClient.readinessDetail) ?? "no response")
    }
}

extension InAppLauncher {
    /// 起動待ちで答えた相手が、注入した端末のブリッジか(udid の申告が無ければ判断しない = true)
    static func isOwnBridge(reportedUDID: String?, udid: String) -> Bool {
        guard let reportedUDID else { return true }
        return reportedUDID.caseInsensitiveCompare(udid) == .orderedSame
    }
}

extension InAppLauncherError: StepFailureKindProviding {
    /// **起動後の ready 待ちが尽きた(`notReady`)だけ名乗る** —— 注入起動したアプリが ready にならなかった事実
    /// (起動直後の SIGKILL・別デバイスの応答など)で、同じ原因が `exist` 等で出た回は `driver-unreachable` で
    /// 振り直されるので揃える。クラッシュの証拠(`appCrash`)がある回は RunOrchestrator が振り直さず赤にする。
    /// それ以外(ビルド・起動コマンドの失敗・dylib 欠落)は端末やアプリの一過性と言えないので名乗らない(nil)
    public var stepFailureKind: StepFailureKind? {
        switch self {
        case .notReady: return .driverUnreachable
        case .dylibMissing, .repoRootInvalid, .buildFailed, .buildInterrupted, .bootFailed, .launchFailed, .relaunchRecordsMissing, .appNotInstalled, .terminateFailed: return nil
        }
    }
}

public enum InAppLauncherError: Error, LocalizedError {
    case dylibMissing(String)
    case repoRootInvalid(String)
    case buildFailed(String)
    /// run の中断でビルドを止めた(`BuildAbort`)。ビルドの失敗ではない
    case buildInterrupted
    case bootFailed(String)
    case launchFailed(String)
    /// 実機の起こし直しに要る供給の記録(署名済み dylib・endpoint の token)が無い(`bridge down` 等で消えた・供給を通っていない)。端末の不調やアプリの落ちではない
    case relaunchRecordsMissing(port: UInt16, missing: [String])
    /// 起動に失敗し、アプリがこのデバイスに入っていないと確かめられた(`InstalledAppCheck` の判定が `.notInstalled`)
    case appNotInstalled(String)
    case notReady(String)
    /// アプリを止められたと確かめられなかった(`terminate(bundleID:)`)
    case terminateFailed(String)

    public var errorDescription: String? {
        switch self {
        case .dylibMissing(let path):
            return "the in-app bridge dylib was not found (build it with InAppBridge/build.sh): \(path)"
        case .repoRootInvalid(let root):
            return "\(root) has no InAppBridge/build.sh. "
                + "This must be the root of the tool itself (the fleetest clone)"
                + " — not the root of the scenario package. "
                + "If it cannot be resolved, set the clone root via the FT_TOOL_ROOT environment variable"
        case .buildFailed(let tail):
            return "InAppBridge/build.sh failed:\n\(tail)"
        case .buildInterrupted:
            return "InAppBridge/build.sh was stopped by the run interruption"
        case .bootFailed(let tail):
            return "could not boot the simulator (simctl bootstatus -b):\n\(tail)"
        case .launchFailed(let tail):
            return "the injected app launch failed"
                + " (the install was verified during provisioning, so look for device trouble "
                + "or an app crash):\n\(tail)"
        case .relaunchRecordsMissing(let port, let missing):
            return "the injected app cannot be relaunched: the bridge records for port \(port) are gone"
                + " (e.g. after `fleetest bridge down`, or the port was never supplied) — not found: "
                + missing.joined(separator: ", ")
                + ". The bridge has to be supplied again (`fleetest bridge up`, or a new run)"
        case .appNotInstalled(let tail):
            return "the injected app launch failed because the app is not installed on this device"
                + " (it may have been removed after provisioning, e.g. by removeApp() — including in a previous scenario)."
                + " Install it with installApp(), or install it again before launching after removeApp():\n\(tail)"
        case .notReady(let detail):
            return "the in-app bridge did not respond in time: \(detail)"
        case .terminateFailed(let detail):
            return "could not stop the app: \(detail)"
        }
    }
}
