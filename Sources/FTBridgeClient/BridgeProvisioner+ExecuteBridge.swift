// BridgeProvisioner の1 ブリッジ分のプラン実行(executeBridge)・in-app の孤児掃除・アプリの入れ済み確認。

import Foundation
import Synchronization
import FTCore

extension BridgeProvisioner {
    func executeBridge(bridge: String, plan: BridgePlan, name: String, sim: SimDeviceInfo,
                               bundleID: String?, preinstallAppPath: String?,
                               signingAppPath: String?,
                               claimed: @escaping @Sendable () async -> Void,
                               log: @escaping @Sendable (String) -> Void,
                               lockHold: ProvisionLockHold? = nil,
                               keepPeerPort: UInt16? = nil,
                               escalating: Bool = false,
                               replanned: Bool = false) async throws -> UInt16 {
        // 止まった run のためにランナーを起動・引き取り・起こし直さない(再利用は撃たないので通す)
        if Self.startIsAbandoned(plan, stopped: isStopped()) {
            throw BridgeProvisionerError.notReady(port: plan.port, underlying: LauncherError.abandoned)
        }
        // **起動する枝にも印の段階を見せる**(.reuse の入口だけで見ると、ブリッジが死んで .launch になった印つきデバイスは
        // 一生の間はしごを登れない)。回復の途中の起動(escalating)は再帰になるので通さない
        if bridge == "xcuitest", !escalating, case .launch(let launchPort, _, _, _) = plan,
           let persisted = RunnerSlownessStore.current(stateDir: fleetestStateDir, key: sim.udid) {
            let lease = RunnerAccessibilityHealth.hasForeignLease(udid: sim.udid, stateDir: fleetestStateDir)
            let block = wipeBlock(sim: sim, hasForeignLease: lease, preinstallAppPath: preinstallAppPath)
            let action = RunnerAccessibilityHealth.supplySlownessAction(
                persisted: persisted, isSimulator: !sim.physical, hasForeignLease: lease, canWipe: block == nil)
            if action == .restartSimulator {
                return try await escalateStuckRunner(block: block, name: name, sim: sim,
                                                     port: launchPort, claimed: claimed, log: log, lockHold: lockHold)
            }
        }
        // **新しく起動した XCUITest ランナーも 1 問測る**(.reuse の入口と同じ手順 = probeAndRestartIfDegraded)。
        // 測らないと、再起動直後で印も稼働中のブリッジも無いデバイスは .launch だけを通り、答えないランナーのまま
        // 最初のシナリオで固まる(ワーカー復帰も .launch なので毎回同じ)。回復の途中の起動(escalating)は呼び手が測る
        if bridge == "xcuitest", !escalating, case .launch = plan {
            let launched = try await executeBridge(
                bridge: bridge, plan: plan, name: name, sim: sim, bundleID: bundleID,
                preinstallAppPath: preinstallAppPath, signingAppPath: signingAppPath, claimed: claimed, log: log, lockHold: lockHold,
                escalating: true, replanned: replanned)
            return try await probeAndRestartIfDegraded(
                name: name, sim: sim, port: launched, claimed: claimed, log: log, lockHold: lockHold) ?? launched
        }
        switch plan {
        case .reuse(let port):
            // **再利用する XCUITest ランナーは 1 問だけ測ってから使う**(RunnerAccessibilityHealth):
            // 長く生きたランナーが SpringBoard の remote element を引けなくなった後も参照し続け、
            // 照会のたびに約 3.7 秒待つ状態に落ちる。run のすべての照会に乗るので起動し直したほうが安い
            if bridge == "xcuitest" {
                // **run をまたいだ印(RunnerSlownessStore)を先に見る** —— 起動し直しても直らなかったデバイスは
                // 毎 run 同じ空振り(検知→起動し直し→また検知)を繰り返す。印があれば通常のプローブより
                // 先に、印の段階に応じた一手(シミュレータごと再起動 / 触らずそのまま使う)へ回す。
                // リースのあるデバイスは絶対に触らない(supplySlownessAction が見る)
                let persisted = RunnerSlownessStore.current(stateDir: fleetestStateDir, key: sim.udid)
                let lease = RunnerAccessibilityHealth.hasForeignLease(udid: sim.udid, stateDir: fleetestStateDir)
                let block = wipeBlock(sim: sim, hasForeignLease: lease, preinstallAppPath: preinstallAppPath)
                let action = RunnerAccessibilityHealth.supplySlownessAction(
                    persisted: persisted, isSimulator: !sim.physical, hasForeignLease: lease, canWipe: block == nil)
                switch action {
                case .restartSimulator:
                    // **効いたかを直後に測る**(escalateStuckRunner が測っている): 健全なら印を消し、直らなければ印を進める
                    // (再起動止まり = simulatorRestartDidNotHelp / 初期化後 = wipeDidNotHelp。以後このプロセス内の測り直しも止める)
                    return try await escalateStuckRunner(block: block, name: name, sim: sim,
                                                         port: port, claimed: claimed, log: log, lockHold: lockHold)
                case .reuseWithoutRestarting:
                    // 以後の測り直しも止める(recheckRunner の門 = RunnerRestartFutility.shared.contains と揃える)
                    RunnerRestartFutility.shared.mark(udid: sim.udid)
                    if lease {
                        log(RunnerAccessibilityHealth.keptBecauseLeasedMessage(name: name, port: port))
                    } else if persisted == .wipeDidNotHelp {
                        log(RunnerAccessibilityHealth.keptAfterWipeFailedMessage(name: name, port: port))
                    } else {
                        log(RunnerAccessibilityHealth.keptAfterSimulatorRestartFailedMessage(name: name, port: port))
                        if let block {
                            log(RunnerAccessibilityHealth.wipeSkippedMessage(name: name, udid: sim.udid, block: block))
                        }
                    }
                case .proceedNormally:
                    if let restarted = try await probeAndRestartIfDegraded(
                        name: name, sim: sim, port: port, claimed: claimed, log: log, lockHold: lockHold) {
                        return restarted
                    }
                }
            }
            // **in-app の再利用は /status を 1 回引いてから**: 直前に同じデバイスの XCUITest ランナーを起動し直した
            // 回は、対象アプリごと落ちてブリッジが居ない(接続拒否)。**無応答は死と読まない**
            // (背面に回ったアプリは TCP を受けて答えない = InAppDriver.openURL と同じ規律)
            if bridge == "inapp", bundleID != nil {
                let client = BridgeClient(endpoint: BridgeEndpoint.load(port: port, repoRoot: repoRoot))
                do { _ = try await client.status(timeout: 3) } catch DriverError.bridgeConnectionRefused {
                    log("→ \(name): the in-app bridge on port \(port) is gone (its app was terminated) — relaunching it")
                    return try await executeBridge(
                        bridge: bridge,
                        plan: .launch(port: port, needsInstall: false, stopStalePort: nil, reclaimInApp: false),
                        name: name, sim: sim, bundleID: bundleID,
                        preinstallAppPath: preinstallAppPath, signingAppPath: signingAppPath, claimed: claimed, log: log)
                } catch {}
            }
            // **ツールチェーンが変わっていれば再利用しない**(BridgeToolchainLedger。起動時点の
            // 指紋と比べる。成果物の指紋と比べてはいけない理由は同ファイルの doc)
            // 仕分けは BridgeToolchainLedger.decide の1箇所(リースのあるデバイスに触らない理由も同 doc)
            // **ソースの digest も同じ門で見る**(版を上げずにソースだけ変えた試しの変更を、生きた旧ランナーで走らせない)
            let toolchainOK = BridgeToolchainLedger.matchesCurrent(stateDir: fleetestStateDir, port: port)
            let sourcesOK = BridgeToolchainLedger.sourcesMatch(
                stateDir: fleetestStateDir, port: port,
                current: BridgeToolchainLedger.sourcesDigest(bridge: bridge, repoRoot: repoRoot))
            switch BridgeToolchainLedger.decide(
                toolchainMatches: toolchainOK && sourcesOK,
                hasForeignLease: RunnerAccessibilityHealth.hasForeignLease(
                    udid: sim.udid, stateDir: fleetestStateDir)) {
            case .reuse:
                break
            case .warnAndReuse:
                log("⚠️ \(name): the running \(bridge) bridge"
                    + " \(Self.toolchainMismatchReason(stateDir: fleetestStateDir, port: port, toolchainMatches: toolchainOK)),"
                    + " but another process holds this device — reusing it as is"
                    + " (restarting it would break that run)")
            case .restart:
                log("→ \(name): the running \(bridge) bridge"
                    + " \(Self.toolchainMismatchReason(stateDir: fleetestStateDir, port: port, toolchainMatches: toolchainOK))"
                    + " — restarting it")
                return try await executeBridge(
                    bridge: bridge,
                    plan: .launch(port: port, needsInstall: false, stopStalePort: port, reclaimInApp: false),
                    name: name, sim: sim, bundleID: bundleID,
                    preinstallAppPath: preinstallAppPath, signingAppPath: signingAppPath, claimed: claimed, log: log)
            }
            await claimed()
            log("✅ \(name): reusing the running \(bridge) bridge (port \(port), \(sim.name))")
            // 起動済みの台は起こし直さない(次の起動から効く)ので、供給を待たせず裏で書く。別ワークスペースの台(.reuseForeign)には書かない
            let provisioner = self
            Task.detached(priority: .utility) {
                provisioner.applySimulatorServices(sim: sim, name: name, mayReboot: false, log: log)
            }
            return port
        case .reuseForeign(let port, let owner):
            await claimed()
            log("⚠️ \(name): the running \(bridge) bridge (port \(port)) belongs to another workspace"
                + " (\(owner)) — using it as is (restarting it would break that workspace's runs)")
            return port
        case .blockedByForeign(let port, let owner, let reason):
            throw BridgeProvisionerError.foreignBridgeInTheWay(name: name, port: port, owner: owner,
                                                               reason: reason)
        case .adopt(let port):
            await claimed()
            // 別プロセスが起動した直後のランナー。起動はせず announce だけ待つ
            log("→ \(name): taking over the starting \(bridge) bridge (port \(port), \(sim.name))...")
            let launcher = BridgeLauncher(repoRoot: repoRoot, device: sim.udid, port: port,
                                          physical: sim.physical)
            // budget 以上生きているのに announce していないランナーは、これ以上待っても
            // announce しない(可能性が高い)ので待たずに止めて起動し直す。**elapsed はプロセスの
            // 総生存時間**(`ps -o etime=`)であって「無応答になってからの時間」ではない ——
            // 一度も応答しないまま budget を超えた孤児と、長く正常に応答していたが最近固まった
            // ランナー(XCUITest の座標ジェスチャが背面でランナーを殺す)を
            // ここでは区別できない。judge/ログの文言は両方に当てはまる言い方にすること
            // (「起動中」「起動した側は諦めた」と断定しない)
            // **答えない理由は「死んだ」と「他のセッションの操作を処理中」を区別できない**(XCUITest のランナーは
            // 操作の最中 /status に答えない。実測: ライブ操作の back が 46 秒かかる間に拡張の bridge-watch が
            // start-device を積み、ここで止めた)。他のセッションが持つデバイスは止めずに断る(.reuse の3分岐と同じ門。
            // 回復はそのセッション自身の自動回復が持つ)。run が自分のレーンを供給するときは止めてよい
            func stopUnresponsiveAndRelaunch(announcing message: String) async throws -> UInt16 {
                if RunnerAccessibilityHealth.hasForeignLeaseUnlessOwnRun(key: sim.udid, stateDir: fleetestStateDir) {
                    throw BridgeProvisionerError.unresponsiveBridgeHeldByAnotherSession(name: name, port: port)
                }
                log(message)
                return try await stopAndRelaunch()
            }
            // **止める(pid ファイルが消える)から起動し直しの確保(pid の書き直し)までロックの外に出さない**
            // —— 外へ出ると別プロセスの採番がこのポートを空きと読む(ProvisionLockHold)
            func stopAndRelaunch() async throws -> UInt16 {
                await lockHold?.beginRestart(onWait: { log("→ " + $0) })
                let ended = LockedValue(false)
                let endRestart: @Sendable () -> Void = {
                    guard !ended.withLock({ let was = $0; $0 = true; return was }) else { return }
                    lockHold?.endRestart()
                }
                defer { endRestart() }
                try? await launcher.stopAndWait()
                return try await executeBridge(
                    bridge: bridge,
                    plan: .launch(port: port, needsInstall: false,
                                  stopStalePort: nil, reclaimInApp: false),
                    name: name, sim: sim, bundleID: bundleID,
                    preinstallAppPath: preinstallAppPath, signingAppPath: signingAppPath,
                    claimed: { await claimed(); endRestart() }, log: log)
            }
            // **Shutdown のシミュレータに張り付いたランナーは待たない**(decide の simulatorBooted)
            let simulatorBooted = sim.physical || sim.booted
            if !simulatorBooted {
                log("⚠️ \(name): the bridge on port \(port) belongs to a simulator that is shut down, so its"
                    + " runner cannot be starting — stopping and restarting it (the boot is waited for first)")
                return try await stopAndRelaunch()
            }
            // **実機の USB トンネル(iproxy)だけが消えたランナーは、張り直して答えるかを先に見る**。
            // 下の判定はこの無応答を起動の失敗と読み、生きた実機のランナーを作り直していた(端末で UI 自動化の
            // 承認を求めうる)
            let tunnelRestored = sim.physical && IOSDeviceTransport.restoreMissingTunnel(
                port: port, deviceUDID: sim.udid, wired: sim.wired, repoRoot: repoRoot,
                log: { log("→ \(name): \($0)") })
            // **起動中の最大寿命(startupTimeoutSeconds)を超えた pid は「起動中」ではあり得ない**
            // (StartingBridgeAge)。すぐ下の decide の quietFor(起動ログの mtime)は、複数 run に
            // またがって生き続けた長寿ランナーが直前の run でもログへ出力するため「最近書かれた」と
            // 誤読し .wait を返す —— pid ファイルの年齢はログの書き込み頻度に引きずられないので
            // ここで見分ける。ただし**即座には起動し直さない**: 古い pid でも起動ログが伸び続けている間は
            // 進行中とみなす(waitUntilReady は無音に対する締切)。予算を起動用の 180 秒から
            // ウェッジ確定の刻み(BridgeLivenessBudget.logSilenceSeconds)へ縮めるだけ
            var readyBudget = BridgeLauncher.startupTimeoutSeconds
            if tunnelRestored {
                // 生きたランナーはトンネルが通れば即座に答える。答えなければ下の catch で作り直す
                readyBudget = BridgeLivenessBudget.logSilenceSeconds
            } else if let pidFileModified = launcher.pidFileModified(),
               !StartingBridgeAge.isStillStarting(pidFileModified: pidFileModified,
                                                  startupTimeout: BridgeLauncher.startupTimeoutSeconds) {
                readyBudget = BridgeLivenessBudget.logSilenceSeconds
                log("⚠️ \(name): the bridge on port \(port) has a pid older than the"
                    + " \(Int(BridgeLauncher.startupTimeoutSeconds))s allowed to start, so it is not starting"
                    + " — waiting only \(Int(readyBudget))s of log silence before restarting it")
            }
            let elapsed = launcher.runnerElapsed()
            // .restart は elapsed != nil のときしか返らない(decide 参照)ので force unwrap は安全。
            // ログが伸びている間は起動側もまだ待っている(BridgeStartupWait)ので引き取る側も待つ
            if !tunnelRestored,
               StartingRunnerVerdict.decide(elapsed: elapsed, quietFor: launcher.logQuietFor(),
                                            simulatorBooted: simulatorBooted,
                                            budget: BridgeLauncher.startupTimeoutSeconds) == .restart {
                return try await stopUnresponsiveAndRelaunch(announcing:
                    "⚠️ \(name): the bridge on port \(port) has been alive for \(Int(elapsed!))s"
                    + " without answering or logging (past the \(Int(BridgeLauncher.startupTimeoutSeconds))s"
                    + " allowed for it to become ready) — stopping and restarting it")
            }
            let status: StatusResponse
            do {
                // 宛先は起動した側が記録した .endpoint を読む(LAN 経由の実機はループバックでは
                // 届かない。usb トンネルは host こそループバックだが token を記録している ——
                // endpoint ごと渡さないと host だけでは再現できない。仮想デバイスは記録が無く
                // load がループバック・token 無しを返す)
                status = try await launcher.waitUntilReady(
                    timeout: readyBudget,
                    endpoint: BridgeEndpoint.load(port: port, repoRoot: repoRoot),
                    log: { log("\(name): \($0)") }, isStopped: isStopped)
            } catch LauncherError.abandoned {
                // 引き取ったのは別の起動のランナー(止めない)。起こし直しもしない
                throw BridgeProvisionerError.notReady(port: port, underlying: LauncherError.abandoned)
            } catch {
                // 親を失ったゾンビ(再起動・kill で announce しないまま残ったランナー)。
                // 放置すると同じデバイスで何度でも待たされるので、止めてから同じポートで立て直す
                return try await stopUnresponsiveAndRelaunch(announcing:
                    "⚠️ \(name): the starting bridge (port \(port)) is not responding — stopping and restarting it")
            }
            // **引き取ったランナーの版は応答してから確かめる**(起動途中は /status に答えないので、
            // 再利用の判定=版一致を通らずにここへ来る)。旧ビルドのまま起動途中だったランナーを使うと、
            // 版を上げた修正が黙って効かない(v119 のツールの bridge up が v118 のランナーを返した実例がある)
            if Self.adoptedRunnerIsStale(status) {
                log("⚠️ \(name): the bridge that was starting on port \(port) is from an older build"
                    + " (v\(status.protocolVersion.map(String.init) ?? "?"), this tool expects"
                    + " v\(BridgeAPI.bridgeProtocolVersion)) — stopping and restarting it")
                return try await stopAndRelaunch()
            }
            // **同じ機械でも発行者ごとに Xcode が違いうる**(共有ランナー)ので、この判定も通す。
            // 起動した側の record() 書き込み前にここへ来ると「控え無し」で不一致扱いになるが、
            // それは他の劣化判定(版不一致・無応答・起動タイムアウト)と同じ「疑わしくば作り直す」側
            if !BridgeToolchainLedger.matchesCurrent(stateDir: fleetestStateDir, port: port) {
                log("⚠️ \(name): the bridge that was starting on port \(port) has no confirmed record of"
                    + " being built with this tool's Xcode toolchain — stopping and restarting it")
                return try await stopAndRelaunch()
            }
            if !BridgeToolchainLedger.sourcesMatch(
                stateDir: fleetestStateDir, port: port,
                current: BridgeToolchainLedger.sourcesDigest(bridge: bridge, repoRoot: repoRoot)) {
                log("⚠️ \(name): the bridge that was starting on port \(port) has no confirmed record of"
                    + " being built from the current bridge sources — stopping and restarting it")
                return try await stopAndRelaunch()
            }
            log("✅ \(name): took over the \(bridge) bridge that was starting (port \(port))")
            return port
        case .launch(let port, let needsInstall, let stopStalePort, let reclaimInApp):
            let stateDir = repoRoot.appendingPathComponent(".fleetest")
            if let stopStalePort {
                // 止める手段は記録の有無で決める(StaleBridgeStop。純粋関数でテスト固定):
                // inapp(.inapp あり)は simctl terminate / xcuitest(.pid あり)は stopAndWait /
                // **どちらの記録も無い**= 別クローンが起動した・記録前に中断された in-app ブリッジは
                // ポートの LISTEN 実体を PortHolder で止める(.pid 経路へ流すと
                // 「no .fleetest/bridge.pid」で止めそこね、掴んだままのポートと衝突する)
                let stalePath = InAppBridgeState.url(stateDir: stateDir, port: stopStalePort)
                let pidPath = stateDir.appendingPathComponent("bridge-\(stopStalePort).pid")
                switch StaleBridgeStop.decide(
                    hasInAppRecord: FileManager.default.fileExists(atPath: stalePath.path),
                    hasPidFile: FileManager.default.fileExists(atPath: pidPath.path)) {
                case .terminateRecordedInApp:
                    log("→ \(name): terminating an in-app bridge injected into a different app (port \(stopStalePort)) and restarting")
                    InAppBridgeState.terminateAndRemove(at: stalePath)
                case .stopRunner:
                    log("→ \(name): stopping a bridge from an older build (port \(stopStalePort)) and restarting")
                    do {
                        try await BridgeLauncher(repoRoot: repoRoot, device: sim.udid,
                                                 port: stopStalePort,
                                                 physical: sim.physical).stopAndWait()
                    } catch {
                        log("⚠️ \(name): failed to stop the stale bridge (port \(stopStalePort)): \(error.localizedDescription)")
                    }
                case .stopPortHolder:
                    switch PortHolder.stopIfOwnedBridge(
                        port: stopStalePort, stateDir: stateDir,
                        derivedDataPath: stateDir.appendingPathComponent("DerivedData"),
                        ownerUDID: sim.udid) {
                    case .stopped(let holder):
                        log("🔧 \(name): stopped an untracked bridge left on port \(stopStalePort) (\(holder))")
                    case .notFound:
                        log("→ \(name): the untracked bridge on port \(stopStalePort) is no longer listening")
                    case .foreign(let holder):
                        log("⚠️ \(name): could not stop the untracked bridge on port \(stopStalePort) — it is held by \(holder)")
                    }
                }
            }
            // **これから使うポートを今 LISTEN しているプロセス**を、記録の有無に関わらず確かめる。
            // 記録の無い残骸(別クローン・別デバイスで背面に回った in-app ブリッジ)は /status に
            // 答えないので scan に映らず、採番では空きに見える(全シミュレータはホストの loopback を
            // 共有するのでポートはデバイスを跨いで一意)。そのまま注入すると bind できず
            // 「did not respond in time」で落ち、原因が残骸だと分からない(受け手報告)。
            // 記録の有無に関わらず、実際に LISTEN されている場合のみ占有者の実体を確認して停止する
            // (記録どおりに blind に terminate すると同アプリの別ポートの現役ブリッジを誤殺する実害あり)
            switch PortHolder.stopIfOwnedBridge(
                port: port, stateDir: stateDir,
                derivedDataPath: stateDir.appendingPathComponent("DerivedData"),
                ownerUDID: sim.udid) {
            case .stopped(let holder):
                log("🔧 \(name): stopped a leftover bridge holding port \(port) (\(holder))")
            case .notFound:
                break
            case .foreign(let holder):
                // xcuitest は bindFailed → portInUse 経路が拾って明示エラーになる。
                // **in-app には bind 失敗の検知が無い**(注入先アプリの中で黙って失敗する)ので、
                // 撃たずにここで原因を名指しして落とす
                if bridge == "inapp" {
                    throw BridgeProvisionerError.notReady(
                        port: port, underlying: LauncherError.portInUse(port: port, holder: holder))
                }
                // **別の台の in-app ブリッジが採っていたら、撃つ前に別のポートへ計画し直す**(in-app の起こし直しの
                // 間は台帳も待受も無く、計画の時点では空きに見える。撃つと bind の衝突で失敗する)。1回だけ。
                // 計画し直したポートで入り直すので、記録・ready 待ち・戻り値はすべて新しいポート
                if !replanned, !sim.physical,
                   let other = PortHolder.anotherDevicesInAppUDID(port: port, ownerUDID: sim.udid),
                   let next = try? replanXCUITestPort(sim: sim, heldPort: port) {
                    log("→ \(name): port \(port) is held by another device's in-app bridge (udid \(other))"
                        + " — planning the XCUITest bridge on port \(next.port) instead")
                    return try await executeBridge(
                        bridge: bridge,
                        plan: .launch(port: next.port, needsInstall: needsInstall, stopStalePort: nil,
                                      reclaimInApp: next.reclaimInApp),
                        name: name, sim: sim, bundleID: bundleID, preinstallAppPath: preinstallAppPath,
                        signingAppPath: signingAppPath, claimed: claimed, log: log, lockHold: lockHold, keepPeerPort: keepPeerPort,
                        escalating: true, replanned: true)
                }
                log("⚠️ \(name): port \(port) is held by an unrelated process (\(holder))")
            }
            // **起動より前に控える**(BridgeToolchainLedger)。ready の後に書くと、別プロセスが
            // `.adopt` でこのブリッジを引き取るとき「控え無し」を見て**正常なブリッジを止めてしまう**
            // —— 引き取る側は /status が答えた瞬間に見に来るので、起動側が ready の後に書く形だと
            // 必ずその窓に入りうる。古いポートの停止はここまでに済んでいる
            BridgeToolchainLedger.record(stateDir: stateDir, port: port,
                                         sources: BridgeToolchainLedger.sourcesDigest(bridge: bridge, repoRoot: repoRoot))
            if reclaimInApp {
                try? FileManager.default.removeItem(
                    at: InAppBridgeState.url(stateDir: stateDir, port: port))
            }
            // 起動済みの端末(実機を含む)だけここで立てる。未起動の Simulator は起動の後(下)で立てる ——
            // 先に立てると「ブリッジを起動中」が「デバイスを起動中」より前に一瞬出る
            if sim.physical || sim.booted { supplyStage?(name, "ios", .bridge) }
            log("→ \(name): starting the \(bridge) bridge (port \(port), \(sim.name) \(sim.os))...")
            if bridge == "inapp" {
                // planBridge が bundleID 必須を検証済み(ここは保険)
                guard let bundleID else {
                    throw BridgeProvisionerError.inAppNeedsBundleID(name: name)
                }
                // 起動前に、同一デバイスの再利用対象外 in-app ゾンビを掃除する(累積の発生源対策)。
                // in-app ブリッジは対象アプリが背面化で suspend されると /status 無応答になり
                // scanRunningBridges に映らない=再利用も stale 停止もされず、inapp run のたびに
                // 1本ずつ .inapp 状態ファイルが積もる(実測: 連続 inapp で 6→12)。放置すると
                // ポート範囲を食い潰し・シミュレータのリソースを消費する(scan の遅延自体は
                // status(timeout:) 化で別途緩和済み)。
                // reclaimInAppOrphans は simctl 掃除なので実機では撃たない(実機は iproxy のトンネルだけで、ゾンビの溜まり方が違う)
                if !sim.physical { reclaimInAppOrphans(udid: sim.udid, exceptPort: port, name: name, log: log) }
                let launcher = InAppLauncher(repoRoot: repoRoot, udid: sim.udid, port: port,
                                             physical: sim.physical, appBundle: signingAppPath, wired: sim.wired,
                                             keepPeerPort: sim.physical ? keepPeerPort : nil)
                let supplyStage = self.supplyStage
                // **段の境目ごとに止まった run を見る**(起動 → 入れ直し → 起動し直し)。見ないと、止めた run が入れ直しと
                // アプリの起動まで走り続け、止めた後に in-app ブリッジがポートを掴んだまま残った(M1Ultra の Duo で観測)。
                // 段の中の外部コマンド(simctl install 等)は打ち切らない = 段の後で抜ける
                let isStopped = self.isStopped
                if isStopped() { throw LauncherError.abandoned }
                // dylib ビルドは prepareSharedBuilds で完了済み(ここで buildIfNeeded すると並列で競合)
                try await Task.detached(priority: .userInitiated) {
                    if !sim.physical, !sim.booted, bootHandled.withLock({ $0.insert(sim.udid).inserted }) {
                        supplyStage?(name, "ios", .booting)
                    }
                    if !sim.physical { try launcher.ensureBooted(log: log) }  // simctl launch はブート済み前提(実機にブートは無い)
                    self.applySimulatorServices(sim: sim, name: name, log: log)
                    if isStopped() { throw LauncherError.abandoned }
                    if preinstallAppPath != nil, needsInstall { supplyStage?(name, "ios", .installing) }
                    try self.ensureAppInstalled(deviceName: name, sim: sim, bundleID: bundleID,
                                                preinstallAppPath: preinstallAppPath,
                                                needsInstall: needsInstall
                                                    || self.erasedSimulators.withLock { $0.contains(sim.udid) },
                                                log: log)
                }.value
                if isStopped() { throw LauncherError.abandoned }
                supplyStage?(name, "ios", .bridge)
                do {
                    // **in-app は relaunch の中で記録の書き込みと ready 待ちが分かれていない**ので、
                    // 確保の合図は戻ってから(= この経路はロックの短縮が効かない)
                    try await launcher.relaunch(bundleID: bundleID)
                    await claimed()
                } catch {
                    // 起動したアプリを残さない(ブリッジの無いアプリが前面に残ると次の run でも
                    // 残骸になる)。記録は relaunch が ready 前に書いているのでここで消す
                    try? launcher.terminate(bundleID: bundleID)
                    try? FileManager.default.removeItem(
                        at: InAppBridgeState.url(stateDir: stateDir, port: port))
                    // **原因を名指しする**: 同じポートを別プロセスが掴んでいたなら、それが答え。
                    // 「応答が無い」だけでは残骸が原因だと分からず、人がノートに書き残して初めて
                    // 次の人が気付ける状態だった(受け手報告)
                    // **元の失敗(到達待ちがどう失敗したか)は残す**。実機では先に自分で張った iproxy が必ず見つかるので、
                    // 持ち主の名指しは、この run のデバイスのトンネルでないときだけ付ける
                    if let holder = PortHolder.describe(port: port),
                       !PortHolder.isOwnTunnel(listener: holder, port: port, udid: sim.udid) {
                        throw BridgeProvisionerError.notReady(
                            port: port, underlying: LauncherError.portInUse(port: port, holder: holder))
                    }
                    throw error
                }
                // 今のブリッジが答えてから、同じ端末の使い終えたトンネルを止める(入口の掃除では見分けられない)
                if sim.physical {
                    await StaleLedgerSweep.sweepTunnelOnlyPorts(portRange: BridgeDiscovery.portRange, stateDir: stateDir,
                                                                onlyInAppOf: sim.udid, log: { log("\(name): \($0)") })
                }
            } else {
                let launcher = BridgeLauncher(repoRoot: repoRoot, device: sim.udid, port: port,
                                              physical: sim.physical)
                // **起動はロックされた端末では拒否される**。ここで解除を待つ(待ちきれなくても
                // 起動は試みる)。待たずに撃つと deviceprep が `Unlock <name> to Continue` の
                // まま留まり、`Failed to resume target process` でセッションごと死ぬ
                if sim.physical {
                    let state = await IOSPhysicalDeviceLock.waitForUnlock(
                        udid: sim.udid, deviceName: name,
                        timeout: BridgeLauncher.startupTimeoutSeconds,
                        log: { log("\(name): \($0)") },
                        waiting: { userAction?(name, $0 ? .unlock : nil) })
                    // **ロックのままなら撃たない**: 起動しても deviceprep に拒否され、締切ぶん
                    // (もう 180 秒)待ってから同じ理由で落ちるだけ。unknown は促していないので通す
                    if state == .locked {
                        throw BridgeProvisionerError.deviceLocked(
                            name: name, waited: BridgeLauncher.startupTimeoutSeconds)
                    }
                }
                // **ブートはランナーの起動予算の外で待ち切る**(SimulatorBoot)。xcodebuild に任せると
                // 再起動直後の 8 台同時ブートがランナーの 180 秒に混ざり、何も書かないまま全滅する
                if !sim.physical {
                    if !sim.booted, bootHandled.withLock({ $0.insert(sim.udid).inserted }) {
                        supplyStage?(name, "ios", .booting)
                        log("→ \(name): booting the simulator before starting the xcuitest runner"
                            + " (the boot is not counted against the runner's start-up budget)")
                    }
                    try await Task.detached(priority: .userInitiated) {
                        try SimulatorBoot.ensureBooted(udid: sim.udid, log: log)
                        self.applySimulatorServices(sim: sim, name: name, log: log)
                        // ランナーを起こす前だけ(SpringBoard の起こし直しはランナーも落とす)。外観を届けない SpringBoard は
                        // 起動の時点で決まり、そのまま使い続けると外観を変えるシナリオが毎回 display-not-applied で払う。
                        // 同じ台の in-app ブリッジを使い回しうるなら起こし直さない(注入したアプリも落ちる = 記録だけ残し run の中の回復に任せる)
                        if case .unchecked(let why) = SimulatorAppearanceArbiter.ensureResponsive(
                            udid: sim.udid, restartAllowed: !InAppBridgeState.hasRecord(stateDir: stateDir, udid: sim.udid),
                            log: { log("\(name): \($0)") }) {
                            log("\(name): could not check whether SpringBoard applies appearance changes (\(why))")
                        }
                    }.value
                    supplyStage?(name, "ios", .bridge)
                }
                // **xctestrun を準備段の保証に頼らない**(ensureRunnerBuilt の doc)。計画どおりの
                // .launch では準備段が済ませているので、ここは有無を見るだけでビルドしない
                let repoRoot = repoRoot
                let runnerBuilding = self.runnerBuilding
                try await Task.detached(priority: .userInitiated) {
                    try Self.ensureRunnerBuilt(launcher: launcher, repoRoot: repoRoot, sim: sim, log: log, building: runnerBuilding)
                    try launcher.startDetached()
                }.value
                // **ここでポートは確保済み**(startDetached が pid ファイルを書く)。以降の
                // ready 待ちはロックの外でよい = 他ワーカーの供給と並行に進む
                await claimed()
                // 実機はデバイス内ループバックに届かない。/status を叩く前に到達手段
                // (LAN の宛先解決 or iproxy の USB トンネル)を確立して endpoint を記録する
                var endpoint = BridgeEndpoint(port: port)
                if sim.physical {
                    do {
                        endpoint = try await IOSDeviceTransport.establish(
                            port: port, deviceUDID: sim.udid, repoRoot: repoRoot,
                            wired: sim.wired, token: launcher.bridgeToken, log: { log("\(name): \($0)") },
                            approvalPending: { userAction?(name, $0 ? .approveAutomation : nil) })
                    } catch {
                        // 到達手段が確立できなくても xcodebuild は実機で走り続ける。止めないと
                        // 失敗のたびに常駐ランナーとポートが実機に溜まる(実測で 5 本残った)
                        try? launcher.stop()
                        throw error
                    }
                    log("→ \(name): connecting to the physical-device bridge at \(endpoint.host):\(port)")
                }
                do {
                    try await launcher.waitUntilReady(endpoint: endpoint,
                                                      log: { log("\(name): \($0)") },
                                                      approvalPending: { userAction?(name, $0 ? .approveAutomation : nil) },
                                                      isStopped: isStopped)
                } catch let error as LauncherError {
                    guard case .portInUse = error else {
                        try? launcher.stop()
                        throw BridgeProvisionerError.notReady(port: port, underlying: error)
                    }
                    // 失敗した試行の pid ファイルを掃除してから占有者を特定・後始末を試みる
                    try? launcher.stop()
                    // **実機はポートを端末の上で握られている**(ランナーは端末の中で bind する)。ホストの持ち主探しでは
                    // 見えず、採番でも避けられない —— 実測(iPhone SE3)は前の run の in-app ブリッジが、背面に残った
                    // 対象アプリの中で同じ番号を待ち受けていた(inapp-boost モードは XCUITest を先に起動するので、in-app の
                    // 起こし直しがアプリを止めるより前に衝突する)。対象アプリを止めて、同じポートで1回だけ撃ち直す
                    if sim.physical {
                        let held = "a listener on the device itself (not on this Mac)"
                        guard let bundleID else {
                            throw BridgeProvisionerError.notReady(
                                port: port, underlying: LauncherError.portInUse(port: port, holder: held))
                        }
                        log("🔧 \(name): port \(port) is held on the device itself — quitting \(bundleID) there"
                            + " (an in-app bridge left in it from an earlier run can hold the port) and retrying once")
                        InAppLauncher.terminateOnPhysicalDevice(udid: sim.udid, bundleID: bundleID)
                        do {
                            try await Task.detached(priority: .userInitiated) {
                                try launcher.startDetached()
                            }.value
                            let retried = try await IOSDeviceTransport.establish(
                                port: port, deviceUDID: sim.udid, repoRoot: repoRoot,
                                wired: sim.wired, token: launcher.bridgeToken, log: { log("\(name): \($0)") },
                                approvalPending: { userAction?(name, $0 ? .approveAutomation : nil) })
                            try await launcher.waitUntilReady(endpoint: retried,
                                                              log: { log("\(name): \($0)") },
                                                              approvalPending: { userAction?(name, $0 ? .approveAutomation : nil) },
                                                              isStopped: isStopped)
                        } catch let retryError as LauncherError {
                            try? launcher.stop()
                            guard case .portInUse = retryError else {
                                throw BridgeProvisionerError.notReady(port: port, underlying: retryError)
                            }
                            throw BridgeProvisionerError.notReady(
                                port: port, underlying: LauncherError.portInUse(port: port, holder: held))
                        } catch {
                            try? launcher.stop()
                            throw BridgeProvisionerError.notReady(port: port, underlying: error)
                        }
                        log("✅ \(name): \(bridge) bridge ready (port \(port))")
                        return port
                    }
                    let outcome = PortHolder.stopIfOwnedBridge(
                        port: port, stateDir: repoRoot.appendingPathComponent(".fleetest"),
                        derivedDataPath: launcher.derivedDataPath, ownerUDID: sim.udid)
                    let description: String
                    switch outcome {
                    case .stopped(let d):
                        description = d
                    case .foreign(let d):
                        throw BridgeProvisionerError.notReady(
                            port: port, underlying: LauncherError.portInUse(port: port, holder: d))
                    case .notFound:
                        throw BridgeProvisionerError.notReady(
                            port: port, underlying: LauncherError.portInUse(port: port, holder: nil))
                    }
                    log("🔧 \(name): stopping a leftover process on port \(port) and retrying (\(description))")
                    // 1 回だけ同一ポートで再試行する(無限ループ禁止。再失敗はここで諦める)
                    do {
                        try await Task.detached(priority: .userInitiated) {
                            try launcher.startDetached()
                        }.value
                        try await launcher.waitUntilReady(isStopped: isStopped)
                    } catch {
                        try? launcher.stop()
                        throw BridgeProvisionerError.notReady(port: port, underlying: error)
                    }
                } catch {
                    // 後始末せずに投げると assignPort がこのポートを使用中とみなし続け採番がずれていく
                    try? launcher.stop()
                    throw BridgeProvisionerError.notReady(port: port, underlying: error)
                }
            }
            log("✅ \(name): \(bridge) bridge ready (port \(port))")
            return port
        }
    }

    /// 同一 UDID の再利用対象外 in-app ゾンビ(.inapp 状態ファイルは残るが scanRunningBridges には
    /// 映らない suspend 個体)を、新しい in-app ブリッジを起動する前に掃除する。exceptPort(今回
    /// 起動するポート)は除外する。
    /// 誤殺防止: terminate(bundleID) で blind に止めると同アプリの別ポートの現役ブリッジを誤殺して
    /// 実行中ワーカーが連鎖死する実害があったため(reclaimInApp のコメント参照)、ここでも
    /// PortHolder(実際に LISTEN している場合のみ占有者を確認して停止・無人なら記録削除)を使う。
    /// scan に映らない=同一 provision 内で再利用中ではない(launch 側でのみ呼ぶ)ため、掃除しても
    /// 稼働中ブリッジは殺さない。ファイルは全ケースで削除する(stale 記録を残さない)。
    private func reclaimInAppOrphans(udid: String, exceptPort: UInt16, name: String,
                                    log: (String) -> Void) {
        let stateDir = repoRoot.appendingPathComponent(".fleetest")
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: stateDir, includingPropertiesForKeys: nil) else { return }
        for entry in entries where entry.lastPathComponent.hasPrefix("bridge-")
            && entry.pathExtension == "inapp" {
            let portStr = entry.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: "bridge-", with: "")
            guard let orphanPort = UInt16(portStr), orphanPort != exceptPort,
                  let state = InAppBridgeState.read(at: entry), state.udid == udid else { continue }
            if case .stopped(let holder) = PortHolder.stopIfOwnedBridge(
                port: orphanPort, stateDir: stateDir,
                derivedDataPath: stateDir.appendingPathComponent("DerivedData"), ownerUDID: udid) {
                log("🔧 \(name): stopped a leftover in-app bridge on the same device (port \(orphanPort)) (\(holder))")
            }
            try? FileManager.default.removeItem(at: entry)
        }
    }

    /// autoInstall で入れ直す理由の事実の句。実機は入れ済みの中身を比べる口が無いので「変わった」と言わない
    static func installReason(physical: Bool) -> String {
        physical ? "the installed app's contents cannot be compared on a physical device, so it is reinstalled"
                 : "the contents changed"
    }

    /// inapp の注入起動(simctl launch)はアプリのインストールが前提。autoInstall
    /// (preinstallAppPath)有りなら needsInstall(=installedAppIsCurrent の否定)のときだけ
    /// インストールする。無しなら存在確認のみ行い、未インストールは appNotInstalled を投げる
    /// (provision() が該当デバイスだけ離脱させて続行する)。
    private func ensureAppInstalled(deviceName: String, sim: SimDeviceInfo, bundleID: String,
                                    preinstallAppPath: String?, needsInstall: Bool,
                                    log: @escaping @Sendable (String) -> Void) throws {
        if let preinstallAppPath {
            guard needsInstall else { return }
            log("→ \(deviceName): installing \(bundleID) (autoInstall: \(Self.installReason(physical: sim.physical)))...")
            // 実機は devicectl(simctl は物理端末を知らず "Invalid device" で落ちる)。実機のインストールは遅い(timeout 600)
            let install = sim.physical
                ? try Shell.run(["xcrun", "devicectl", "device", "install", "app", "--device", sim.udid, preinstallAppPath], timeout: 600)
                : try Shell.run(["xcrun", "simctl", "install", sim.udid, preinstallAppPath], timeout: SimctlTimeout.copy)
            guard install.status == 0 else {
                throw BridgeProvisionerError.preinstallFailed(device: deviceName, detail: install.tail)
            }
            log("✅ \(deviceName): install complete")
            return
        }
        if sim.physical {
            // 実機はコンテナ問い合わせの手段が simctl に無い。devicectl でインストール済みを確かめる
            let check = try Shell.run(["xcrun", "devicectl", "device", "info", "apps", "--device", sim.udid,
                                       "--bundle-id", bundleID, "--json-output", "-", "-q"], timeout: 60)
            guard check.status == 0, check.output.contains(bundleID) else {
                throw BridgeProvisionerError.appNotInstalled(
                    device: deviceName, bundleID: bundleID, udid: sim.udid)
            }
            return
        }
        let check = try Shell.run(["xcrun", "simctl", "get_app_container", sim.udid, bundleID],
                                  timeout: InstalledAppCheck.containerQueryTimeoutSeconds)
        guard check.status == 0 else {
            throw BridgeProvisionerError.appNotInstalled(
                device: deviceName, bundleID: bundleID, udid: sim.udid)
        }
    }
}
