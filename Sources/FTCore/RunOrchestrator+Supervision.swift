// RunOrchestrator+Supervision.swift
// ワーカーの見張りと item の行き先(対象外の受け渡し・捨てて再キュー・使えない台の退役)

import Foundation
import Synchronization

extension RunOrchestrator {
    /// 対象外で終わった item の行き先(DR-214)。判定は `NotApplicableHandoff.decide`(機械の中は `ScenarioQueue`・機械をまたぐ run は親が同じ関数)。
    /// 機械の中に回し直す先が無く、キューが親の配り手につながっていれば親へ聞く(`viaParent` = 親が他のマシンの台へ回す)。
    /// **デバイスに束ねたクラスと `@RunOnSingleMachine` は機械の外へ出さない**(`placement != nil`)
    func resolveNotApplicable(_ item: ScenarioRunItem, worker: RunWorker, queue: ScenarioQueue,
                                      declared: String) async -> (verdict: NotApplicableHandoff.Verdict, viaParent: Bool) {
        let lane = ScenarioQueue.lane(of: worker)
        let local = await queue.noteNotApplicable(item, lane: lane, reason: declared)
        guard local != .handOn, item.info.placement == nil, let target = await queue.pullTarget() else { return (local, false) }
        let verdict = await target.source.declareNotApplicable(
            platform: target.platform, lane: lane, unit: item.unitKey,
            departedUntried: await queue.hasDepartedUntried(item), kinds: await queue.triedKinds(item))
        return (verdict, verdict == .handOn)
    }

    /// 対象外の結果を確定させずに片付ける: 記録を捨て、回し直す(`.handOn`)か実行しなかった赤にする(`.notRun`)。戻り値 = 失敗に数える本数
    func applyNotApplicableFollowUp(
        _ followUp: (verdict: NotApplicableHandoff.Verdict, declared: String, viaParent: Bool),
        item: ScenarioRunItem, worker: RunWorker, progressLaneKey: String) async -> Int {
        recorder?.discardLast(unit: item.unitKey, worker: ScenarioRunner.recordingWorker(worker))
        switch followUp.verdict {
        case .handOn:
            let note = NotApplicableHandoff.discardedReason(declared: followUp.declared, device: worker.label, handedOn: true)
            await retries.addRequeued("\(item.info.id): \(note)")
            continuation.yield(.workerLog(worker: worker.label, message: "\(item.info.id): \(note)"))
            if followUp.viaParent {
                handedOut.withLock { $0 -= 1 }
                await progressState?.handedBack(laneKey: progressLaneKey)
            } else {
                await progressState?.laneIdled(laneKey: progressLaneKey)
            }
            return 0
        case .notRun, .skipped:
            await progressState?.scenarioFinished(laneKey: progressLaneKey, passed: false)
            return recordNotRun([item], worker: worker) { _ in NotApplicableHandoff.notRunReason(declared: followUp.declared) }
        }
    }

    /// 使用不能デバイス(画面凍結・実行中の消失)のシナリオを結果取り消し+別デバイス再キュー。
    /// requeue できたら true、上限到達で false。reason は表示・記録用の理由(例:「画面凍結」)。
    /// discardRecord=false は「シナリオ未実行のまま振り直す」プレフライト用(まだ記録が無いので
    /// discardLast を呼ばない)。post-failure は true(失敗した記録を取り消す)。
    /// **上限到達では何も書かない** —— 失敗した記録(failedSteps / errorLogs / timeline)がそのまま
    /// 一次情報として残り、呼び手が failed に数える。合成の skipped 記録で置き換えない
    /// (置き換えると最後の失敗の証拠が消え、durationMs:0 の埋め合わせだけが残る)
    func discardAndRequeue(_ item: ScenarioRunItem, worker: RunWorker,
                                   queue: ScenarioQueue, reason: String,
                                   discardRecord: Bool = true,
                                   avoidingThisLane: Bool = false,
                                   cause: WorkerAnomalyCause?) async -> Bool {
        if let attempt = await Self.requeueDiscardingRecord(
            item, queue: queue, recorder: recorder,
            worker: ScenarioRunner.recordingWorker(worker), discardRecord: discardRecord,
            avoiding: avoidingThisLane ? worker.logicalName : nil) {
            await retries.addRequeued("\(item.info.id): \(reason) (requeued from \(worker.label), \(attempt)/\(MAX_FREEZE_RETRIES))")
            await anomalies.add(WorkerAnomalyRecord(
                kind: "requeued", worker: Self.workerID(worker), label: worker.label,
                scenarioID: item.info.id,
                reason: "\(reason) (attempt \(attempt)/\(MAX_FREEZE_RETRIES))", cause: cause))
            continuation.yield(.flowRequeued(worker: worker.label, flowURL: item.url,
                                             reason: reason, attempt: attempt,
                                             limit: MAX_FREEZE_RETRIES))
            return true
        }
        let message = "\(reason); retry limit reached (\(MAX_FREEZE_RETRIES)), the failed result stands"
        await retries.addLimitReached("\(item.info.id): \(message) (\(worker.label))")
        await anomalies.add(WorkerAnomalyRecord(
            kind: "retryLimit", worker: Self.workerID(worker), label: worker.label,
            scenarioID: item.info.id, reason: message, cause: cause))
        // flowSkipped は出さない —— runOne が flowStarted〜flowFinished(passed:false) を既に流して
        // おり、重ねると NDJSON 側(ApiRunCommand)が同じシナリオの scenarioStarted/Finished を
        // もう1組合成する
        continuation.yield(.workerLog(worker: worker.label,
                                      message: "⛔ \(item.info.id): \(message)"))
        return false
    }

    /// requeue の可否を先に決め、**成立したときだけ**直前の記録を消す(戻り値は何回目の再実行か。
    /// 上限なら nil で記録は触らない)。順序を逆にすると、上限到達の回で失敗記録を消した後に
    /// 戻せなくなる。worker は記録の `worker` と同じ文字列(`ScenarioRunner.recordingWorker`)——
    /// broadcast では同じ ID を別のデバイスが同時に書いているので名指しで消す
    static func requeueDiscardingRecord(_ item: ScenarioRunItem, queue: ScenarioQueue,
                                        recorder: RunRecorder?, worker: String?,
                                        discardRecord: Bool, avoiding lane: String? = nil) async -> Int? {
        guard let attempt = await queue.requeue(item, avoiding: lane) else { return nil }
        if discardRecord {
            recorder?.discardLast(unit: item.unitKey, worker: worker)
        }
        return attempt
    }

    /// 表示条件がアプリへ届かなかった赤(`display-not-applied`)を、回復の要求と振り直しの対象にするか。
    /// iOS Simulator だけ(実機は SpringBoard を起こし直せない = 失敗のまま。Android はこの検出を持たない)
    static func requeuesForDisplayNotApplied(platform: String, physical: Bool, failedStepKinds: [String?]) -> Bool {
        platform == "ios" && !physical && failedStepKinds.contains(StepFailureKind.displayNotApplied.rawValue)
    }

    /// 次のシナリオを取る(待ちと取得をレーンの状態として控える。取得の挙動は `queue.next` のまま)
    func nextItem(_ worker: RunWorker, queue: ScenarioQueue) async -> ScenarioRunItem? {
        let lane = ScenarioQueue.lane(of: worker)
        stall.setLane(lane, .waitingForNext)
        let item = await queue.next(lane: lane, shouldStop: { [interruptRequested] in
            await interruptRequested.isRequested() })
        if let item { stall.setLane(lane, .running(scenario: item.info.id, since: Date())) }
        return item
    }

    /// retired ワーカーを reviveWorker で復帰させ、同じ queue の消化を継続する。
    /// runWorker が .completed を返すまで(または復帰を諦めるまで)ループする。
    func superviseWorker(_ worker: RunWorker, queue: ScenarioQueue) async -> Int {
        var current = worker
        var totalFailed = 0
        var revives = 0
        while true {
            switch await runWorker(current, queue: queue, revived: revives > 0) {
            case .completed(let f):
                let lane = FinishedLane(label: current.label, platform: current.platform,
                                        connection: current.connection, leaseKey: Self.leaseKey(current),
                                        traits: current.effectiveTraits)
                finishedLanes.withLock { $0.append(lane) }
                return totalFailed + f
            case .retired(let f, let retired):
                totalFailed += f
                stall.setLane(ScenarioQueue.lane(of: retired), .reviving)
                // **離脱したデバイスの run-lease は復帰を諦めるまで外さない**(runWorker は離脱時に外さない)。
                // 復帰(ブリッジの作り直しで数十秒)の間に外すと、モニターの watchdog と配信が
                // そのデバイスへ割り込む —— 「供給フェーズの穴」(SupplyLeaseHolder)と同じ型
                let retiredKey = Self.leaseKey(retired)
                // ウェッジしたブリッジプロセスの停止は復帰の有無に関係なく必ず行う(プロパティ宣言の
                // コメント参照)。復帰する場合も、供給前に旧プロセスを止めておく方が安全
                await cleanupRetiredWorker?(retired, entryProbes.withLock { $0.removeValue(forKey: retired.label) })
                // 描画の状態で離脱したデバイスは、revive の前に回復を1回撃つ(テスト中ではない)。revive できない離脱
                // (キューが空・復帰未注入・上限)では撃たない = 起動し直しの数十秒を払うだけで、次の run の前の点検が同じ台帳で拾う
                // **中断中は撃たない・復帰させない**(キューは中断後も残るので `hasItems` だけでは門にならない。
                // 回復の待ち(Emulator の起動待ち最大120秒)と revive の作り直しで、中断の応答が数十秒遅れた)
                if let state = renderingPending.withLock({ $0.removeValue(forKey: Self.leaseKey(retired) ?? retired.label) }),
                   let recoverRendering, revives < MAX_WORKER_REVIVES, reviveWorker != nil, await queue.hasItems(lane: ScenarioQueue.lane(of: retired)),
                   await !stoppedByUser() {
                    let log: @Sendable (String) -> Void = { [continuation, label = retired.label] message in
                        continuation.yield(.workerLog(worker: label, message: message))
                    }
                    switch await recoverRendering(retired, state, log) {
                    case .recovered(let kind):
                        await anomalies.add(WorkerAnomalyRecord(
                            kind: "recovered", worker: Self.workerID(retired), label: retired.label,
                            reason: "recovered a \(state.rawValue) screen", cause: .rendering, recovery: kind))
                    case .notRecovered(let kind):
                        await anomalies.add(WorkerAnomalyRecord(
                            kind: "recovered", worker: Self.workerID(retired), label: retired.label,
                            reason: "restarted after a \(state.rawValue) screen; the screen did not come back",
                            cause: .rendering, recovery: kind))
                        await anomalies.add(WorkerAnomalyRecord.rebootAdvice(retired, state: state))
                    case .advised:
                        await anomalies.add(WorkerAnomalyRecord.rebootAdvice(retired, state: state))
                    case .deviceGone:
                        // 再起動は完了していない・マシンの再起動で戻る事象とも言えない = 回復も案内も記録せず、消えた事実だけを置く
                        await anomalies.add(WorkerAnomalyRecord(
                            kind: "degraded", worker: Self.workerID(retired), label: retired.label,
                            reason: "the device disappeared while it was being restarted after a \(state.rawValue) screen",
                            cause: .deviceGone))
                    case .notAttempted:
                        break
                    }
                }
                // queue が空/復帰未注入/復帰回数上限 のいずれかならこれ以上粘っても無駄なので諦める
                guard revives < MAX_WORKER_REVIVES, await queue.hasItems(lane: ScenarioQueue.lane(of: retired)), await !stoppedByUser(),
                      let revive = reviveWorker else {
                    if let retiredKey { await runLeases.release(retiredKey) }
                    await closeTestingSlot()
                    return totalFailed
                }
                continuation.yield(.workerLog(worker: retired.label,
                    message: "🔧 Trying to revive the worker (\(revives + 1)/\(MAX_WORKER_REVIVES); "
                        + "recreating the bridge can take tens of seconds)..."))
                guard let newWorker = await revive(retired) else {
                    continuation.yield(.workerLog(worker: retired.label,
                        message: "⛔ Could not revive the worker"))
                    if let retiredKey { await runLeases.release(retiredKey) }
                    await closeTestingSlot()
                    return totalFailed
                }
                // 復帰先が別のキー(別の serial で上がり直した等)なら旧キーはもう誰も使わない。
                // 同じキーなら次の runWorker がそのまま引き継ぐ
                if let retiredKey, retiredKey != Self.leaseKey(newWorker) {
                    await runLeases.release(retiredKey)
                }
                revives += 1
                continuation.yield(.workerLog(worker: newWorker.label,
                    message: "✅ Worker revived — resuming the run"))
                continuation.yield(.workerReady(worker: newWorker.label))
                await anomalies.add(WorkerAnomalyRecord(
                    kind: "recovered", worker: Self.workerID(newWorker), label: newWorker.label,
                    reason: "worker revived after \(retired.label) dropped out",
                    recovery: .workerRevive))
                // 起こし直したデバイスは admit を通らないので、ここで記録し直す(別のモードで戻ったら後の値が残る)
                if let record = newWorker.modeRecord { recorder?.recordWorkerMode(record) }
                // 台の性質は論理デバイスの性質(復帰で観測し直さない)
                current = newWorker.deviceTraits == nil ? newWorker.with(deviceTraits: retired.deviceTraits) : newWorker
            }
        }
    }

    /// 使用不能になったレーンの離脱: 直前のシナリオの結果を捨てて振り直し(上限あり)、レーンを離れる。
    /// run-lease はここでは外さない(superviseWorker が復帰の成否で決める)
    /// `invalidatesPassedRecord`: 直前のシナリオは**成功として記録済み**で、後から信用できないと分かった(境目の表示の確認)。
    /// 振り直しの上限で取り消せない回は、記録を失敗へ書き換えて数と揃える(成功の記録のまま failed だけ増やすと、個別 JSON・
    /// `ft_run_status` の失敗一覧・`--failed` が run の集計と食い違う)。読み手への終了イベントは確認まで保留して失敗として
    /// 流している(runWorker の heldFinish)。理由はそのレーンのログに 1 行出す
    /// 確認の後に前面へ戻すアプリ = **そのシナリオが使ったアプリ**(子と同じ `ScenarioAppResolution`)。
    /// 決まらなければ nil(戻さない)
    static func restoreAppID(fromProfile: String?, scenarioID: String) -> String? {
        if case .resolved(let bundleID) = ScenarioAppResolution.resolve(
            fromProfile: fromProfile, scenarioID: scenarioID) { return bundleID }
        return nil
    }

    /// 終了イベントの合否を失敗へ直す(対象外の宣言はそのまま = 画面を見ていない)。他の欄は変えない
    static func failedFinish(_ event: RunEvent, discardReason: String?) -> RunEvent {
        guard case .flowFinished(let worker, let url, let passed, let report, let fm, let crash, let notApplicable, _, let stubUsage) = event,
              notApplicable == nil else { return event }
        return .flowFinished(worker: worker, flowURL: url, passed: false, reportURL: report, fm: fm,
                             appCrash: crash, notApplicableReason: nil,
                             resultDiscardedReason: passed ? discardReason : nil, stubUsage: stubUsage)
    }

    /// 実行しなかった赤をドレインと同じ形で記録する。**サーキットブレーカには数えない**(1本の失敗で健全なデバイスを離脱させない)。
    /// 戻り値 = 失敗に数える本数
    /// `kind` は理由の種類(既定 `.noWorker` = 担当の台が居ない事故。@RunInOrder の後続は `.earlierTestFailed`)
    func recordNotRun(_ items: [ScenarioRunItem], worker: RunWorker,
                              kind: ScenarioSkipKind = .noWorker,
                              reason: (ScenarioRunItem) -> String) -> Int {
        for item in items {
            let text = reason(item)
            continuation.yield(.flowSkipped(worker: worker.label, flowURL: item.url, reason: text))
            recorder?.recordSkipped(unit: item.unitKey, title: item.info.title, platform: worker.platform,
                                    worker: ScenarioRunner.recordingWorker(worker), reason: text, kind: kind)
        }
        return items.count
    }

    /// 失敗が確定した @RunInOrder のテストの後、同じクラスの残りを実行しない(振り直す分では呼ばない)。戻り値 = 失敗に数える本数
    private func abandonInOrder(after item: ScenarioRunItem, worker: RunWorker, queue: ScenarioQueue) async -> Int {
        let rest = await queue.abandonInOrderClass(after: item, lane: ScenarioQueue.lane(of: worker))
        return recordNotRun(rest, worker: worker, kind: .earlierTestFailed) { _ in ClassPlacementRules.notRunReason(failedID: item.unitKey.description) }
    }

    /// 失敗が確定した1本ぶん(1)+@RunInOrder で実行しなかった残り
    func failureCount(_ item: ScenarioRunItem, worker: RunWorker, queue: ScenarioQueue) async -> Int {
        let rest = await abandonInOrder(after: item, worker: worker, queue: queue)
        return 1 + rest
    }

    /// 凍結でワーカーを外すとき、その時点の絵と木の読みを `.fleetest/` へ残す(`FrozenJudgementLog`。判定は変えない)。
    /// 絵・木の読みの2回で最大 `readTree` の期限 + 撮影の期限だけ待つ
    private func recordFrozenJudgement(_ item: ScenarioRunItem, worker: RunWorker) async {
        guard let stateDir = laneStreakStateDir else { return }
        let driver = worker.driver
        let held = UncheckedTransfer(driver)
        let shot = await withDeadline(seconds: 5) { try await held.value.screenshot() }
        let tree = await FrozenJudgementLog.readTree(of: driver)
        FrozenJudgementLog.record(
            FrozenJudgementFacts(site: .laneRetire, key: BlankWorkerTriage.deviceKey(worker), label: worker.label,
                                 scenario: item.info.id, evidence: ["scenario-evidence-blank"], tree: tree),
            screenshot: shot, stateDir: stateDir)
    }

    func retireUnusable(_ item: ScenarioRunItem, worker: RunWorker, queue: ScenarioQueue,
                                reason: String, cause: WorkerAnomalyCause?, failed: Int,
                                progressLaneKey: String, leaseKey: String?,
                                invalidatesPassedRecord: Bool = false,
                                keepsFailedResult: Bool = false) async -> WorkerExit {
        var failed = failed
        if cause == .frozen { await recordFrozenJudgement(item, worker: worker) }
        let requeued = keepsFailedResult
            ? false
            : await discardAndRequeue(item, worker: worker, queue: queue, reason: reason, cause: cause)
        if keepsFailedResult {
            continuation.yield(.workerLog(worker: worker.label,
                message: "\(item.info.id): the failed result stands (not requeued); the lane is dropped because of \(reason)"))
        }
        if requeued {
            await progressState?.laneIdled(laneKey: progressLaneKey)
        } else {
            if invalidatesPassedRecord {
                let message = "the result is not trusted: \(reason) was found right after this scenario passed, and the"
                    + " retry limit was reached, so it is recorded as failed"
                recorder?.markLastFailed(unit: item.unitKey,
                                         worker: ScenarioRunner.recordingWorker(worker), reason: message)
                continuation.yield(.workerLog(worker: worker.label, message: "❌ \(item.info.id): \(message)"))
            }
            await progressState?.scenarioFinished(laneKey: progressLaneKey, passed: false)
            failed += await failureCount(item, worker: worker, queue: queue)
        }
        if cause == .frozen { await progressState?.deviceStateObserved(deviceKey: progressLaneKey, state: .frozen) }
        await reportWorkerFailed(worker, "dropped out because of \(reason)", cause: cause)
        // このレーンはもう走らない(復帰できれば superviseWorker が新しい runWorker で laneJoined を呼び直す)
        await progressState?.laneLeft(key: progressLaneKey)
        renderingBook.withLock { $0.leave(laneKey: progressLaneKey) }
        await stopRecording(worker, leaseKey: leaseKey)
        return .retired(failed: failed, worker: worker)
    }

    /// 描画の状態の報告から1つ選ぶ。両方出ていれば blank(白紙は文字消えを含む重い側)
    static func reportedScreenState(_ states: Set<DeviceScreenState>) -> DeviceScreenState? {
        states.contains(.blank) ? .blank : states.first
    }
}
