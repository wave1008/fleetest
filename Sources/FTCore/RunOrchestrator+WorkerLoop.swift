// RunOrchestrator+WorkerLoop.swift
// ワーカー1台の実行ループ(runWorker / runWorkerLoop)と、その出口の片付け(試験枠・録画 lease)

import Foundation
import Synchronization

extension RunOrchestrator {
    /// 裏の準備の完了待ちは2箇所: ここ = 離脱の return を含む全出口の安全網 / runWorkerLoop のループ直後 = 片付け・lease の解放より前(どちらも消さない)
    func runWorker(_ worker: RunWorker, queue: ScenarioQueue, revived: Bool) async -> WorkerExit {
        let pending = LockedValue<Task<String?, Never>?>(nil)
        let exit = await runWorkerLoop(worker, queue: queue, revived: revived, pending: pending)
        // 離脱の出口(通常の終わりはループの後で解いている)
        await releaseDisplayCarry(worker, restoresOrientation: true)
        // ここに残るのは離脱の return だけ(通常の終わりはループ直後で済む)。警告は出す(詰まりの発話を消さない。
        // 凍結の回復の再起動と重なった回は離脱の理由と無関係な警告になりうるが、黙るより害が小さい)
        if let task = Self.takePending(pending), let line = await task.value {
            continuation.yield(.workerLog(worker: worker.label, message: line))
        }
        return exit
    }

    /// `@RunInOrder` の持ち越しを解く(`ClassDisplayCarry.swift`)
    private func releaseDisplayCarry(_ worker: RunWorker, restoresOrientation: Bool) async {
        guard let lines = ScenarioHost.releaseDisplayCarry(
            deviceSession: deviceSessions.session(for: BroadcastPlan.laneKey(of: worker)),
            interrupted: await interruptRequested.isRequested()) else { return }
        for line in lines { continuation.yield(.workerLog(worker: worker.label, message: line)) }
        if restoresOrientation, let line = await restoreOrientationAtRunEnd?(worker) {
            continuation.yield(.workerLog(worker: worker.label, message: line))
        }
    }

    /// 裏の準備を取り出して空にする(取り出した側が待つ。空にし忘れると次のシナリオが撃ち直さずに古い準備を使う)
    private static func takePending(_ pending: LockedValue<Task<String?, Never>?>) -> Task<String?, Never>? {
        pending.withLock { (t: inout Task<String?, Never>?) -> Task<String?, Never>? in defer { t = nil }; return t }
    }

    /// 裏の準備を待って捨てる(次のシナリオの前に同期で撃ち直させる)。警告はレーンへ出す(上限切れの発話を消さない)
    private func discardPendingPreparation(_ pending: LockedValue<Task<String?, Never>?>, worker: RunWorker) async {
        guard let stale = Self.takePending(pending)
        else { return }
        if let line = await stale.value { continuation.yield(.workerLog(worker: worker.label, message: line)) }
    }

    private func runWorkerLoop(_ worker: RunWorker, queue: ScenarioQueue, revived: Bool,
                               pending: LockedValue<Task<String?, Never>?>) async -> WorkerExit {
        // 期限付き(ウェッジしたブリッジで 120s×N 待たないため。withDeadline 参照)。
        guard await withDeadline(seconds: 10, { try await worker.driver.status() }) != nil else {
            // inapp-boost は主ポートが in-app なので、アプリが居ないだけでもここへ来る。XCUITest ブリッジを1回確かめ、事実だけを理由に書く
            var xcuiProbe: BridgeProbeOutcome?
            if worker.connection.xcuiPort != nil {
                xcuiProbe = await probeBridgeOnce(worker)
                if let xcuiProbe { entryProbes.withLock { $0[worker.label] = xcuiProbe } }
            }
            await reportWorkerFailed(worker, RetiredBridgeCleanup.entryFailureMessage(xcuiProbe: xcuiProbe), cause: .noResponse)
            // 接続不能もデバイス使用不能の一種として復帰トライの対象にする(監視側の再起動待ち等)。
            // lease の扱いは superviseWorker が決める(離脱の lease は復帰を諦めるまで保つ)
            return .retired(failed: 0, worker: worker)
        }
        // コールドブート直後のシミュレータは最初の AX 問い合わせが極端に遅い
        // (kAXErrorIPCTimeout でランナーが落ちる)ため、snapshot で温める(リトライ1回)
        if await withDeadline(seconds: 15, { try await worker.driver.snapshot() }) == nil {
            _ = await withDeadline(seconds: 15, { try await worker.driver.snapshot() })
        }
        continuation.yield(.workerReady(worker: worker.label))

        let leaseKey = Self.leaseKey(worker)
        if let leaseKey {
            await runLeases.acquire(leaseKey)
        }
        // run 進捗のレーン鍵。**run-lease と同じ鍵体系を使う**が、lease が持てない接続
        // (--port 等 udid/serial の無い経路。この orchestrator では progressState 自体が
        // 未注入なので実質関係ない)でも記帳自体は続けられるよう label へ縮退する
        let progressLaneKey = leaseKey ?? worker.label
        renderingBook.withLock { $0.join(laneKey: progressLaneKey, platform: worker.platform, label: worker.label) }
        if let leaseKey { usedDeviceKeys.withLock { _ = $0.insert(leaseKey) } }
        // compile-ocr の待ちがあるなら、レーンを見せる最初の記帳から段階を "compiling" にする(running を一瞬挟まない)
        let waitsForOCRCompile = ScenarioHost.isOCRModelCompileWaitPending
        if waitsForOCRCompile {
            await progressState?.ocrCompileWaitBegan()
        }
        // **名前は logicalName**(実行プロファイルの devices[].name)—— label はポート込み("…-01(ios:8130)")なので
        // 使わない。タイルの名前とは限らない(Android のタイルは AVD 名)ので、タイルを引くのは key(ApiMonitorRunLog.swift)
        await progressState?.laneJoined(key: progressLaneKey,
                                        name: worker.logicalName ?? worker.label,
                                        platform: worker.platform)

        // 録画プロセスの起動に成功したときだけ RecordingLease を書く(record:false・adb/udid 不明・
        // プロセス spawn 失敗はいずれも false を返し、lease は書かれない)
        if await videoRecording?.start(worker) == true {
            await testingSlots.noteRecordingStarted()
            if let leaseKey {
                await recordingLeases.acquire(leaseKey)
            }
        }
        // **シナリオの印(run ボードの経過・残りの起点)より前で待つ**。ScenarioHost.run の中で待つと、
        // 何も動いていない間にレーンの経過と残りの秒読みが進む(シナリオの所要の実績は待ちの後から計っている)
        if waitsForOCRCompile {
            await ScenarioHost.awaitOCRModelCompileBeforeScenarios { message in
                continuation.yield(.workerLog(worker: worker.label, message: message))
            }
            await progressState?.ocrCompileWaitEnded()
        }

        var failed = 0
        // 連続失敗は前の run から引き継ぐ(LaneFailureStreakStore)。鍵が無い(論理名なし)・注入が無いときは 0 から
        let streakKey = Self.workerID(worker)
        // **起こし直したレーンは台帳を消して 0 から数え直す**: 離脱は「他のレーンが通る間にこのレーンが閾値回落ちた」証拠で、
        // ブリッジを作り直した後の状態には当たらない。持ち越すと閾値ちょうどで始まり、決定的な赤1本でまた離脱して復帰回数を焼く
        // (直っていなければ閾値回の赤で再び外れる。run をまたぐ持ち越しは台帳のまま)
        if revived, let s = laneStreakKey(streakKey) { LaneFailureStreakStore.clear(stateDir: s.dir, key: s.key) }
        var breaker = WorkerCircuitBreaker(
            threshold: WORKER_FAILURE_CIRCUIT_THRESHOLD,
            // 消去(try?)が黙って失敗しても読まない = 復帰したレーンは必ず 0 から
            carriedFailures: revived ? 0 : laneStreakKey(streakKey).map {
                LaneFailureStreakStore.load(stateDir: $0.dir, key: $0.key, scope: project.name) } ?? 0)
        // 実行前のブリッジ疎通確認(プレフライト)は不採用(ユーザー決定)。
        // 「取ってから判定」版は一過性の AX スパイクで9台一斉離脱、「取る前に2sで即断」版も
        // 負荷時の誤判定で品質が安定しなかった。ウェッジは失敗後の事後チェック
        // (bridgeUnreachable/deviceUnreachable/deviceFrozen → 振り直し)だけで拾う。
        // 中断要求後は新しいシナリオを配らない(既にキューから抜けた1件は最後まで走らせる ——
        // ここで打ち切ると in-flight の子プロセスと記録の整合が崩れる。子を止めるのは
        // registerChildProcess 経由の SIGTERM で、呼び出し側の責務)
        while await !interruptRequested.isRequested(), let item = await nextItem(worker, queue: queue) {
            if LaneLeaveInjection.isInjected(lane: worker.logicalName, environment: ProcessInfo.processInfo.environment) {
                _ = await queue.requeue(item)
                continuation.yield(.workerLog(worker: worker.label,
                    message: "🧪 \(LaneLeaveInjection.environmentKey): this lane leaves without running \(item.info.id) (handed back to the queue)"))
                break
            }
            // @RunInOrder のクラスが同じレーンで先に失敗していたら実行せずに赤(配り手から受け取る経路)
            if let reason = await queue.inOrderSkipReason(for: item, lane: ScenarioQueue.lane(of: worker)) {
                failed += recordNotRun([item], worker: worker, kind: .earlierTestFailed) { _ in reason }
                continue
            }
            let positionNotice = await queue.positionNotice(for: item)
            // 録画の区間・進捗の開始より前に置く(消すのに掛かった時間をシナリオに数えない)。
            // 何をしたかは**そのシナリオのログ**に残す(結果のイベントログに載る = 権限を拒否で閉じた等が残る)
            // 準備の完了 → 片付けの順を守る(片付けの SpringBoard の起こし直しが設定の書き直しの後に来る)
            // 別のクラス・バリアントへ移るなら持ち越しを解いてから準備する(向きの戻しは準備の中で撃つので、裏で先に済んだ分は捨てる)
            let carryLines = ScenarioHost.releaseDisplayCarry(
                deviceSession: deviceSessions.session(for: BroadcastPlan.laneKey(of: worker)),
                unlessKey: ClassCarryRequest.key(info: item.info, variant: item.variant))
            if carryLines != nil { await discardPendingPreparation(pending, worker: worker) }
            let prepared = Self.takePending(pending)
            let prepareNotice: String? = if let prepared { await prepared.value } else { await prepareBeforeScenario?(worker) ?? nil }
            let residualAlertNotice = await clearResidualSystemAlert?(worker)
            // **録画が撮れていることを確かめてから始める**(止まっていれば撮り直して開始を確かめる・駄目なら静止画方式へ)。
            // 静止画方式(物理 iPhone・動画を起動/撮り直しできなかったデバイス)は子が操作の直後に撮る置き場を返す。動画なら nil
            let stillFramesDir = await videoRecording?.prepareScenario(workerLabel: worker.label)
            // 動画のシナリオ毎クリップ切り出し用の壁時計区間通知(録画無効時は no-op)。
            // ワーカーの録画プロセス自体は起動しっぱなしで、ここでは区間だけ記録する
            await videoRecording?.scenarioStarted(
                workerLabel: worker.label, unit: item.unitKey, at: Date())
            await progressState?.scenarioStarted(laneKey: progressLaneKey, scenario: item.info.id,
                                                 variant: item.variant, at: Date())
            let slowestStep = SlowestStepSnapshot()
            let observedScreenStates = LockedValue<Set<DeviceScreenState>>([])
            let failedStepKinds = LockedValue<[String?]>([])
            let appBridgeSilent = LockedValue(false)
            // **終了イベントは境目の表示の確認まで保留する**(確認が凍結を確定したら合否を失敗へ直して流す = Test Explorer などの
            // 読み手が「合格」を見たまま残らない。NDJSON は scenarioFinished を取り消す口を持たない)。確認を注入していなければ保留しない。
            // 保留の分だけ読み手の受け取り時刻が遅れるので、送った時刻は flowStartedAt / flowEndedAt で別に運ぶ(所要の集計が確認・回復の時間を含まない)
            let holdsFinish = checkLaneDisplay != nil || detachesRendering.withLock { $0 }
            let heldFinish = LockedValue<(event: RunEvent, at: Date)?>(nil)
            let outcome = await ScenarioRunner.runOne(
                project: project, item: item, worker: worker,
                deviceSession: deviceSessions.session(for: BroadcastPlan.laneKey(of: worker)),
                workspaceRoot: workspaceRoot,
                settings: settings, reportDir: reportDir,
                debug: debug,
                recorder: recorder, installHandler: installHandler,
                appName: appTargets[worker.platform]?.appName,
                appBundleID: appBundleIDs[worker.platform],
                appPath: appTargets[worker.platform]?
                    .packagePath(physical: worker.connection.physical),
                hostNotices: (carryLines ?? []) + [prepareNotice, residualAlertNotice, positionNotice].compactMap { $0 },
                registerChildProcess: registerChildProcess,
                humanOperationsStateDir: humanOperationsStateDir,
                onActions: { [weak self] actions in
                    guard let self else { return }
                    Task { await self.progressState?.addActions(actions) }
                },
                onEventLogStarted: { [weak self] url in
                    guard let self else { return }
                    let laneKey = progressLaneKey
                    Task { await self.progressState?.setLaneEventLog(laneKey: laneKey, path: url.path) }
                },
                stillFramesDir: stillFramesDir,
                holdsOrientationBetweenOrderedTests: true,
                onEvent: { [continuation, fmCounter = self.fmUnavailable] event in
                    // **FM 全滅のまま走ったシナリオを数える**(合否は変えない。summary の
                    // fmUnavailableScenarios。ここで数えるのは、実行結果に FM の可否が
                    // 現れないため —— 失敗は各呼び出し箇所が握って素通りさせる契約)
                    if case .flowFinished(_, _, _, _, let fm, _, _, _, _) = event,
                       RunSummary.fmUnavailable(fm) {
                        Task { await fmCounter.increment() }
                    }
                    if case .step(_, _, let result) = event, let ms = result.timing?.snapshotMs {
                        slowestStep.note(ms)
                    }
                    if case .step(_, _, let result) = event, !result.synthetic, case .failed = result.status {
                        failedStepKinds.withLock { $0.append(result.failureKind) }
                        if result.notes?.contains(StepNote.appAliveInAppBridgeSilent.rawValue) == true { appBridgeSilent.withLock { $0 = true } }
                    }
                    if case .step(_, _, let result) = event {
                        let states = Set((result.notes ?? []).compactMap(RunDeviceState.init(note:)))
                        let screenStates = states.compactMap(\.screenState)
                        if !screenStates.isEmpty { observedScreenStates.withLock { $0.formUnion(screenStates) } }
                        if !states.isEmpty {
                            let laneKey = progressLaneKey
                            Task {
                                for state in states { await self.progressState?.deviceStateObserved(deviceKey: laneKey, state: state) }
                            }
                        }
                    }
                    if case .flowFinished = event { self.stall.progress() }
                    if case .flowStarted(let worker, let flowURL, _, _, _) = event {
                        continuation.yield(.flowStartedAt(worker: worker, flowURL: flowURL, at: Date()))
                    }
                    if case .flowFinished(let worker, let flowURL, _, _, _, _, let declaredNotApplicable, _, _) = event {
                        let at = Date()
                        // 対象外の終了も保留する: 回し直す・実行しなかった赤にするかは終わってから決まる(DR-214)
                        if holdsFinish || declaredNotApplicable != nil {
                            heldFinish.withLock { $0 = (event, at) }
                            return
                        }
                        continuation.yield(.flowEndedAt(worker: worker, flowURL: flowURL, at: at))
                    }
                    continuation.yield(event)
                })
            // 次のシナリオの準備を `checkLaneDisplay` と並走で始める(凍結の明示 = 次を配らない・中断中・このレーンに残りが無いときは始めない)。
            // 回復の再起動と重なりうるので、準備の側に上限を持たせる(`IOSSoftwareKeyboard.writeTimeoutSeconds`)
            if outcome != .frozen, let prepare = prepareBeforeScenario,
               await !interruptRequested.isRequested(), await !stoppedByUser(),
               await queue.hasItems(lane: ScenarioQueue.lane(of: worker)) {
                pending.withLock { $0 = Task { await prepare(worker) } }
            }
            // 表示条件がアプリへ届かなかった iOS Simulator は、次のシナリオの前に SpringBoard を起こし直す(`clearResidualSystemAlert` の口が取り出す)。
            // 実機は回復しない(失敗のまま)。失敗したシナリオは振り直さない
            if Self.requeuesForDisplayNotApplied(platform: worker.platform, physical: worker.connection.physical,
                                                 failedStepKinds: failedStepKinds.withLock { $0 }) {
                DisplayRecoveryRequests.shared.request(label: worker.label)
            }
            // 録画の区間の終わりは**確認の前**の時刻(確認・回復の時間をシナリオの区間に入れない)。合否は確認の後に決める ——
            // 凍結が確定した成功は録画にとっても失敗(recordFailuresOnly で問題の区間を残すため)
            let scenarioEndedAt = Date()
            // **表示が止まっていないかを境目で確かめる**(DisplayFreezeWatch)。確定したら合否を問わず .frozen と同じ扱い ——
            // 直前のシナリオの画像判定(分類器・findImage・可視性検証)は止まった絵で下されているので、結果を捨てて振り直す。
            // .frozen(子の明示の信号)の後・中断中は確かめない(どちらも次のシナリオを配らない)。**対象外(notApplicable)の後も
            // 確かめない** —— 画面を見ていないので捨てる結果が無く、上限で書き換える成功の記録も無い(次の境目が確かめる)
            var displayFreeze: (detail: String, recovery: WorkerRecoveryKind?)?
            if outcome != .frozen, outcome != .notApplicable, let checkLaneDisplay,
               await !stoppedByUser() {
                switch await checkLaneDisplay(
                    worker, Self.restoreAppID(fromProfile: appBundleIDs[worker.platform],
                                              scenarioID: item.info.id), { [continuation] message in
                        continuation.yield(.workerLog(worker: worker.label, message: message))
                    }) {
                case .frozen(let detail, let recovery): displayFreeze = (detail, recovery)
                case .nudged: await discardPendingPreparation(pending, worker: worker)  // home と SUT の戻しの後に撃ち直す
                case .healthy, .notChecked: break
                }
            }
            // **描画の状態(白紙・文字消え)を報告したレーンの切り離し**。凍結が確定した回は凍結が先(同じレーンを二重に離脱させない)。
            // 緑で終わった回も、画素で確かめられていない検証を含むので凍結と同じく結果を捨てる(invalidatesPassedRecord)
            // **緑と素の赤だけ**(一過性の故障・ブリッジ不達は下の仕分けと事後プローブが先)・中断中は撃たない・ブリッジが答えないデバイスは消失の経路へ回す
            var renderingDetach: DeviceScreenState?
            if displayFreeze == nil, outcome == .passed || outcome == .failed, detachesRendering.withLock({ $0 }),
               let state = Self.reportedScreenState(observedScreenStates.withLock { $0 }),
               await !stoppedByUser(),
               await withDeadline(seconds: 10, { try await worker.driver.status() }) != nil {
                switch renderingBook.withLock({ $0.decide(laneKey: progressLaneKey, platform: worker.platform,
                                                           scenarioID: item.info.id, state: state) }) {
                case .detach:
                    renderingDetach = state
                case .keepNoOtherLane:
                    let message = "the screen was reported as \(state.rawValue), but no other \(worker.platform) lane is running —"
                        + " keeping the lane (a lane is detached only when another one can take its scenarios)"
                    continuation.yield(.workerLog(worker: worker.label, message: "⚠️ \(message)"))
                    await anomalies.add(WorkerAnomalyRecord(
                        kind: "renderingHeld", worker: Self.workerID(worker), label: worker.label,
                        scenarioID: item.info.id, reason: message, cause: .rendering))
                case .keepReportedByOtherLane(let lane):
                    let message = "the screen was reported as \(state.rawValue) on \(lane) as well for this scenario —"
                        + " keeping the lane and the result"
                    continuation.yield(.workerLog(worker: worker.label, message: "⚠️ \(message)"))
                    await anomalies.add(WorkerAnomalyRecord(
                        kind: "renderingHeld", worker: Self.workerID(worker), label: worker.label,
                        scenarioID: item.info.id, reason: message, cause: .rendering))
                }
            }
            // 対象外の行き先(DR-214)。凍結・描画崩壊が確定した回は結果を捨てる側が先(対象外では起きない形だが順序を固定する)
            var notApplicableFollowUp: (verdict: NotApplicableHandoff.Verdict, declared: String, viaParent: Bool)?
            if outcome == .notApplicable, displayFreeze == nil, renderingDetach == nil,
               let held = heldFinish.withLock({ $0 }),
               case .flowFinished(_, _, _, _, _, _, let declared?, _, _) = held.event {
                let resolved = await resolveNotApplicable(item, worker: worker, queue: queue, declared: declared)
                if let note = declaredMatchNote(item: item, worker: worker, declared: declared) {
                    continuation.yield(.workerLog(worker: worker.label, message: note))
                }
                if resolved.verdict != .skipped {
                    notApplicableFollowUp = (resolved.verdict, declared, resolved.viaParent)
                }
            }
            // 保留した終了イベントを流す(凍結が確定したら失敗として。振り直しの requeued はこの後に続く = 凍結の失敗と同じ並び)
            if let held = heldFinish.withLock({ $0 }),
               case .flowFinished(let heldWorker, let heldURL, let heldPassed, let heldReport, _, _, _, _, _) = held.event {
                continuation.yield(.flowEndedAt(worker: heldWorker, flowURL: heldURL, at: held.at))
                let discardReason = displayFreeze.map { "a frozen display (\($0.detail))" }
                    ?? renderingDetach.map { "a \($0.rawValue) screen" }
                if let discardReason {
                    continuation.yield(Self.failedFinish(held.event, discardReason: discardReason))
                    // レポートは子が緑のまま書き終えている。親だけが捨てたことを知っている
                    if heldPassed, let heldReport { ScenarioReportNotice.addDiscarded(reason: discardReason, to: heldReport) }
                } else if let followUp = notApplicableFollowUp,
                          case .flowFinished(let w, let u, _, let report, let fm, let crash, _, _, let stubUsage) = held.event {
                    continuation.yield(.flowFinished(
                        worker: w, flowURL: u, passed: false, reportURL: report, fm: fm, appCrash: crash,
                        notApplicableReason: nil,
                        resultDiscardedReason: NotApplicableHandoff.discardedReason(
                            declared: followUp.declared, device: worker.label, handedOn: followUp.verdict == .handOn),
                        stubUsage: stubUsage))
                } else {
                    continuation.yield(held.event)
                }
            }
            await videoRecording?.scenarioFinished(
                workerLabel: worker.label, at: scenarioEndedAt,
                passed: displayFreeze == nil && renderingDetach == nil && (outcome == .passed || outcome == .notApplicable))
            if let displayFreeze {
                if let recovery = displayFreeze.recovery {
                    await anomalies.add(WorkerAnomalyRecord(
                        kind: "recovered", worker: Self.workerID(worker), label: worker.label,
                        scenarioID: item.info.id, reason: "recovered a frozen display: \(displayFreeze.detail)",
                        cause: .frozen, recovery: recovery))
                }
                return await retireUnusable(item, worker: worker, queue: queue,
                                            reason: "a frozen display (\(displayFreeze.detail))", cause: .frozen,
                                            failed: failed, progressLaneKey: progressLaneKey, leaseKey: leaseKey,
                                            invalidatesPassedRecord: outcome == .passed)
            }
            if let state = renderingDetach {
                renderingPending.withLock { $0[progressLaneKey] = state }
                return await retireUnusable(item, worker: worker, queue: queue,
                                            reason: "a \(state.rawValue) screen", cause: .rendering,
                                            failed: failed, progressLaneKey: progressLaneKey, leaseKey: leaseKey,
                                            invalidatesPassedRecord: outcome == .passed)
            }
            if outcome == .passed || outcome == .notApplicable {
                if outcome == .notApplicable, notApplicableFollowUp == nil { await runSkipped.increment() }
                breaker.recordPass()
                if let s = laneStreakKey(streakKey) { LaneFailureStreakStore.clear(stateDir: s.dir, key: s.key) }
                if outcome == .passed { _ = await witnessOutcome(unit: item.unitKey, worker: streakKey, passed: true) }
                await runPasses.increment(worker.platform)
                if let followUp = notApplicableFollowUp {
                    failed += await applyNotApplicableFollowUp(
                        followUp, item: item, worker: worker, progressLaneKey: progressLaneKey)
                } else {
                    await progressState?.scenarioFinished(laneKey: progressLaneKey, passed: true)
                }
                // **レーンが空いている今だけ測り直す**(次の 1 件をまだ取っていない)。
                // 失敗の経路は除く —— 離脱すれば revive が供給を通り、そこで同じ 1 問が測る。
                // 中断中・残りが無いときは撃たない(起動し直しは数十秒かかり、次の run の再利用が測る)
                if let recheckRunner, await !interruptRequested.isRequested(), await queue.hasItems(lane: ScenarioQueue.lane(of: worker)) {
                    let verdict = await recheckRunner(worker, slowestStep.value) { [continuation] message in
                        continuation.yield(.workerLog(worker: worker.label, message: message))
                    }
                    switch verdict {
                    case .restarted:
                        // 裏の準備は起動し直しより前に終わっているかもしれないので捨て、次のシナリオの前に同期で撃ち直す
                        await discardPendingPreparation(pending, worker: worker)
                        await anomalies.add(WorkerAnomalyRecord(
                            kind: "recovered", worker: Self.workerID(worker), label: worker.label,
                            reason: "restarted the xcuitest bridge after a mid-run degradation",
                            recovery: .runnerRestart))
                    case .unchanged:
                        break
                    case .unusable(let reason):
                        // 直前のシナリオは緑で記録済み(振り直さない)。このレーンだけ離脱する
                        await reportWorkerFailed(worker, "dropped out because of \(reason)", cause: .noResponse)
                        await progressState?.laneLeft(key: progressLaneKey)
                        renderingBook.withLock { $0.leave(laneKey: progressLaneKey) }
                        await stopRecording(worker, leaseKey: leaseKey)
                        return .retired(failed: failed, worker: worker)
                    }
                }
                continue
            }
            // **デバイス基盤の一過性エラー**(kAXErrorAPIDisabled 等。全 OS)は結果を捨てて振り直す。
            // **ワーカーは離脱させない** —— 個体は健全で、ブリッジを作り直しても同じ確率で踏む
            // (実測でも再実行で必ず消えた)。連続失敗の数にも入れない = サーキットブレーカを
            // 環境ノイズで作動させない。
            // **ドライバ不達(driverUnreachable)はここでは判定しない** —— デバイスが消えた/凍った形も
            // 同じ failureKind で来る(実測: エミュレータの qemu を kill すると driver-unreachable →
            // 消失)ので、下の事後プローブ(消失・凍結)を先に通してからでないと、**死んだレーンを
            // 離脱させずに振り直し続ける**ことになる
            // **表示条件がアプリへ届かなかった iOS Simulator**(外観が届かない件 = docs/verification/resolved.md)は結果を捨てて1回だけ振り直す。端末の設定は読み返しで合い、
            // アプリは別の値を報告した = 観測で確定した端末の不調で、テスト対象の情報が無い。回復(SpringBoard の起こし直し)は
            // このレーンの次のシナリオの前に走る(上の DisplayRecoveryRequests)ので、レーンは離脱させない。
            // 同じレーンへ戻っても回復の後に走る。上限の回は失敗を残す(回復できない台で振り直し続けない)
            if outcome == .failed, Self.requeuesForDisplayNotApplied(
                platform: worker.platform, physical: worker.connection.physical,
                failedStepKinds: failedStepKinds.withLock { $0 }) {
                let requeued = await discardAndRequeue(item, worker: worker, queue: queue,
                                                       reason: "display settings that did not reach the app",
                                                       cause: .displayNotApplied)
                if requeued {
                    await progressState?.laneIdled(laneKey: progressLaneKey)
                } else {
                    await progressState?.scenarioFinished(laneKey: progressLaneKey, passed: false)
                    failed += await failureCount(item, worker: worker, queue: queue)
                }
                continue
            }
            if outcome == .environmentFault {
                let requeued = await discardAndRequeue(item, worker: worker, queue: queue,
                                                       reason: "a transient accessibility fault",
                                                       cause: .accessibilityFault)
                if requeued {
                    await progressState?.laneIdled(laneKey: progressLaneKey)
                } else {
                    await progressState?.scenarioFinished(laneKey: progressLaneKey, passed: false)
                }
                if !requeued { failed += await failureCount(item, worker: worker, queue: queue) }
                continue
            }
            // デバイスが使用不能なら結果取り消し+別デバイス再実行+ワーカー離脱。
            // .frozen(スクショ由来の明示シグナル)は即。.failed は事後プローブで確認:
            // まず消失(adb offline/未検出。安価な adb devices 1回)、次に画面凍結(screencap プローブ)。
            // iOS はブリッジ /status の生存確認(ブリッジのウェッジ=シナリオ途中から全ステップが
            // 接続エラーになる実害があり、Android のプローブでは拾えない)。
            var unusableReason: String? = outcome == .frozen ? "a frozen screen" : nil
            // unusableReason と**同時に**決める(型から。文言の後解析はしない)
            var unusableCause: WorkerAnomalyCause? = outcome == .frozen ? .frozen : nil
            if unusableReason == nil, outcome == .failed || outcome == .driverUnreachable || outcome == .appCrashed
                || outcome == .appInBackground,
               worker.platform == "android",
               let serial = worker.connection.serial {
                if await deviceUnreachable(serial) {
                    // 消失判定(adb devices)は実機でも有効。USB 抜け・WiFi 断の検知に使える。
                    // **エミュレータなら自分のログを名指しする** —— qemu 自身が FATAL 終了した
                    // ときの理由(Vulkan 等)はこのログの末尾にしか出ず、案内が無いと
                    // DiagnosticReports 側を掘る遠回りになる(受け手報告)
                    unusableReason = "the device disappeared (offline/not found)"
                        + (worker.connection.physical ? ""
                           : EmulatorLog.dropoutHint(deviceName: worker.connection.deviceName))
                    unusableCause = .deviceGone
                } else if !worker.connection.physical, await deviceFrozen(serial) {
                    // 凍結判定はエミュレータ限定(閾値が解像度依存。ProfileWorkerFactory の
                    // excludeOrRepairBlankScreenWorkers と同じ理由)
                    unusableReason = "a frozen screen"
                    unusableCause = .frozen
                }
            }
            // **iOS はドライバ不達(driverUnreachable)も .failed と同じ経路を通す**
            // (下の requeuesWithoutRetiring は iOS をプローブの後でしか通さない。ここを .failed
            // だけに限ると、driverUnreachable を名乗った失敗だけブリッジ生存プローブを飛ばして
            // しまい、iOS の既存挙動 —— 起動し直し→復活→再キュー —— が起きなくなる)
            if unusableReason == nil, outcome == .failed || outcome == .driverUnreachable,
               worker.platform == "ios",
               let verdict = await bridgeUnreachable(worker) {
                switch verdict {
                case .identityMismatch(let mismatch):
                    unusableReason = "a bridge that now belongs to another device (\(mismatch))"
                    unusableCause = .bridgeTakenOver
                case .unreachable(let detail):
                    unusableReason = ScenarioRunner.unreachableReason(
                        detail.map { "an unreachable bridge (\($0))" } ?? "an unreachable bridge",
                        appBridgeSilent: appBridgeSilent.withLock { $0 })
                    unusableCause = .bridgeUnreachable
                }
            }
            // **Android のドライバ不達で、デバイスは生きている**(消失でも凍結でもない)= ブリッジだけが
            // 一過性に切れた形(adb kill-server・ブリッジの force-stop・adb: device offline・実機の
            // 再起動で実測)。Android のブリッジは次の要求で黙って張り直されるので事後プローブでは
            // 健全に見え、落ちたシナリオが赤のまま残っていた。**ここまで来た = デバイスは生きている**ので、
            // 結果を捨てて振り直し、ワーカーは残す。**iOS もここへ入る** —— 上の
            // bridgeUnreachable がブリッジの生存を確かめた後なので「デバイスは生きている」が成り立つ
            // (死んでいれば unusableReason が入り、離脱→起動し直し→再キューの既存経路へ行く)
            // **ただし連続失敗はブレーカに数える** —— 数えないと、ブリッジを二度と張り直せないデバイス
            // (adb には見えていて凍結もしていない形)が離脱もせずに残り、後続のシナリオの
            // 再キュー枠(1本につき1回)を1つずつ焼き潰す。ここで `.trip` したら振り直さずに
            // 下の離脱経路へ落とす(`environmentFault` は数えないまま = あちらはデバイスではなく
            // 環境ノイズという実測に基づく既存の判断)
            if unusableReason == nil, outcome == .driverUnreachable,
               ScenarioRunner.requeuesWithoutRetiring(outcome: outcome) {
                let verdict = breaker.recordFailure(runPasses: await runPasses.snapshot(worker.platform))
                await persistStreak(breaker, key: streakKey)
                switch ScenarioRunner.unreachableLaneAction(verdict: verdict) {
                case .retire(let reason):
                    unusableReason = reason
                    unusableCause = .consecutiveFailures
                case .requeue:
                    let requeued = await discardAndRequeue(item, worker: worker, queue: queue,
                                                           reason: ScenarioRunner.unreachableReason(
                                                               "an unreachable bridge", appBridgeSilent: appBridgeSilent.withLock { $0 }),
                                                           avoidingThisLane: true,
                                                           cause: .bridgeUnreachable)
                    if requeued {
                        await progressState?.laneIdled(laneKey: progressLaneKey)
                    } else {
                        await progressState?.scenarioFinished(laneKey: progressLaneKey, passed: false)
                    }
                    if !requeued { failed += await failureCount(item, worker: worker, queue: queue) }
                    continue
                }
            }
            // サーキットブレーカ: 凍結/消失に当てはまらなくても連続失敗が閾値に達し、その間に別の
            // レーンが通っていれば不調ワーカーとして離脱。誰も通っていなければ残す(全レーンが同時に
            // 落ちている = デバイスではなく run の問題。離脱させると revive を使い切って残りが未実行で赤になる)
            // 最後に通ってから別のデバイスでも落ちたシナリオ(どこでも落ちる赤)は、このレーンの不調の証拠に数えない
            // デバイスに触れずに落ちたと確定できる失敗だけのシナリオも数えない(WorkerCircuitBreaker.countsAsLaneFailure)
            if unusableReason == nil,
               WorkerCircuitBreaker.countsAsLaneFailure(failedStepKinds: failedStepKinds.withLock { $0 }),
               await witnessOutcome(unit: item.unitKey, worker: streakKey, passed: false) {
                let verdict = breaker.recordFailure(runPasses: await runPasses.snapshot(worker.platform))
                await persistStreak(breaker, key: streakKey)
                switch verdict {
                case .keep:
                    break
                case .trip(let consecutive):
                    // 数えているのはこのレーンで赤になったシナリオの数(別のシナリオの赤も数える)。端末の故障とは言わない
                    unusableReason = "\(consecutive) consecutive scenario failures on this lane"
                        + Self.carriedNote(breaker.carriedFailures)
                    unusableCause = .consecutiveFailures
                case .held(let consecutive, let announce):
                    if announce {
                        let message = "\(consecutive) consecutive scenario failures on this lane"
                            + Self.carriedNote(breaker.carriedFailures)
                            + " while no other lane"
                            + " has passed since the streak began — keeping the lane (a lane is retired"
                            + " for consecutive failures only when another lane passed meanwhile)"
                        continuation.yield(.workerLog(worker: worker.label, message: "⚠️ \(message)"))
                        await anomalies.add(WorkerAnomalyRecord(
                            kind: "circuitHeld", worker: Self.workerID(worker), label: worker.label,
                            scenarioID: item.info.id, reason: message, cause: .consecutiveFailures))
                    }
                }
            }
            if let reason = unusableReason {
                return await retireUnusable(item, worker: worker, queue: queue, reason: reason, cause: unusableCause,
                                            failed: failed, progressLaneKey: progressLaneKey, leaseKey: leaseKey,
                                            keepsFailedResult: ScenarioRunner.keepsFailedResultOnRetire(
                                                outcome: outcome, cause: unusableCause))
            }
            await progressState?.scenarioFinished(laneKey: progressLaneKey, passed: false)
            failed += await failureCount(item, worker: worker, queue: queue)
        }
        // 片付け・lease の解放より前に裏の準備を待つ(手放した台へ simctl を撃たない。離脱の return は runWorker が待つ)
        if let task = Self.takePending(pending) {
            if let line = await task.value { continuation.yield(.workerLog(worker: worker.label, message: line)) }
        }
        // もうシナリオを取らないので、切り離しの判定で「引き取れるレーン」に数えない(片付けの間も含めて)
        renderingBook.withLock { $0.leave(laneKey: progressLaneKey) }
        // 持ち越した向きの戻しは下で撃つので、その前に解く
        await releaseDisplayCarry(worker, restoresOrientation: false)
        // 向きを戻せなかった台は、次のシナリオの前の復元が走らない最後のシナリオの後にここで戻す。
        // **利用者の中断でも撃つ**(省くと、横向きの途中で止めた Android の台が横向きの固定のまま残り、次の run がそれを最初の値として控える。
        // 画面を戻すだけの操作で、1台ぶんは既存のドライバの上限の中)
        if let line = await restoreOrientationAtRunEnd?(worker) {
            continuation.yield(.workerLog(worker: worker.label, message: line))
        }
        // キューを掃き切ったデバイスだけが片付ける(離脱は上で return 済み・中断中は新しい子を起こさない。
        // 遅延参加の中止では片付ける = 利用者が止めたのではない)
        if await !stoppedByUser() {
            let outcomes = await ScenarioHost.runDeviceTearDowns(
                project: project, connection: worker.connection, workspaceRoot: workspaceRoot,
                deviceSession: deviceSessions.session(for: BroadcastPlan.laneKey(of: worker)),
                settings: settings, reportDir: reportDir.path, dryRun: false,
                appPath: appTargets[worker.platform]?.packagePath(physical: worker.connection.physical),
                appName: appTargets[worker.platform]?.appName,
                appBundleID: appBundleIDs[worker.platform],
                registerChildProcess: registerChildProcess)
            for outcome in outcomes {
                continuation.yield(.workerLog(worker: worker.label, message: ScenarioHost.describe(outcome)))
            }
        }
        if let leaseKey { await runLeases.release(leaseKey) }
        // 切り出し(stopRecording)より前に閉じる —— 最後のワーカーの切り出しこそが待ち時間の本体
        await closeTestingSlot()
        await stopRecording(worker, leaseKey: leaseKey)
        return .completed(failed)
    }

    func closeTestingSlot() async {
        if await testingSlots.close() {
            continuation.yield(.recordingFinalizing)
        }
    }

    /// run-lease / 録画 lease のキー(iOS = シミュレータ UDID / Android = adb serial)
    static func leaseKey(_ worker: RunWorker) -> String? {
        worker.connection.serial ?? worker.connection.udid
    }

    /// RecordingLease の削除は停止指示と同時に行う。lease 削除後に videoRecording?.stop で実際の停止へ進む
    /// (クリップの切り出しは全ワーカーの終了後に videoRecording?.finish がまとめて行う)
    func stopRecording(_ worker: RunWorker, leaseKey: String?) async {
        if let leaseKey {
            await recordingLeases.release(leaseKey)
        }
        await videoRecording?.stop(worker)
    }
}
