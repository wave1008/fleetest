// BridgeProvisioner の劣化したランナーの起動し直し・測り直し・シミュレータの再起動(供給時の回復と run 中の recheckRunner)。

import Foundation
import Synchronization
import FTCore

extension BridgeProvisioner {
    /// 1 ブリッジ分のプラン実行(ポート採番・再利用判定はプランニングで確定済み)
    /// - claimed: **ポートを確保した(pid ファイル/記録を書いた)直後**に撃つ。これで
    ///   ProvisionLock が解け、ready 待ちは他ワーカーと並行になる。再利用・引き取りは新しく
    ///   確保しないので即座に撃つ
    /// 劣化した XCUITest ランナーを止めて**同じポートで**起動し直す。供給時の再利用と run 中の
    /// 測り直し(`recheckRunner`)の共通手順 —— 片方だけ直すと同じ劣化に 2 通りの直し方ができる。
    /// xcuitest の起動枝は bundleID / preinstallAppPath / signingAppPath を使わない(in-app の枝だけが使う)。
    /// **起動し直した直後にもう 1 問測る** —— 新しいランナーでも遅ければ遅さはランナーのプロセスに無く、
    /// 起動し直しは空振り(1 回約 10 秒)なので、そのデバイスはこのプロセスでもう起動し直さない(RunnerRestartFutility)。
    /// **効いたかは `restartHelped` だけが決める**(答えなかった・測れなかったも「直った」に数えない)。
    /// **この事実は RunnerSlownessStore へも持ち越す**(run をまたいで残る印。次の run の供給は
    /// これを見てシミュレータの再起動 → 初期化を試す)
    private func restartRunner(name: String, sim: SimDeviceInfo, port: UInt16,
                               claimed: @escaping @Sendable () async -> Void,
                               log: @escaping @Sendable (String) -> Void,
                               lockHold: ProvisionLockHold?) async throws
        -> (port: UInt16, helped: Bool, after: RunnerAccessibilityHealth.ProbeOutcome) {
        let launcher = BridgeLauncher(repoRoot: repoRoot, device: sim.udid, port: port,
                                      physical: sim.physical)
        let restarted = try await ProvisionLockHold.duringRestart(lockHold, claimed: claimed, onWait: { log("→ " + $0) }) { held in
            try? await launcher.stopAndWait()
            // **シミュレータは SpringBoard を先に起こし直す**: 劣化の物差し(`/systemalert` = SpringBoard への1問)が遅いのは
            // SpringBoard の側で、ランナーの起動し直しだけでは直らなかった(実測 3.5s のまま)。起こし直すと 0.11〜0.18s。
            // ランナーと前面のアプリも落ちるが、ランナーはこの直後に作り直し、呼び手はアプリを起動し直す時点でだけ撃つ
            if !sim.physical {
                let respring = SimulatorSpringBoard.restart(udid: sim.udid)
                log(respring.ok ? "→ \(name): restarted SpringBoard before restarting the xcuitest bridge"
                    : "⚠️ \(name): restarting SpringBoard failed (\(respring.detail)) — restarting the xcuitest bridge only")
            }
            return try await executeBridge(
                bridge: "xcuitest",
                plan: .launch(port: port, needsInstall: false, stopStalePort: nil, reclaimInApp: false),
                name: name, sim: sim, bundleID: nil, preinstallAppPath: nil, signingAppPath: nil, claimed: held, log: log,
                escalating: true)
        }
        let after = await RunnerAccessibilityHealth.probe(port: restarted, repoRoot: repoRoot)
        guard !RunnerAccessibilityHealth.restartHelped(after: after) else { return (restarted, true, after) }
        let alreadyTried = RunnerSlownessStore.current(stateDir: fleetestStateDir, key: sim.udid)
        recordRecoveryFailure(udid: sim.udid, after: after, state: .runnerRestartDidNotHelp)
        log(RunnerAccessibilityHealth.restartDidNotHelpMessage(name: name, port: restarted, after: after,
                                                               simulator: !sim.physical, alreadyTried: alreadyTried))
        return (restarted, false, after)
    }

    /// 回復が効かなかった事実を、このプロセス(RunnerRestartFutility)と run をまたぐ印(RunnerSlownessStore)へ残す。
    /// 答えなかったデバイスはワーカー復帰の門(`shouldReviveWorker`)のためにも印を付ける
    private func recordRecoveryFailure(udid: String, after: RunnerAccessibilityHealth.ProbeOutcome,
                                       state: RunnerSlowness) {
        RunnerRestartFutility.shared.mark(udid: udid)
        if case .noAnswer = after { RunnerRestartFutility.shared.markUnanswering(udid: udid) }
        RunnerSlownessStore.mark(stateDir: fleetestStateDir, key: udid, state: state)
    }

    /// 回復の直後でも答えなかったデバイスは、この run では使えない(供給の部分失敗で離脱する)。遅いだけなら使い続ける
    private func failIfNotAnswering(name: String, port: UInt16,
                                    after: RunnerAccessibilityHealth.ProbeOutcome) throws {
        if case .noAnswer(let waited) = after {
            throw BridgeProvisionerError.runnerNotAnswering(name: name, port: port, waited: waited)
        }
    }

    /// 印があるデバイスの次の一手(供給の入口が `.reuse` / `.launch` のどちらでも呼ぶ)。
    /// シミュレータを再起動して測り、直らなければ(`block == nil` なら)**同じ供給の中で**初期化して測る。
    /// **初期化はこの再起動の後の測りが直っていないと出たときだけ**(印は古いことがある = 印だけで消さない)。
    /// 効いたら印を消し、最後まで直らなければ印を進める
    /// (再起動止まり = simulatorRestartDidNotHelp / 初期化後 = wipeDidNotHelp)。**リースのあるデバイスは呼び手の
    /// `supplySlownessAction` が弾く**。最後に答えなかったデバイスは `failIfNotAnswering` で離脱させる
    func escalateStuckRunner(
        block: RunnerAccessibilityHealth.WipeBlock?, name: String, sim: SimDeviceInfo, port: UInt16,
        claimed: @escaping @Sendable () async -> Void, log: @escaping @Sendable (String) -> Void,
        lockHold: ProvisionLockHold?
    ) async throws -> UInt16 {
        log(RunnerAccessibilityHealth.restartingSimulatorMessage(name: name, port: port))
        let result = try await restartSimulatorAndRunner(name: name, sim: sim, port: port, erase: false,
                                                         claimed: claimed, log: log, lockHold: lockHold)
        if result.helped {
            RunnerSlownessStore.clear(stateDir: fleetestStateDir, key: sim.udid)
            RunnerRestartFutility.shared.clear(udid: sim.udid)
            return result.port
        }
        guard block == nil else {
            // 再起動で直らず、初期化できない状態
            recordRecoveryFailure(udid: sim.udid, after: result.after, state: .simulatorRestartDidNotHelp)
            log(RunnerAccessibilityHealth.simulatorRestartDidNotHelpMessage(
                name: name, port: result.port, after: result.after))
            if let block { log(RunnerAccessibilityHealth.wipeSkippedMessage(name: name, udid: sim.udid, block: block)) }
            try failIfNotAnswering(name: name, port: result.port, after: result.after)
            return result.port
        }
        guard RunnerAccessibilityHealth.mayEraseAfterRestart(result.after) else {
            recordRecoveryFailure(udid: sim.udid, after: result.after, state: .simulatorRestartDidNotHelp)
            throw BridgeProvisionerError.runnerNotMeasurable(name: name, port: result.port)
        }
        log(RunnerAccessibilityHealth.erasingSimulatorMessage(
            name: name, port: result.port, after: result.after))
        let wiped = try await restartSimulatorAndRunner(name: name, sim: sim, port: port, erase: true,
                                                        claimed: claimed, log: log, lockHold: lockHold)
        if wiped.helped {
            RunnerSlownessStore.clear(stateDir: fleetestStateDir, key: sim.udid)
            RunnerRestartFutility.shared.clear(udid: sim.udid)
            return wiped.port
        }
        recordRecoveryFailure(udid: sim.udid, after: wiped.after, state: .wipeDidNotHelp)
        log(RunnerAccessibilityHealth.wipeDidNotHelpMessage(name: name, port: wiped.port, after: wiped.after))
        try failIfNotAnswering(name: name, port: wiped.port, after: wiped.after)
        return wiped.port
    }

    /// 稼働中の XCUITest ランナーを 1 問測り、劣化していれば起動し直す(.reuse の通常分岐と、新しく起動した直後の両方が通る
    /// 1 箇所 —— 分かれると同じデバイスで判断が食い違う)。起動し直したら新しいポート、触らなかったら nil。
    /// 起動し直しても 1 問にも答えないデバイスは `failIfNotAnswering` で、この run では使えないものとして離脱させる(遅いだけなら使い続ける)
    func probeAndRestartIfDegraded(name: String, sim: SimDeviceInfo, port: UInt16,
                                           claimed: @escaping @Sendable () async -> Void,
                                           log: @escaping @Sendable (String) -> Void,
                                           lockHold: ProvisionLockHold?) async throws -> UInt16? {
        let injected = RunnerAccessibilityHealth.injectedSlowPorts().contains(port)
        let probe = injected ? nil : await RunnerAccessibilityHealth.probe(port: port, repoRoot: repoRoot)
        guard injected || RunnerAccessibilityHealth.isDegraded(probe) else {
            if case .answered = probe {
                RunnerRestartFutility.shared.clear(udid: sim.udid)
                // 測って健全なら run を跨ぐ印も消す(実機は印があってもここへ来る = supplySlownessAction。
                // 消さないと、一度劣化した実機が回復した後も毎 run「そのまま使う」の文を出し続ける)
                RunnerSlownessStore.clear(stateDir: fleetestStateDir, key: sim.udid)
            }
            return nil
        }
        if RunnerRestartFutility.shared.contains(udid: sim.udid) {
            log(RunnerAccessibilityHealth.keptSlowRunnerMessage(name: name, port: port))
            return nil
        }
        if RunnerAccessibilityHealth.hasForeignLease(udid: sim.udid, stateDir: fleetestStateDir) {
            // 兄弟の分岐(.restartSimulator・ツールチェーン)と同じ門: 他のセッションのランナーを起動し直すとそのセッションが落ちる
            log(RunnerAccessibilityHealth.keptBecauseLeasedNowMessage(name: name, port: port))
            return nil
        }
        log(RunnerAccessibilityHealth.restartMessage(name: name, port: port, probe: probe, injected: injected))
        let result = try await restartRunner(name: name, sim: sim, port: port, claimed: claimed, log: log,
                                             lockHold: lockHold)
        if result.helped { RunnerSlownessStore.clear(stateDir: fleetestStateDir, key: sim.udid) }
        try failIfNotAnswering(name: name, port: result.port, after: result.after)
        return result.port
    }

    /// この供給で初期化してよいか(`wipeBlock`)。アプリを入れ直すのは `preinstallAppPath` がある供給だけ
    func wipeBlock(sim: SimDeviceInfo, hasForeignLease: Bool, preinstallAppPath: String?)
        -> RunnerAccessibilityHealth.WipeBlock? {
        RunnerAccessibilityHealth.wipeBlock(
            isSimulator: !sim.physical, hasForeignLease: hasForeignLease,
            runReinstallsApp: mayEraseSimulatorForRecovery && preinstallAppPath != nil)
    }

    /// 印があるデバイスの次の一手: ランナーの起動し直しだけでは直らなかったと分かっているデバイスを、
    /// **シミュレータごと**再起動(`erase == false`)または初期化(`erase == true`)してから同じ手順(launch→probe)で
    /// 測り直す。`DeviceBooter.shutdownOne`/`bootOne`(BlankWorkerTriage が文書化する回復手順と同じ
    /// shutdown→boot)と `DeviceWiper` は FTAndroid に居り、FTAndroid → FTBridgeClient の依存方向のためここから
    /// 呼べない(循環)。同じ土台(Shell + SimulatorCatalog.shutdownObservation / `SimulatorEraseForRecovery`)をここへ直接使う。
    /// **リースのあるデバイスはここへ来る前に呼び手(supplySlownessAction)が弾く**
    private func restartSimulatorAndRunner(name: String, sim: SimDeviceInfo, port: UInt16, erase: Bool,
                                           claimed: @escaping @Sendable () async -> Void,
                                           log: @escaping @Sendable (String) -> Void,
                                           lockHold: ProvisionLockHold?) async throws
        -> (port: UInt16, helped: Bool, after: RunnerAccessibilityHealth.ProbeOutcome) {
        let launcher = BridgeLauncher(repoRoot: repoRoot, device: sim.udid, port: port,
                                      physical: sim.physical)
        // シミュレータを止めた時点でランナーが落ちうるので、再起動・初期化も含めてロックの中で行う
        let restarted = try await ProvisionLockHold.duringRestart(lockHold, claimed: claimed, onWait: { log("→ " + $0) }) { held in
            if erase {
                try await SimulatorEraseForRecovery.erase(udid: sim.udid, name: name, log: log)
                self.erasedSimulators.withLock { _ = $0.insert(sim.udid) }
            } else {
                try await self.rebootSimulator(udid: sim.udid, name: name, log: log)
            }
            try? await launcher.stopAndWait()
            return try await executeBridge(
                bridge: "xcuitest",
                plan: .launch(port: port, needsInstall: false, stopStalePort: nil, reclaimInApp: false),
                name: name, sim: sim, bundleID: nil, preinstallAppPath: nil, signingAppPath: nil, claimed: held, log: log,
                escalating: true)
        }
        let after = await RunnerAccessibilityHealth.probe(port: restarted, repoRoot: repoRoot)
        return (restarted, RunnerAccessibilityHealth.restartHelped(after: after), after)
    }

    /// simctl shutdown → boot。exit code を当てにしない(macOS 27 beta 3 は「Unable to
    /// shutdown...」(405)を返しつつ実際には Booted のまま残ることがある —— DeviceBooter.shutdownOne
    /// と同じ理由・同じ手当て)ので、実状態(SimulatorCatalog.shutdownObservation)で成否判定して
    /// 最大 3 回試す
    private func rebootSimulator(udid: String, name: String, log: (String) -> Void) async throws {
        if SimulatorCatalog.shutdownObservation(udid: udid) != .stopped {
            // 手順と定数は SimulatorShutdownRetry(DeviceBooter.shutdownOne と共有)
            let outcome = await SimulatorShutdownRetry.shutdown(udid: udid)
            guard outcome.observation == .stopped else {
                throw BridgeProvisionerError.simulatorRebootFailed(
                    name: name,
                    detail: "the simulator did not stop after"
                        + " \(SimulatorShutdownRetry.attempts) attempts")
            }
        }
        do {
            try SimulatorBoot.ensureBooted(udid: udid, log: log)
        } catch SimulatorBoot.Error.failed(_, let detail) {
            throw BridgeProvisionerError.simulatorRebootFailed(name: name, detail: detail)
        }
    }

    public enum RunnerRecheckOutcome: Sendable, Equatable {
        /// 1 問に閾値未満で答えた
        case healthy
        /// 測れなかった(404・接続拒否等 = 起動し直しの根拠にしない。**答えなかったは測れなかったではない** — 劣化として扱う)
        case unmeasured
        /// 起動し直し、直後の 1 問が閾値未満
        case restarted(afterSeconds: TimeInterval?)
        /// 起動し直したが新しいランナーでも遅い(1 行は restartRunner が出し済み。遅いだけなので使い続ける)
        case restartDidNotHelp
        /// 起動し直した直後でも 1 問にも答えなかった(1 行は restartRunner が出し済み)。レーンは使えない —— 呼び手が離脱させ、
        /// ワーカー復帰の門(`shouldReviveWorker`)が復帰を止める
        case unusable(waited: TimeInterval)
        /// 以前に起動し直しても直らなかったデバイスなので測らなかった
        case skipped
        case restartFailed(String)
    }

    /// run の最中に、**空いているレーン**の XCUITest ランナー(シミュレータ)を 1 問だけ測り、劣化していれば
    /// 同じポートで起動し直す。判定・手順は供給時の再利用と同じ(`RunnerAccessibilityHealth.probe` /
    /// `restartRunner`)。ポートが変わらないので呼び手は RunWorker を作り直さなくてよい。
    /// **起動し直すときだけ ProvisionLock を取る** —— 止めてから pid ファイルを書き直すまでの隙に、
    /// 同じ Mac の別の run の採番がこのポートを空きと読まないため。ready 待ちは供給と同じく
    /// ロックの外(ポート確保 = `claimed` の時点で解く)。健全なら 1 問だけでロックに触れない
    public func recheckRunner(name: String, udid: String, port: UInt16, injected: Bool,
                              log: @escaping @Sendable (String) -> Void) async
        -> (outcome: RunnerRecheckOutcome, probe: RunnerAccessibilityHealth.ProbeOutcome?) {
        // 直らなかったデバイスは測りもしない(劣化したデバイスの 1 問は約 3 秒 = 緑のたびに払うことになる)
        guard !RunnerRestartFutility.shared.contains(udid: udid) else { return (.skipped, nil) }
        let probe = injected ? nil : await RunnerAccessibilityHealth.probe(port: port, repoRoot: repoRoot)
        guard injected || RunnerAccessibilityHealth.isDegraded(probe) else {
            if case .answered = probe { return (.healthy, probe) }
            return (.unmeasured, probe)
        }
        // **他のセッションのランナーは起動し直さない**(呼び手は run 自身のレーンと MCP)。run が自分のレーンを
        // 測り直すときは、引き取った MCP の印があっても起動し直す(hasForeignLeaseUnlessOwnRun)
        if RunnerAccessibilityHealth.hasForeignLeaseUnlessOwnRun(key: udid, stateDir: fleetestStateDir) {
            log(RunnerAccessibilityHealth.keptBecauseLeasedNowMessage(name: name, port: port))
            return (.skipped, probe)
        }
        let sim: SimDeviceInfo
        let provisionLock: ProvisionLock
        do {
            guard let found = try SimulatorCatalog.devices().first(where: { $0.udid == udid }) else {
                RunnerRestartFutility.shared.mark(udid: udid)
                return (.restartFailed("the simulator \(udid) is no longer listed by simctl"), probe)
            }
            sim = found
            provisionLock = try ProvisionLock(stateDir: repoRoot.appendingPathComponent(".fleetest"))
        } catch {
            return (.restartFailed(error.localizedDescription), probe)
        }
        await provisionLock.acquire(onWait: { log("→ " + $0) })
        defer { provisionLock.release() }
        let claimBarrier = PortClaimBarrier(expected: 1)
        let earlyRelease = Task {
            await claimBarrier.waitAll()
            provisionLock.release()  // 冪等。defer と二重に呼ばれてよい
        }
        defer { earlyRelease.cancel() }
        let claim = ClaimOnce(barrier: claimBarrier)
        log(RunnerAccessibilityHealth.restartMessage(name: name, port: port, probe: probe, injected: injected))
        do {
            let result = try await restartRunner(name: name, sim: sim, port: port,
                                                 claimed: { await claim.fire() }, log: log,
                                                 lockHold: nil)
            await claim.fire()
            if result.helped {
                if case .answered(let seconds) = result.after { return (.restarted(afterSeconds: seconds), probe) }
                return (.restarted(afterSeconds: nil), probe)
            }
            if case .noAnswer(let waited) = result.after { return (.unusable(waited: waited), probe) }
            return (.restartDidNotHelp, probe)
        } catch {
            await claim.fire()
            // 起動し直しに失敗したデバイスを緑のたびに撃ち直さない(レーンは既存の事後プローブが見る)
            RunnerRestartFutility.shared.mark(udid: udid)
            return (.restartFailed(error.localizedDescription), probe)
        }
    }
}
