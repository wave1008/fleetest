// BridgeClient のアプリのライフサイクル・シミュレータ操作・URL・システム UI(AppDriver の前半)。

import Foundation
import FTCore
import Synchronization

extension BridgeClient {
    public func status() async throws -> StatusResponse {
        try await get("/status", timeout: sessionTimeout)
    }

    /// 短いタイムアウトでの /status プローブ。バックグラウンドで iOS に suspend された in-app
    /// アプリは TCP 接続は受理するが応答しないため、既定 sessionTimeout(45s)では無限待ちになる。
    /// 呼び出し側は無応答を「不明」として扱う(inapp-boost モードの注入先判定を参照)。
    /// 確実に短時間で切るため config 側も短くした BridgeClient から呼ぶこと。
    public func status(timeout: TimeInterval) async throws -> StatusResponse {
        try await get("/status", timeout: timeout)
    }

    /// in-app ブリッジの戻る身振りの事実(GET /backgesture。XCUITest ブリッジは 404)
    public func backGestureFacts(timeout: TimeInterval) async throws -> BackGestureFactsResponse {
        try await get("/backgesture", timeout: timeout)
    }

    /// アプリを残してデータだけ消す。**シミュレータ専用**(実機は同等の手段が devicectl に無い)。
    /// `simctl get_app_container … data` が指すコンテナの**中身**を消す(コンテナ自体と OS の印は残す —
    /// 印を失うと、次の Simulator の起動で OS がコンテナごと消す)。
    /// **uninstall + install は使わない**: in-app ブリッジでは dylib 注入ごと消え、
    /// 再インストールに appPath が要る(DSL からは持っていない)
    public func clearAppData(bundleID: String) async throws {
        // **デバイス名は終了より先に採る**: 終了するとブリッジが応答しなくなる経路がある
        // (in-app ブリッジは対象アプリのプロセス内に住む)
        let device = try await simulatorTarget()
        // 起動中に消すとプロセスが保持している状態が書き戻る。ランナーのセッションを閉じる(セッションの外で
        // 起動したアプリには効かないので、確実な終了は clearAppDataOnSimulator が持つ)。
        // **閉じるのは消す相手がセッションのアプリのときだけ**: ランナーの terminate は名指しできず、別のアプリ B を
        // 消すときに撃つと前面で操作中の A を黙って終了させる(次の ft_snapshot が A を冷起動した木を返す)
        let sessionBundleID = (try? await status(timeout: 3))?.sessionBundleID
        if Self.shouldCloseSessionBeforeClearing(sessionBundleID: sessionBundleID, clearing: bundleID) {
            try? await terminate()
        }
        try clearAppDataOnSimulator(bundleID: bundleID, target: device)
    }

    /// clearAppData の前にランナーのセッションを閉じてよいか。セッションのアプリを消すときだけ(nil = セッション無し・
    /// 状態が採れない = 閉じる相手が分からないので閉じない。確実な終了は `stopOnSimulator` が持つ)
    static func shouldCloseSessionBeforeClearing(sessionBundleID: String?, clearing bundleID: String) -> Bool {
        sessionBundleID == bundleID
    }

    /// 権限(TCC)を未許可へ戻す。**データコンテナの外(デバイスの TCC.db)にあるので
    /// コンテナを消しても権限は残る** — これをやらないと「Android では権限ダイアログが出るのに
    /// iOS では出ない」という OS 差が黙って生まれる(Android の `pm clear` は権限もリセットする)
    public func resetPrivacyOnSimulator(bundleID: String, target: String) throws {
        let result: Shell.Result
        do {
            result = try Shell.run(
                ["xcrun", "simctl", "privacy", target, "reset", "all", bundleID],
                timeout: SimctlTimeout.command)
        } catch ShellError.timedOut {
            result = Shell.Result(status: SandboxBroker.didNotCompleteStatus,
                                  output: "it did not finish within \(Int(SimctlTimeout.command))s")
        }
        guard result.status == 0 else {
            let remains = result.status == SandboxBroker.didNotCompleteStatus
                ? "may remain, so permission dialogs may not reappear" : "remain, so permission dialogs will not reappear"
            throw DriverError.badResponse(status: Int(result.status),
                body: "simctl privacy reset failed (app data was cleared but permissions \(remains)): \(result.tail)")
        }
    }

    /// /status のデバイス名が指す相手。**名前をそのまま simctl へ渡さない**ための解決。
    /// 渡してしまうと、実機に繋がっているときは「Invalid device」という的外れな失敗になり、
    /// **同名のシミュレータが起動していればそちらを操作してしまう**
    enum ResolvedTarget: Equatable {
        case simulator(udid: String)
        case physical(udid: String)
        /// カタログ自体が引けない(別種の故障)。名前をそのまま simctl へ渡す
        case unknown(name: String)
    }

    /// **install / uninstall / clearAppData の対象特定はここに一本化する**(3箇所が
    /// 同じ「名前で引いて、見つからなければ名前のまま」を持っていた)。
    /// **実機一覧は遅延評価**: `SimulatorCatalog.devices()` はシミュレータしか返さないので
    /// 実機は devicectl 側を引く必要があるが、毎回引くと数百 ms 乗る。シミュレータに
    /// 同名が居ない = 実機の可能性がある、というときだけ引く
    static func resolveTarget(named device: String, simulators: [SimDeviceInfo]?,
                              physicalDevices: () -> [IOSPhysicalDeviceInfo]?) -> ResolvedTarget {
        guard let simulators else { return .unknown(name: device) }
        if let simulator = simulators.first(where: { $0.booted && !$0.physical && $0.name == device }) {
            return .simulator(udid: simulator.udid)
        }
        if let phone = physicalDevices()?.first(where: { $0.name == device }) {
            return .physical(udid: phone.deviceCtlIdentifier)
        }
        return .unknown(name: device)
    }

    /// **ブリッジに聞かずに決まる対象**(呼び出し側が UDID を知っている場合)。nil = 聞くしかない。
    /// install/uninstall/clearAppData の対象特定が `status()` に依存していると、
    /// `removeApp()` でアプリごと in-app ブリッジを消した直後の `installApp()` が
    /// 「接続拒否」で落ちる。親(ワーカー)は UDID を知っているので、ここで使い切る
    static func knownTarget(physicalUDID: String?, simulatorUDID: String?) -> ResolvedTarget? {
        if let physicalUDID { return .physical(udid: physicalUDID) }
        if let simulatorUDID { return .simulator(udid: simulatorUDID) }
        return nil
    }

    /// **`/status` からの対象特定**(`knownTarget` が無いときの唯一の入口。BridgeDiscovery.resolveUDID
    /// と同じ優先順位を simctl/devicectl の対象特定へ適用する)。
    /// ① `status.udid`(シミュレータの自己申告。常に最新なので記録より必ず優先) →
    /// ② `recordedPhysicalUDID`(実機専用の補完。実機の `/status` は UDID を申告できないため、
    ///    `BridgeDeviceRecord` が実機かどうかを見分ける唯一の鍵になる。①を先に見ないと、
    ///    実機ポートを使い回して別のシミュレータへ繋ぎ直した後も古い記録を実機と誤認する) →
    /// ③ 名前引き(どちらも無い旧ブリッジ・仮想デバイス)
    static func resolveTarget(status: StatusResponse, recordedPhysicalUDID: String?,
                              simulators: [SimDeviceInfo]?,
                              physicalDevices: () -> [IOSPhysicalDeviceInfo]?) -> ResolvedTarget {
        if let udid = status.udid { return .simulator(udid: udid) }
        if let recordedPhysicalUDID { return .physical(udid: recordedPhysicalUDID) }
        return resolveTarget(named: status.device, simulators: simulators, physicalDevices: physicalDevices)
    }

    /// `knownTarget` が無いときに `simctlTarget`/`installTarget` が共有する解決(`status()` を1回だけ叩く)。
    /// 実機の記録ファイルは port ごとなので、この BridgeClient が繋いでいる port の分だけ読む
    /// (IOSDeviceTransport.establish が書く。仮想デバイス/旧ブリッジは記録が無いので nil のまま)
    private func resolveTargetFromBridge() async throws -> ResolvedTarget {
        let current = try await status()
        let recorded = (try? RepoRoot.find()).flatMap { BridgeDeviceRecord.load(port: port, repoRoot: $0) }
        return Self.resolveTarget(status: current, recordedPhysicalUDID: recorded,
                                  simulators: try? SimulatorCatalog.devices(),
                                  physicalDevices: { try? IOSPhysicalDeviceCatalog.devices() })
    }

    /// simctl 系の対象特定。**実機は 501**(devicectl に同等手段が無い)
    func simctlTarget(_ operation: String) async throws -> String {
        // 既知の UDID があればブリッジに聞かない(knownTarget の宣言)
        let resolved: ResolvedTarget
        if let known = Self.knownTarget(physicalUDID: physicalUDID, simulatorUDID: simulatorUDID) {
            resolved = known
        } else {
            resolved = try await resolveTargetFromBridge()
        }
        switch resolved {
        case .simulator(let udid): return udid
        case .physical:
            throw DriverError.badResponse(status: 501,
                body: "\(operation) is simulator-only on iOS (devicectl has no equivalent;"
                    + " reinstall the app instead)")
        case .unknown(let name): return name
        }
    }

    /// clearAppData の対象シミュレータ(UDID 優先)。実機は同等手段が devicectl に無いので 501
    public func simulatorTarget() async throws -> String {
        guard physicalUDID == nil else {
            throw DriverError.badResponse(status: 501,
                body: "clearAppData is simulator-only on iOS (devicectl has no equivalent;"
                    + " reinstall the app instead)")
        }
        return try await simctlTarget("clearAppData")
    }

    /// install / uninstall の対象。**実機は UDID を渡して devicectl** へ回す
    /// (profile 経由なら physicalUDID が来るが、MCP のポート直指定では来ないので
    /// `resolveTargetFromBridge()` が申告→実機記録→カタログ名引きの順に引く)
    func installTarget() async throws -> ResolvedTarget {
        if let known = Self.knownTarget(physicalUDID: physicalUDID, simulatorUDID: simulatorUDID) {
            return known
        }
        return try await resolveTargetFromBridge()
    }

    /// シミュレータでアプリが止まっていることを `simctl terminate` で確かめる(動いていれば止める)。
    /// ランナーの terminate はランナーのセッションが起動したアプリにしか効かないので、止まったと言う前に通す。
    /// 終了コード 0 = 止めた / 3(ESRCH)= 動いていなかった。それ以外は止められなかったとして投げる(文言を見ない)
    /// **完了したか分からない回(時間切れ)だけ 1 回撃ち直す**: 止める操作は何度撃っても結果が同じ(止まっていれば 3 が返る)。
    /// 負荷の下で simctl terminate が期限(15 秒)を超えた実測がある(負荷テストで 2 回 = clearAppData がそのまま赤)。
    /// 時間切れはサンドボックスの中では代行の `SandboxBroker.didNotCompleteStatus`、外では `ShellError.timedOut` で来る。
    /// 「Host is down」(64)は窓の間だけ撃ち直す(本体の doc)
    public static func stopOnSimulator(bundleID: String, target: String, purpose: String) throws {
        try stopOnSimulator(bundleID: bundleID, purpose: purpose) {
            let result = try Shell.run(["xcrun", "simctl", "terminate", target, bundleID],
                                       timeout: stopOnSimulatorTimeoutSeconds)
            return (result.status, result.tail)
        }
    }

    /// 1 回の simctl terminate に払う上限(秒)。**根拠**: 静かな機械では 1 秒未満・負荷の下で 15 秒を超えた回がある
    /// (撃ち直しで拾う)。尽きたら撃ち直し、2 回とも完了しなければ「止められなかった」で投げる
    static let stopOnSimulatorTimeoutSeconds: Double = 15

    /// simctl terminate の「Host is down」(EHOSTDOWN = 64。CoreSimulator がシミュレータの SpringBoard に届かない)。
    /// 文言でなく終了コードで分ける。64 は sysexits の EX_USAGE とも重なるが、使い方の誤りを撃ち直しても同じ失敗が返るだけ
    static let hostDownStatus: Int32 = 64

    /// 「Host is down」が続く間、撃ち直す窓(秒)。**根拠**: 実測(M1Max・10/21)で同じ詰まりの間に別のシミュレータの
    /// clearAppData が 16.6 秒で終わり、同じ端末の約 29 秒後のシナリオは緑 = SpringBoard は十数秒で戻る。terminate 1 回の
    /// 上限と同じ 15 秒にそろえる。**尽きたとき**: 撃ち直した旨を添えて「止められなかった」で投げる
    static let hostDownRetryWindowSeconds: Double = 15
    /// 撃ち直しの間隔(秒)。「Host is down」は 1 秒強で返った実測で、即座に返る場合に simctl を空回しさせないための間
    static let hostDownRetryPauseSeconds: Double = 1

    /// 本体(`terminate` を差し替えてテストする)。戻り値は (終了コード, 出力の末尾)
    /// **「Host is down」(64)は窓の間だけ撃ち直す**: SpringBoard が一時的に答えないだけで、冒頭の clearAppData が赤になっていた
    /// (M1Max で 3 回・クラッシュレポートは無し)。止める操作は何度撃っても結果が同じなので二重実行の害は無い
    static func stopOnSimulator(bundleID: String, purpose: String,
                                hostDownWindow: Duration = .seconds(hostDownRetryWindowSeconds),
                                pause: (Double) -> Void = { Thread.sleep(forTimeInterval: $0) },
                                log: (String) -> Void = { ConsoleOut.err($0) },
                                terminate: () throws -> (status: Int32, tail: String)) throws {
        func attempt() throws -> (status: Int32, tail: String)? {
            do {
                let result = try terminate()
                return result.status == SandboxBroker.didNotCompleteStatus ? nil : result
            } catch ShellError.timedOut {
                return nil
            }
        }
        guard var stop = try attempt() ?? attempt() else {
            throw DriverError.badResponse(status: Int(SandboxBroker.didNotCompleteStatus),
                body: "could not stop \(bundleID) \(purpose): simctl terminate did not complete within"
                    + " \(Int(stopOnSimulatorTimeoutSeconds))s, twice (the Mac or the simulator is busy)")
        }
        let clock = ContinuousClock()
        let hostDownSince = clock.now
        var hostDownRetries = 0
        while stop.status == hostDownStatus, clock.now - hostDownSince < hostDownWindow {
            pause(hostDownRetryPauseSeconds)
            hostDownRetries += 1
            // 撃ち直しの時間切れは「Host is down」のまま扱う(窓の中で次を撃つ)
            stop = try attempt() ?? stop
        }
        guard stop.status == 0 || stop.status == 3 else {
            let windowSeconds = DurationConversion.seconds(hostDownWindow)
            let retried = hostDownRetries > 0
                ? " (still \"host is down\" after \(hostDownRetries) retr\(hostDownRetries == 1 ? "y" : "ies") over"
                    + " \(FTSeconds.format(windowSeconds))s — the simulator's system shell did not come back)"
                : ""
            throw DriverError.badResponse(status: Int(stop.status),
                body: "could not stop \(bundleID) \(purpose): \(stop.tail)\(retried)")
        }
        if hostDownRetries > 0 {
            log("stopped \(bundleID) \(purpose) after \(hostDownRetries) retr\(hostDownRetries == 1 ? "y" : "ies"):"
                + " simctl terminate first answered \"host is down\" (the simulator's system shell was not answering)")
        }
    }

    private static func symlinkedContainer(_ bundleID: String, _ path: String) -> DriverError {
        .badResponse(status: 500, body: "the data container of \(bundleID) is a symbolic link (\(path)) — refusing to delete"
            + " what it points to")
    }

    /// データコンテナの**中身**を消す(コンテナ自体・OS の印・標準のフォルダは残す = `AppleSimulatorWipe.emptyContents`)。対象の特定は呼び出し側の責務
    /// (in-app は終了するとブリッジが死ぬため、対象を採ってから呼ぶ)
    public func clearAppDataOnSimulator(bundleID: String, target: String) throws {
        // **消す直前に simctl で終了を確かめる**: 呼び手の終了(ランナーの terminate)はランナーのセッションが
        // 起動したアプリにしか効かず、失敗は try? で飲まれる。別の経路で起動したアプリ(他ツール・ホーム画面から)は
        // 動いたまま残り、その下でファイルだけ消えて状態が書き戻る —— 実測(Apple マップ): 消した後も同じ pid のまま動き、
        // 次の起動で前回の経路画面が出た
        try Self.stopOnSimulator(bundleID: bundleID, target: target,
                                 purpose: "before clearing its data (clearing under a running app lets it write its state back)")
        let container = try Shell.run(
            ["xcrun", "simctl", "get_app_container", target, bundleID, "data"],
            timeout: InstalledAppCheck.containerQueryTimeoutSeconds)
        guard container.status == 0 else {
            throw DriverError.badResponse(status: Int(container.status),
                body: "simctl get_app_container failed (is \(bundleID) installed?): \(container.tail)")
        }
        let path = container.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, path.hasPrefix("/") else {
            throw DriverError.badResponse(status: 500,
                body: "could not resolve the data container for \(bundleID)")
        }
        // コンテナが symlink なら辿って消さない(サンドボックスの中のシナリオが差し替えうる場所)
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) != nil {
            throw Self.symlinkedContainer(bundleID, path)
        }
        lastActionNote = nil
        let cookiesKept = Self.webViewCookiesMayRemain(dataContainer: path)  // 空にする前に読む
        // **ファイルを消しただけでは NSUserDefaults が戻ってくる**: cfprefsd がドメインをメモリに抱えており、次の起動で
        // 消したはずの値を配って plist を書き直す(消して起動を3回で launch_count が 2→3→4)。空にする前に、ドメインを
        // パスで名指しして cfprefsd に消させる。**cfprefsd を起こし直さない**(SpringBoard の外観の部品が壊れる = SimulatorPreferencesFlush 冒頭)
        // 2つの失敗で扱いを分ける(どちらも赤):
        // ①撃って消させられなかった(失敗・時間切れ)= 容器を空にせずに投げる。空にすると、どのドメインを消すべきかの手がかり
        //   (ディスクの plist)ごと消え、次回は名指せずに黙った緑になる。残しておけば次回に撃ち直せる
        // ②危ない項目を断っただけ(symlink の plist・外を指す置き場)= 安全なドメインは消させ、容器を空にしてから投げる
        //   (先に投げると危ない項目が残り、以後の clearAppData が毎回断る)
        let listing = SimulatorPreferencesFlush.domainPaths(container: path, always: [bundleID])
        let unflushed = SimulatorPreferencesFlush.flush(udid: target, domainPaths: listing.domains).failures
        guard unflushed.isEmpty else {
            // 毎回同じ失敗なら撃ち直しても通らない = 手で直す手順を言う(容器を空にして通すと、次回は黙った緑になる)
            throw DriverError.badResponse(status: 500,
                body: "could not clear the cached preferences of \(bundleID), so its data container was left as it was"
                    + " (the next clearAppData retries; if it keeps failing, delete the listed files under"
                    + " Library/Preferences of the app's data container by hand or erase the Simulator): "
                    + unflushed.prefix(3).map { "\(($0.path as NSString).lastPathComponent) (\($0.detail))" }.joined(separator: ", "))
        }
        // 文は呼び手(DSL の失敗文・MCP)がそのまま出すので、何が起きたか・この後どうなるか・どうすればよいかを1つの文章で言う
        let preferencesProblem = listing.refusals.isEmpty ? nil
            : "clearAppData did not clear the cached preferences of \(bundleID) behind "
                + "\(listing.refusals.count) item(s) (" + listing.refusals.prefix(3).joined(separator: "; ") + "):"
                + " they were not cleared through cfprefsd (a symbolic link can point outside the app's data container, and an"
                + " unreadable location cannot be listed)."
                + " The data container was emptied, but cfprefsd may keep those UserDefaults values until the Simulator restarts."
                + " Keep the app's Library/Preferences free of symbolic links, or restart the Simulator to drop the cached values"
        guard let wiped = AppleSimulatorWipe.emptyContents(of: path) else { throw Self.symlinkedContainer(bundleID, path) }
        // **黙って緑にしない**: 一部でも残ったら「消えた」と言えない
        guard wiped.failed.isEmpty else {
            throw DriverError.badResponse(status: 500,
                body: "could not empty the data container of \(bundleID) (\(path)):"
                    + " \(wiped.failed.prefix(5).joined(separator: ", "))")
        }
        // 権限はコンテナの外にあるので別途戻す(resetPrivacyOnSimulator 参照)。失敗しても設定の問題を落とさない
        do {
            try resetPrivacyOnSimulator(bundleID: bundleID, target: target)
        } catch {
            guard let preferencesProblem else { throw error }
            throw DriverError.badResponse(status: 500, body: preferencesProblem + "; and \(error.localizedDescription)")
        }
        // **黙って緑にしない**: 設定のキャッシュを落とせなかったら「消えた」と言えない
        if let preferencesProblem { throw DriverError.badResponse(status: 500, body: preferencesProblem) }
        if cookiesKept { lastActionNote = StepNote.webViewCookiesKept.text }  // 読むのは DSL の clearAppData と ft_clear_app_data
    }

    /// Simulator の WKWebView の Cookie はアプリのコンテナでなく**デバイス全体**の `data/Library/Cookies` にあり、記録に持ち主が
    /// 無い(他のアプリと共用なので消さない)。残りうると言うのは、このアプリが WebKit のデータを持ち、かつそのストアに記録がある回だけ
    static func webViewCookiesMayRemain(dataContainer: String) -> Bool {
        let webKit = try? FileManager.default.contentsOfDirectory(atPath: dataContainer + "/Library/WebKit")
        guard webKit?.isEmpty == false,
              let containers = dataContainer.range(of: "/Containers/Data/Application/", options: .backwards) else { return false }
        let store = dataContainer[..<containers.lowerBound] + "/Library/Cookies/Cookies.binarycookies"
        guard FileManager.default.fileExists(atPath: String(store)) else { return false }
        // 形式: "cook" + ページ数(4バイト・big endian)。読めないファイルは「無い」と読まない
        guard let handle = FileHandle(forReadingAtPath: String(store)) else { return true }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 8), head.count == 8 else { return false }
        return head.suffix(4).contains { $0 != 0 }
    }

    /// install は HTTP エンドポイントを持たず simctl / devicectl の役割。
    /// 実機(physicalUDID 指定時)は `devicectl device install app`、シミュレータは simctl。
    /// シミュレータの対象特定は /status のデバイス名から行う。同名デバイス(Shutdown の複製等)が
    /// あると名前指定 simctl は失敗するため、Booted かつ同名の UDID に解決してから実行する
    /// (解決不能時は名前のまま試す)。
    @discardableResult
    public func install(packagePath: String) async throws -> String? {
        if case .physical(let udid) = try await installTarget() {
            // **実機の install はすべてここを通る**(DSL の installApp・プロファイル実行の供給・CLI・ライブ操作・MCP)。
            // Simulator 用ビルドは入らず、原因(0xe8008014 invalid signature)が devicectl の出力の末尾に埋もれるので撃つ前に断る
            if await ReinstallPackageCheck.isSimulatorBuildOffPool(path: packagePath) {
                throw DriverError.badResponse(status: 400, body: "\(packagePath) is a Simulator build (iphonesimulator SDK)"
                    + " — a physical device cannot install it. Use the device build (the app profile's appPathPhysical).")
            }
            let result = try Shell.run(
                ["xcrun", "devicectl", "device", "install", "app",
                 "--device", udid, packagePath], timeout: Timeout.physicalInstall)
            guard result.status == 0 else {
                throw DriverError.badResponse(status: Int(result.status),
                    body: "devicectl device install app failed"
                        + " (check that the .app/.ipa is signed and the device is connected): \(result.tail)")
            }
            return nil
        }
        let target = try await simctlTarget("install")
        let result = try Shell.run(["xcrun", "simctl", "install", target, packagePath], timeout: SimctlTimeout.copy)
        guard result.status == 0 else {
            throw DriverError.badResponse(status: Int(result.status),
                body: "simctl install failed: \(result.tail)")
        }
        return nil
    }

    /// uninstall は install と対で HTTP エンドポイントを持たず simctl / devicectl の役割。
    /// 対象特定は install と同じ規則(実機は UDID 直・シミュレータは /status のデバイス名から解決)
    public func uninstall(bundleID: String) async throws {
        if case .physical(let udid) = try await installTarget() {
            let result = try Shell.run(
                ["xcrun", "devicectl", "device", "uninstall", "app",
                 "--device", udid, bundleID], timeout: Timeout.physicalInstall)
            guard result.status == 0 else {
                throw DriverError.badResponse(status: Int(result.status),
                    body: "devicectl device uninstall app failed: \(result.tail)")
            }
            return
        }
        let target = try await simctlTarget("uninstall")
        let result = try Shell.run(["xcrun", "simctl", "uninstall", target, bundleID], timeout: SimctlTimeout.command)
        guard result.status == 0 else {
            throw DriverError.badResponse(status: Int(result.status),
                body: "simctl uninstall failed: \(result.tail)")
        }
    }

    /// URL(ディープリンク)を配送する。**アプリは再起動しない**(warm 配送。terminate は撃たない)。
    /// 宛先解決は install/uninstall と同じ `installTarget()`(実機は devicectl、シミュレータは
    /// simctl)。`simulatorTarget()` は clearAppData 専用に「実機は非対応」で 501 を返す作りなので、
    /// 実機の devicectl 経路が要るここには使えない。bundleID は Android 向けの引数だが、
    /// iOS シミュレータでも初回確認アラートの自動了承(下記)の対象アプリ特定に使う
    /// (実機の devicectl 経路・bundleID なしの呼び出しでは同意ステップを行わない)
    public func openURL(_ url: String, bundleID: String?) async throws {
        guard let target = try await deliverURL(url), let bundleID else { return }
        await acknowledgeOpenURLConsent(bundleID: bundleID, target: target, url: url)
    }

    /// 配送だけ(同意の確かめをしない)。返すのは simctl の宛先(実機は nil)。**in-app 接続はこちらを使う**(InAppDriver.openURL):
    /// in-app ブリッジは SpringBoard を見られないうえ、開いた先が前面になると対象アプリが一時停止して同意の確かめの
    /// `/session` が 409 ではなく上限(45 秒)まで返らない(18周目 iultra F1・手元で 8 台中 6 台が 45 秒)
    @discardableResult
    public func deliverURL(_ url: String) async throws -> String? {
        lastActionNote = nil   // 同意ステップが戻せなかったときだけ立てる(前の操作の note を残さない)
        if case .physical(let udid) = try await installTarget() {
            let result = try await BlockingWork.offPool(name: "fleetest.openurl") {
                try Self.urlDelivery(command: "devicectl device process openURL", physicalDevice: true) { try Shell.run(
                    ["xcrun", "devicectl", "device", "process", "openURL", "--device", udid, Self.encodingNonASCII(url)],
                    timeout: SimctlTimeout.command) }
            }
            guard result.status == 0 else {
                throw DriverError.badResponse(status: Int(result.status),
                    body: "devicectl device process openURL failed: \(result.tail)")
            }
            return nil
        }
        let target = try await simctlTarget("openURL")
        let result = try await BlockingWork.offPool(name: "fleetest.openurl") {
            try Self.urlDelivery(command: "simctl openurl", physicalDevice: false) {
                try Shell.run(["xcrun", "simctl", "openurl", target, url], timeout: SimctlTimeout.command)
            }
        }
        guard result.status == 0 else {
            throw DriverError.badResponse(status: Int(result.status),
                body: "simctl openurl failed: \(result.tail)")
        }
        return target
    }

    /// 時間切れ(サンドボックスの中では代行の `didNotCompleteStatus`)は URL が届いたか分からない = 「失敗した」と言わない(DR-136)
    static func urlDelivery(command: String, physicalDevice: Bool, _ run: () throws -> Shell.Result) throws -> Shell.Result {
        func unknown(_ why: String) -> DriverError {
            .deliveryUnknown(context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: physicalDevice),
                             detail: "\(command) did not complete (\(why)); the URL may already have been opened")
        }
        let result: Shell.Result
        do { result = try run() } catch let error as ShellError {
            guard case .timedOut = error else { throw error }
            throw unknown(error.localizedDescription)
        }
        if result.status == SandboxBroker.didNotCompleteStatus { throw unknown(result.tail) }
        return result
    }

    /// 非 ASCII の文字だけをパーセントエンコードする。devicectl は非 ASCII を含む文字列を丸ごとエンコードし直し、
    /// 既にある `%20` が `%2520` になってアプリに届く(ASCII だけの URL はそのまま届く)
    static func encodingNonASCII(_ url: String) -> String {
        url.unicodeScalars.map { scalar -> String in
            scalar.isASCII ? String(scalar)
                : String(scalar).utf8.map { String(format: "%%%02X", $0) }.joined()
        }.joined()
    }

    /// 写真ライブラリへ入れる(Simulator は `simctl addmedia`)。**実機は失敗にする** —— devicectl でファイルを送れる先は
    /// temporary / systemCrashLogs だけで、写真ライブラリへの口が無い。`path` は DSL が置き場と拡張子を検めた絶対パス
    public func addMedia(path: String) async throws {
        if case .physical = try await installTarget() {
            throw DriverError.badResponse(status: 501,
                body: "iOS physical devices have no way to add media to the photo library from the Mac;"
                    + " run this on a Simulator or put the photo on the device by hand")
        }
        let target = try await simctlTarget("addMedia")
        let result = try Shell.run(["xcrun", "simctl", "addmedia", target, path], timeout: SimctlTimeout.copy)
        guard result.status == 0 else {
            throw DriverError.badResponse(status: Int(result.status), body: "simctl addmedia failed: \(result.tail)")
        }
    }

    /// **未同意の初回だけ** SpringBoard が出す「"<表示名>"で開きますか?」を自動了承する
    /// (AppDriver.acknowledgeOpenURLConsentIfPresent の実装本体。ベストエフォート、失敗は無視する)。
    ///
    /// 実測(iOS 27 シミュレータ): 同意は端末+アプリの組で永続する ——
    /// 一度「開く」を押すと以後の openURL は無警告で配送される。そのため
    /// **(target, bundleID, スキームの綴り)ごとにプロセス内で1回だけ**試みる(OpenURLConsentAttemptCache)。
    /// 判定は springboard へ実際に attach できてから初めて「試行済み」にする ——
    /// **先に記録すると in-app 接続の 409 が「試したことにされ」、inapp-boost モードで本来なら XCUITest 側
    /// (springboard を見られる)がまだ試していないのに機会を失う**(このメソッドは in-app/xcuitest
    /// どちらの接続からも呼ばれ得る。WebViewDelegatingDriver.openURL 参照)。
    /// 確認アラートの出現待ち(合計約 1.2s)。**同意済みの端末では毎回この分を空振りする**ので、
    /// 伸ばすと初回 openURL の固定費がそのまま増える
    private var consentAlertPollAttempts: Int { 4 }
    private var consentAlertPollIntervalNanos: UInt64 { 400_000_000 }

    /// 試行済みの単位 = 端末+アプリ+**URL スキームの綴りそのまま(大小を区別)**。iOS は綴りごとに同意を聞く
    /// (`foo://` を許可しても `FOO://` は未同意。実測)ので、小文字化すると先の綴りが1回を使い切り、
    /// 後の綴りの同意が確かめられずに URL が届かないまま ✅ になる。スキームが読めない URL は空の綴り
    static func consentAttemptKey(target: String, bundleID: String, url: String) -> String {
        "\(target)#\(bundleID)#\(URL(string: url)?.scheme ?? "")"
    }

    func acknowledgeOpenURLConsent(bundleID: String, target: String, url: String) async {
        // 入口で消す: 呼んだ側(WebViewDelegatingDriver.openURL)は「戻せなかった注記が立っているか」だけで確かめが走った回を知る
        // (走らなかった回に前の操作の注記を写さない)。立てるのは末尾の張り戻しの失敗だけ
        lastActionNote = nil
        let key = Self.consentAttemptKey(target: target, bundleID: bundleID, url: url)
        guard !OpenURLConsentAttemptCache.shared.hasAttempted(key) else { return }
        let listing = await BlockingWork.offPool(name: "fleetest.listapps") { Self.appListing(bundleID: bundleID, target: target) }
        // 別のアプリ向けの URL では試さない・試したことにもしない(後の自分のスキームの openURL で試す)
        guard OpenURLConsent.mayAppear(url: url, ownSchemes: listing?.schemes),
              let displayName = listing?.displayName else { return }
        do {
            // springboard 参照(SystemUIDriver と同じ非破壊な /session 切り替え)。
            // in-app 接続は自分の bundle 以外の /session を 409 で拒否するため、
            // ここで throw して抜ける = 「この接続では見られない」= 未記録のまま次に委ねる
            try await launch(bundleID: "com.apple.springboard")
        } catch {
            return
        }
        // ここまで来た = springboard を見られる接続だと分かった。以後はこの接続でなくても試さない。
        // **記録はアラートを探し終えてから**(先に記録して1回だけ撮ると、まだ描画されていない
        // アラートを「無かった」と確定してしまい、以後この組では二度と試さない = モーダルが
        // 立ったまま残り、しかもアプリスコープの木には出ないので run の残り全部が黙って失敗する)
        defer { OpenURLConsentAttemptCache.shared.markAttempted(key) }
        // 出るとしても配送直後の一瞬なので短く数回だけ待つ(既に同意済みなら毎回ここを空振りする。
        // 待ち過ぎるとその分だけ全 run の初回 openURL が遅くなる)
        for attempt in 0..<consentAlertPollAttempts {
            if attempt > 0 { try? await Task.sleep(nanoseconds: consentAlertPollIntervalNanos) }
            guard let tree = try? await snapshot() else { continue }
            guard let ref = OpenURLConsent.confirmButtonRef(in: tree, appDisplayName: displayName)
            else { continue }
            try? await tap(ref: ref)   // 押せなくても致命的ではない(同意されないだけ)
            break
        }
        // セッションを対象アプリへ戻す(このステップが springboard へ張り替えたセッションを元に戻す)。**前面化しない**(`attach`):
        // `activate` は開いた先のアプリ(Safari・別のアプリ)を背面へ回して対象アプリを前面へ引き戻し、openURL が ✅ のまま
        // 開いた先が消えていた(16周目 im4・iultra F1。端末とアプリの組ごとに初回だけ = この確かめが1回だけ走るから)。
        // 開いた先が前面なら attach は失敗する = 下の注記で「戻せなかった」と言う(黙らない)。
        // 上の同意ボタンの tap が残した note(ランナーの打ち方の注記)は openURL の注記ではないので、ここで捨てる
        lastActionNote = nil
        do {
            try await attach(bundleID: bundleID)
        } catch {
            lastActionNote = "\(StepNote.openURLSessionNotRestoredPrefix)\(bundleID) after checking for the"
                + " open-URL confirmation (\(error.localizedDescription)) — it may still be on SpringBoard"
        }
    }

    /// AppDriver 要件。外部(WebViewDelegatingDriver/AppAttachDriver)から呼ばれたときは
    /// target をまだ持たないため、まず /status から解決する
    public func acknowledgeOpenURLConsentIfPresent(bundleID: String, url: String) async {
        guard physicalUDID == nil, let target = try? await simctlTarget("openURL") else { return }
        await acknowledgeOpenURLConsent(bundleID: bundleID, target: target, url: url)
    }

    /// インストール済みのアプリの表示名(CFBundleDisplayName、無ければ CFBundleName。同意のアラートの同定に使う = ラベル文字列は
    /// 端末ロケールで変わる)と、受ける URL スキーム(小文字。`Path` の Info.plist の `CFBundleURLTypes`。listapps 自体はスキームを
    /// 載せない)。**(宛先, アプリ) ごとにプロセスで1回だけ `simctl listapps` を撃って控える**(約 2.7 秒/回。openURL の初回が
    /// 表示名とスキームで2回撃っていた)。控えるのは読めた回だけ。表示名・スキームは入れ直しでも同じアプリなら変わらない
    struct AppListing: Sendable {
        let displayName: String?
        let schemes: Set<String>?
    }
    static let appListingCache = LockedValue<[String: AppListing]>([:])

    static func appListing(bundleID: String, target: String) -> AppListing? {
        let key = "\(target)#\(bundleID)"
        if let cached = appListingCache.withLock({ $0[key] }) { return cached }
        guard let result = try? Shell.run(["xcrun", "simctl", "listapps", target], timeout: SimctlTimeout.command), result.status == 0,
              let data = result.output.data(using: .utf8),
              let raw = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let apps = raw as? [String: [String: Any]],
              let info = apps[bundleID] else { return nil }
        let displayName = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String)
        var schemes: Set<String>?
        if let path = info["Path"] as? String,
           let plistData = FileManager.default.contents(atPath: path + "/Info.plist"),
           let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any] {
            let types = plist["CFBundleURLTypes"] as? [[String: Any]] ?? []
            schemes = Set(types.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }.map { $0.lowercased() })
        }
        let listing = AppListing(displayName: displayName, schemes: schemes)
        appListingCache.withLock { $0[key] = listing }
        return listing
    }

    /// インストール済みのアプリが受ける URL スキーム(小文字)。読めなければ nil(呼び手は「分からない」として扱う)
    static func appURLSchemes(bundleID: String, target: String) -> Set<String>? {
        appListing(bundleID: bundleID, target: target)?.schemes
    }

    /// フォアグラウンドのアプリが bundleID と一致するか(POST /appstate。両ブリッジ HTTP 互換)
    public func isAppForeground(bundleID: String) async throws -> Bool {
        let res: AppStateResponse = try await post("/appstate", body: AppStateRequest(bundleID: bundleID),
                                                    timeout: sessionTimeout)
        return res.foreground
    }

    /// SpringBoard のアラートが載っているか(`GET /systemalert`。XCUITest ランナーのみ)。
    /// **旧ランナーは 404 を返す** → `.notAnswerable` で返し、呼び手は判定しない
    /// **上限は interaction(session ではない)**: SpringBoard に目印を1問聞くだけで(実測 25〜100ms)、session(45s)の
    /// 理由 = 木の直列化が並列で伸びる、が当てはまらない。45s まで待つのはランナーが死んでいる・塞がっているときだけで、
    /// tap の前の照会がそのまま 45s を払い、1手で 96s(シナリオ 117s・打ち切りの 120s 寸前)になった実例がある。
    /// 落ちても呼び手は「確かめられなかった」と注記するだけ(StepExecutor.probeSystemAlert)
    public func systemAlert() async -> Probe<SystemAlertProbeResponse> {
        await Probe.of { try await fetchSystemAlert() }
    }

    public func systemUITree() async -> Probe<SnapshotResponse> {
        await Probe.of { try await systemUISnapshot() }
    }

    /// `systemAlert()` の投げる口。**エラーの型で分ける呼び手(`RunnerAccessibilityHealth` の bridgeUnreachable)だけが使う**
    public func fetchSystemAlert() async throws -> SystemAlertProbeResponse? {
        do {
            return try await get("/systemalert", timeout: interactionTimeout) as SystemAlertProbeResponse
        } catch DriverError.badResponse(let status, _) where status == 404 {
            return nil
        }
    }

    /// `AppDriver.systemUICovering`。**XCUITest ブリッジだけが答えられる**。
    /// 版 83 より古いブリッジは 404 を返すので、その場合も `.notAnswerable`(呼び手は黙る)
    public func systemUICovering() async -> Probe<SystemUICoveringResponse> {
        await Probe.of {
            do {
                // 上限は systemAlert と同じ理由で interaction
                return try await get("/systemui/covering",
                                     timeout: interactionTimeout) as SystemUICoveringResponse
            } catch DriverError.badResponse(let status, _) where status == 404 {
                return nil
            }
        }
    }

    /// SpringBoard の木を**セッションを触らずに**撮る(`GET /systemui/snapshot`)。
    /// ref は `systemUITap(ref:)` 専用の別名前空間(ランナー側 `systemRefFrames`)。
    ///
    /// 旧ランナー(版 < 79)は 404 —— 呼び手(`SystemUIDriver`)が
    /// `POST /session springboard` + `GET /snapshot` の旧経路へ落ちる
    public func systemUISnapshot() async throws -> SnapshotResponse? {
        let limit = takePendingElementLimit()
        let query = limit.map { "max=\(BridgeAPI.resolvedSnapshotElementLimit($0))" }
        do {
            return try await get("/systemui/snapshot", query: query,
                                 timeout: sessionTimeout) as SnapshotResponse
        } catch DriverError.badResponse(let status, _) where status == 404 {
            pendingElementLimit = limit
            return nil
        }
    }

    /// `systemUISnapshot()` が振った ref を叩く(`POST /systemui/tap`)。
    ///
    /// **404 を握り潰さない**。この口を撃つのは `systemUISnapshot()` が
    /// 成功した後だけ = ルートは在ると分かっているので、ここの 404 は
    /// **「その ref を知らない」**しか意味しない(ランナーの `handleSystemUITap`)。
    /// 一度は「旧ランナー」の合図として false を返し、呼び手が同じ番号を `/tap` へ撃ち直して
    /// いた —— **両方の名前空間が 1 から採番される**ので、番号はアプリ側の `refFrames` で
    /// 引き当たり、SpringBoard を叩いたつもりで**無関係なアプリの要素を黙ってタップ**していた
    public func systemUITap(ref: Int) async throws {
        beginAction()
        // **期待は添えない**: システム UI の ref はアプリの ref と別の番号の振り方(上の doc)。アプリの木から控えた期待は当てにならない
        let _: OKResponse = try await post("/systemui/tap", body: TapRequest(ref: ref),
                                           timeout: interactionTimeout)
    }

    /// `/drag` の SpringBoard 版(`POST /systemui/drag`)。**セッションのアプリを原点にしない**
    /// ので、対象アプリが背面・未起動でも撃てる(tapAppIcon のページ送り。ランナー側
    /// `systemUIAnchor` の doc に理由がある)
    public func systemUIDrag(fromX: Double, fromY: Double, toX: Double, toY: Double,
                             pressSeconds: Double, durationSeconds: Double) async throws {
        beginAction()
        let _: OKResponse = try await post("/systemui/drag", body: Self.dragRequest(
            fromX: fromX, fromY: fromY, toX: toX, toY: toY,
            pressSeconds: pressSeconds, durationSeconds: durationSeconds, comesToRest: RestingDrag.requested),
            timeout: interactionTimeout)
    }

    /// `/swipe` の SpringBoard 版(`POST /systemui/swipe`)。向きだけ = 呼び手は
    /// ページ送りの座標を作れなかった退避先としてしか使わない
    public func systemUISwipe(_ direction: FTSwipeDirection) async throws {
        beginAction()
        let _: OKResponse = try await post("/systemui/swipe",
                                           body: SwipeRequest(direction: direction),
                                           timeout: interactionTimeout)
    }

    // foregroundAppID は実装しない(既定の `.notAnswerable`): XCUITest は他アプリの bundle ID を読めない(`DriverAnswers.iosXCUITest`)

    /// 起動済みのアプリへプロキシ接続だけ行う(前面でなければ失敗する)。前面化を撃たないので
    /// **画面を動かさない** —— FastLaunchDriver の時短(activate 比 約-1s)と、ライブ操作の
    /// 追従(LiveSessionFollower)が使う。非破壊が要る理由は AppDriver.attach の doc
    public func attach(bundleID: String) async throws {
        let _: OKResponse = try await post("/session",
                                           body: LaunchRequest(bundleID: bundleID, attachOnly: true),
                                           timeout: sessionTimeout)
    }

    public func launch(bundleID: String) async throws {
        beginAction()
        let _: OKResponse = try await post("/session", body: LaunchRequest(bundleID: bundleID),
                                           timeout: sessionTimeout)
    }

    /// Android ブリッジの `/launch` 応答の `stoppedForeground`(前面に居座っていた別アプリを止めたときだけ付く。v116〜)。
    /// DTO(BridgeDTO.swift)はブリッジ入力集合なので、ここだけで読む専用の型を使う。旧ブリッジ・付かない応答は nil
    struct LaunchReply: Decodable { var stoppedForeground: String? }

    public func launchReportingStoppedForeground(bundleID: String) async throws -> String? {
        let reply: LaunchReply = try await post("/session", body: LaunchRequest(bundleID: bundleID),
                                          timeout: sessionTimeout)
        return reply.stoppedForeground
    }

    public func activate(bundleID: String) async throws {
        beginAction()
        let _: OKResponse = try await post("/session", body: LaunchRequest(bundleID: bundleID, activate: true),
                                           timeout: sessionTimeout)
    }

    public func openAppSwitcher() async throws {
        beginAction()
        let _: OKResponse = try await post("/appswitcher", body: OKResponse(),
                                           timeout: sessionTimeout)
    }

    /// プロトコルの要件 `home()` の実装(**既定引数付きの `home(bundleID:)` だけでは要件の実装にならず**、存在型越しの呼び出し
    /// (LaunchPreflightDriver・SessionRecoveryDriver の `base.home()`)が AppDriver の既定実装 = 501 に落ちていた。xcuitest モードの
    /// DSL の `home()` と MCP の `ft_navigate home` が常に赤 = 35周目 phys F1。`AppDriverRequirementShadowTests` が走査で落とす)
    public func home() async throws { beginAction(); try await home(bundleID: nil) }

    /// `bundleID` = 対象アプリ(ランナーにセッションが無い inapp-boost で、遮ったアラートがアプリ自身のものかを名指すため。
    /// `HomeRequest`)。対象を持たない呼び手は `home()`
    public func home(bundleID: String?) async throws {
        beginAction()
        let _: OKResponse = try await post("/home", body: HomeRequest(bundleID: bundleID),
                                           timeout: sessionTimeout)
    }
}
