// ブリッジが**届けていないと確定できる**形で断ったときの撃ち直し。古い ref(DriverError.staleRef)は木を撮り直して引き直し、
// システムアラート(DriverError.systemAlertBlocked)は登録(iosAlertHandler)で閉じてから撃ち直す。
// 呼び口は StepExecutor.execute の executeAction 呼び出し1箇所。

import Foundation

extension StepExecutor {

    /// in-app が何も送らずに断った手を XCUITest で送る直前に呼ぶ(`tree` = 送るために読んだ木)。宣言された割り込みが写っていて閉じられるなら
    /// 投げる = 送らずに、手を最初からやり直して入口で閉じる(覆いの上を押さない)。**何かを送った後では呼ばない**(DR-136)
    func yieldToDeclaredInterruption(in tree: SnapshotResponse) throws {
        guard mayResendAfterInterruption, canCloseDeclaredInterruption(in: tree) else { return }
        throw DeclaredInterruptionBeforeSend()
    }

    /// 操作の実行を足跡の箱で包む(ブリッジのクライアントが残す `touch-settle-wait` を受け取る)。投げた回の分も残す
    func executeActionCollectingTrace(_ action: String, step: FlowStep, fingerprint: LocatorFingerprint?,
                                      phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let called = await StepTraceSink.collecting { () async -> Result<StepOutcome, Error> in
            do {
                return .success(try await executeActionRetryingUndelivered(action, step: step, fingerprint: fingerprint, phase: &phase))
            } catch { return .failure(error) }
        }
        absorbTrace(called.items)
        return try called.result.get()
    }

    /// 断りの本文だけ(`localizedDescription` の定型の前置きを付けると、足跡の値の上限で理由が切れる)
    private static func undeliveredDetail(_ error: Error) -> String {
        switch error as? DriverError {
        case .staleRef(let detail)?, .clippedOut(let detail)?: return StepExecutor.withoutSnapshotAdvice(detail)
        default: return error.localizedDescription
        }
    }

    private func recordUndeliveredRetry(_ reason: StepNote, since start: ContinuousClock.Instant) {
        var retry = undeliveredRetryThisStep ?? UndeliveredRetry(reason: reason, count: 0, milliseconds: 0)
        retry.reason = reason
        retry.count += 1
        retry.milliseconds += DurationConversion.milliseconds(ContinuousClock.now - start)
        undeliveredRetryThisStep = retry
    }

    /// ブリッジの断りの文言(`InterruptionGuard.message`)が末尾に付ける「iosAlertHandler が自動で閉じる」案内。
    /// 文言の一致では**分岐しない**(判定は登録の有無)。登録済みの利用者に出さないための表示の整形だけ
    static let bridgeAlertHandlerAdvice = SystemUIGate.bridgeAlertHandlerAdvice

    /// システムアラートの断りで落ちるとき、登録(iosAlertHandler)があるのに「自動で閉じる」と案内しない。
    /// 登録済みで落ちたのは、閉じて撃ち直す前に予算(waitSeconds)が尽きた・閉じられなかったとき。エラーの型と種別は保つ。
    /// `/tap` 以外は理由の無い 422(`badResponse`)で断りが来るので、本文に案内があればそれも直す(表示の整形だけ。分岐の根拠にしない)
    /// `used` = このシナリオの登録が押されて使い切られた(`registered` が false でも「登録すれば」と言わない)
    /// `canClose` = 撃ち直しの経路がある構成(閉じる手段 = `fallbackDriver`)。無い構成では「時間内に閉じられなかった」と言わない
    /// (閉じる試みを1度もしていない)—— 事実だけ言う
    static func noteAlertRegistration(_ error: Error, registered: Bool, used: Bool, canClose: Bool) -> Error {
        guard registered || used else { return error }
        func rewritten(_ detail: String, undeliveredByReason: Bool) -> String {
            let trimmed = detail.replacingOccurrences(of: bridgeAlertHandlerAdvice, with: "")
            guard canClose else {
                return trimmed + "; iosAlertHandler is registered, but this mode cannot close system alerts during the step"
                    + " (no XCUITest fallback), so the action was not sent again"
            }
            guard registered else {
                return trimmed + "; every iosAlertHandler registered in this scenario has already pressed a button"
                    + " as many times as its times allows, so the action was not sent again"
            }
            return trimmed + "; iosAlertHandler is registered, but it did not close this alert "
                + (undeliveredByReason ? "in time" : "before the action was refused") + ", so the action was not sent again"
        }
        switch error as? DriverError {
        case .systemAlertBlocked(let detail)?:
            return DriverError.systemAlertBlocked(detail: rewritten(detail, undeliveredByReason: true))
        case .badResponse(let status, let body)? where body.contains(bridgeAlertHandlerAdvice):
            return DriverError.badResponse(status: status, body: rewritten(body, undeliveredByReason: false))
        default:
            return error
        }
    }

    /// `noteAlertRegistration` をこの実行器の登録の状態で呼ぶ
    public func alertRegistrationNoted(_ error: Error) -> Error {
        Self.noteAlertRegistration(error, registered: systemAlertWatchlist.isWatching,
                                   used: systemAlertWatchlist.pressedCount > 0, canClose: fallbackDriver != nil)
    }

    /// `executeAction` を、届けていないと確定した断り(staleRef / 登録のあるときの systemAlertBlocked)を受けたときだけ
    /// `step.timeout`(未指定は既定の待ち)の予算内で最初からやり直す。
    /// やり直しはロケータの解決(木の撮り直し)から入るので、新しい木から ref を引き直す
    /// (executor.md「ブリッジの ref は、そのドライバが最後に撮った木の中でだけ有効」)。
    /// **撃っていない操作の記録を巻き戻す**: 入口が `lastInteraction` 等を前のタップの確定に使うので、
    /// 撃たなかった試行が残した記録を次の試行が「前のタップ」として読まないよう、試行の前の値へ戻す。
    /// **やり直しは同じ action の準備の操作(type(replace:) の消去・覆いの下からの持ち上げ・キーボードの向こうへの寄せ)も
    /// 引き直した要素へ撃ち直す**。許容する理由: 断りが出るのは最後に撃つ要求だけで、準備の消去にも同じ撃つ直前の確かめが
    /// 入っている(古い欄を消す前に断られる)・持ち上げと寄せはスクロールの類で、送信・購入のような取り返しのつかない操作ではない
    func executeActionRetryingUndelivered(_ action: String, step: FlowStep, fingerprint: LocatorFingerprint?,
                                       phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let clock = ContinuousClock()
        // 予算の起点は**最初の断りの時刻**(関数の入口ではない)。入口から数えると、`tap` が有効になるのを待った時間
        // (最大 waitSeconds)で予算を使い切り、撃ち直しの1回も撃たずに落ちる。断りが出た時点で撃ち直しの1回は必ず撃てる。
        // 上限: 2回目以降の断りは最初の断りから waitSeconds までしか撃ち直さない(各試行の有効待ちも waitSeconds で打ち切られる)
        var firstRefusalAt: ContinuousClock.Instant?
        var backoff = PollBackoff()
        mayResendAfterInterruption = true
        defer {
            clearsBeforeTyping = false
            mayResendAfterInterruption = false
        }
        while true {
            let savedLast = lastInteraction
            let savedAwaiting = tapAwaitingNextTree
            let savedPrevious = previousTapTree
            let savedUnchanged = unchangedEarlierTaps
            let savedTapTarget = lastTapTarget
            // 入口が捨てる。戻さないと、ロケータなしの type のやり直しが「直前に消した / 打った欄」を忘れ、焦点を取った別の欄へ打つ
            let savedFieldTouch = lastFieldTouchTarget
            let savedTypedText = typedTextMemory
            let attemptStart = clock.now
            do {
                let outcome = try await executeAction(action, step: step, fingerprint: fingerprint, phase: &phase)
                // 座標ドラッグの払いは経路ごとに慣性を立てていなかった(swipePointToPoint / swipeElementToElement の後の tap が
                // 慣性を止めるだけで ok のまま押せない)。分類は StepAction.dragsByCoordinates の1箇所
                if case .passed = outcome.status, StepAction(rawValue: action)?.dragsByCoordinates == true {
                    swipeInertiaPending = true
                    swipeInertiaDirection = nil
                }
                // **操作の直後の解決は、操作より前の古い木を掴みうる**(Android の素取得はキャッシュを返す。Compose は
                // 非同期に骨組みへ差し替わった変化を a11y のキャッシュへ出さず、tap の直後の tap が押せない行を
                // 押せると読んで ok で撃った = 誤った成功。E2EY-CMP 読み込みの状態)。次のロケータ操作の解決の1枚を迂回にする
                if StepAction(rawValue: action)?.mayChangeScreen == true {
                    nextResolveBypassesCache = true
                    assertionReadAfterOwnMove = true
                }
                if action == "type", step.text?.isEmpty == false, case .passed = outcome.status { typedSinceTap = true }
                return outcome
            } catch is ClearFirstRefused where !clearsBeforeTyping {
                // まとめた type の断り。待っても変わる物は無い = 予算(waitSeconds: 0 を含む)に関係なくすぐ1回やり直す
                clearsBeforeTyping = true
                lastInteraction = savedLast
                tapAwaitingNextTree = savedAwaiting
                previousTapTree = savedPrevious
                unchangedEarlierTaps = savedUnchanged
                lastTapTarget = savedTapTarget
                lastFieldTouchTarget = savedFieldTouch
                typedTextMemory = savedTypedText
            } catch is DeclaredInterruptionBeforeSend {
                // やり直しの入口が割り込みを閉じる。待つ物は無い = 予算に関係なくすぐ1回(2回目は元の経路のまま送るか断る)
                mayResendAfterInterruption = false
                trace(.undeliveredRetry, ["reason": "declared-interruption", "detail": "seen before anything was sent"])
                lastInteraction = savedLast
                tapAwaitingNextTree = savedAwaiting
                previousTapTree = savedPrevious
                unchangedEarlierTaps = savedUnchanged
                lastTapTarget = savedTapTarget
                lastFieldTouchTarget = savedFieldTouch
                typedTextMemory = savedTypedText
            } catch {
                let blockedByAlert = DriverError.isUndeliveredBySystemAlert(error)
                    && systemAlertWatchlist.isWatching && fallbackDriver != nil
                guard DriverError.isRetryableStaleRef(error) || blockedByAlert else {
                    throw alertRegistrationNoted(error)
                }
                // 予算を Duration にするのは最初の断りのとき —— `.seconds(Double)` は範囲外で trap する。範囲外の
                // waitSeconds は executeStep の入口(FlowStep.secondsArgumentViolation)が先に断るので、isFinite は二重の備え
                let budget = step.timeout ?? tunables.defaultTimeout
                let refusedFrom = firstRefusalAt ?? clock.now
                guard budget.isFinite, budget > 0, clock.now < refusedFrom.advanced(by: .seconds(budget)) else {
                    throw alertRegistrationNoted(error)
                }
                firstRefusalAt = refusedFrom
                lastInteraction = savedLast
                tapAwaitingNextTree = savedAwaiting
                previousTapTree = savedPrevious
                unchangedEarlierTaps = savedUnchanged
                lastTapTarget = savedTapTarget
                lastFieldTouchTarget = savedFieldTouch
                typedTextMemory = savedTypedText
                if blockedByAlert {
                    // ステップ開始の確認(executeAction の入口の waitOutSystemUI)の後に出たアラート。同じ門で閉じる/待つ:
                    // 登録のボタンが無ければ予算まで待って systemUICovered で落ちる(登録は「次に出る」という予告でもある)
                    if let covered = try await waitOutSystemUI(step: step, phase: &phase) {
                        return StepOutcome(status: covered)
                    }
                    // 閉じられた(消えた)と分かってから立てる = 閉じられずに落ちた回に「撃ち直した」と記録しない
                    noteCodesThisStep.insert(.systemAlertRetried)
                    recordUndeliveredRetry(.systemAlertRetried, since: attemptStart)
                    continue
                }
                let retried = DriverError.retriedNote(for: error)
                if let retried {
                    noteCodesThisStep.insert(retried)
                    trace(.undeliveredRetry, ["reason": retried.rawValue, "detail": Self.undeliveredDetail(error)])
                }
                let waitStart = clock.now
                try await Task.sleep(for: backoff.nextDelay())
                phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
                if let retried { recordUndeliveredRetry(retried, since: attemptStart) }
            }
        }
    }
}
