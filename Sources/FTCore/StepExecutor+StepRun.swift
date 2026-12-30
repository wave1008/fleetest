// StepExecutor+StepRun.swift
// ステップ1本の実行本体(executeStep)・応答計測の注入事実と判定・失敗の素性。入口 `execute` と instance 状態は StepExecutor.swift

import Foundation

extension StepExecutor {
    func executeStep(_ original: FlowStep,
                             fingerprint rawFingerprint: LocatorFingerprint?) async -> StepOutcome {
        // **`heal=false` は指紋照合(= 自己修復)を止める**。入口の1箇所で落とす ——
        // 下流の分岐ごとに見ると、修復の層を足した日に門の掛け忘れが起きる
        let fingerprint = healingEnabled ? rawFingerprint : nil
        // **入口で1回だけ実効値へ畳む**(下流は `step.containerInference` だけを見る)。
        // 優先順位: 環境変数の殺しスイッチ > ステップ指定 > 実行プロファイル既定
        var step = original
        step.containerInference = ContainerGeometry.containerInferenceEnabled
            && (original.containerInference ?? containerInference)
        let clock = ContinuousClock()
        let start = clock.now
        var phase = PhaseAccumulator()
        resetInterruptScope(locators: (original.locator.map { [$0] } ?? []) + (original.fallbacks ?? []))
        // 「hideKeyboard が何も送らなかった」はステップごと(**入口の1か所で戻す** = hideKeyboard の処理へ届く前に失敗した
        // ステップにも前の値が残らない。MCP の ft_batch / ft_hide_keyboard が読む)
        hideKeyboardLeftStranded = false
        leavingAppForKeyboard = nil; keypadPopoverTreeThisStep = nil
        hideKeyboardFoundNoKeyboard = false
        // 探索の注記は段ごと(消さないと、探索しなかった後続の段にも前の段の注記が付き続けた)
        scrollSearchNote = nil
        // 探索はアクションも検証(exist/notExist の scroll:)も通る = 枠の注記と刻みの自己補正はここで戻す
        pendingScrollFrameNote = nil
        spanScale = 1
        clipRecoveryFactFromPreviousStep = clipRecoveryFactThisStep; clipRecoveryFactThisStep = nil; rollContainerNudge(for: step)
        swipeBridgeNoteThisStep = nil
        resentRefusedInputThisStep = false
        suppressedInterruptionSeenThisStep = false
        observedCheckedThisStep = nil
        guardEnteredThisStep = false
        pixelsShowedTextThisStep = false
        readableVisionWaitRanOutThisStep = false
        resolvedElementThisStep = nil
        lastTreeThisStep = nil; treeBeforeSendThisStep = nil
        notVisibleSelectionThisStep = nil
        scrollSwipesThisStep = nil
        slowDragsThisStep = nil; reverseSweepSpentThisStep = nil
        fastSwipeThisStep = RestingDrag.fastSwipeEffective(profile: fastSwipe, step: original.fastSwipe)
        gestureDeliveredThisStep = false
        actsOnFallbackTreeThisStep = false
        noteCodesThisStep = []
        realTouchElsewhereThisStep = nil
        otherFieldWatch = OtherFieldLoss.Watch()
        nestedSwitchRefThisStep = nil
        undeliveredRetryThisStep = nil
        scrollFrameViaXCUITestTreeThisStep = nil
        liftedModalFramesThisStep = nil; liftedContainerFrameThisStep = nil; webPageMotionSecondsThisStep = 0
        rendererAsksThisStep = [:]; touchLandsAskedThisStep = nil
        absenceReadWhileStoppedThisStep = nil
        landedOnForeignAppThisStep = nil; searchReportedAppGoneThisStep = false
        firstFrameBlankObserved = false
        failureKindThisStep = nil
        traceThisStep = StepTraceBuffer()
        recordElapsedSinceRotate()
        _ = SlowDriverCalls.drain()  // 前のステップ・ステップの外(フックの間)の分を捨てる
        failureKindWithheldThisStep = false
        classifierScreenshotThisStep = nil; visibilityFailureThisStep = nil
        precedingImageMatchScreenshot = imageMatchScreenshotForNextStep
        imageMatchScreenshotForNextStep = nil
        classifierFailureThisStep = nil
        imageMatchesThisStep = nil
        ambiguousMatchCountThisStep = nil
        ambiguousMatchReplacedThisStep = false; absenceMatchedLocatorsThisStep = []
        frontPressableNotRefusedThisStep = nil
        keyboardClosedBeforeSwipe = nil
        namedScrollFrameThisStep = NamedScrollFrame(step)
        scrollFrameNoRoomThisStep = nil
        elementLimitCeilingLatchedThisStep = false
        systemAlertAdvisoryThisStep = nil
        systemUICoveredThisStep = false
        // 入口の断り・検証のステップも含めて、前のステップの持ち越しはこのステップだけが受け取る(settledTreeCarry の ①)
        settledTreeCarryThisStep = settledTreeCarry
        settledTreeCarry = nil
        if step.action != "setPickerValue" { pickerDeferredTree = nil; pickerRunBaseline = nil }
        systemAlertProbeFailure = nil
        lastAlertPressFailure = nil
        uncertainPressSettledThisStep = false
        // iOS の序数は木の並びに依存し、モード(in-app / XCUITest)で別の要素を指しうる(`FlowLocator.hasUnscopedOrdinal`)
        if !isAndroid, step.locator?.hasUnscopedOrdinal == true { noteCodesThisStep.insert(.ordinalWithoutScope) }
        // デバイスに触る前に断る(アクションも検証も通る入口。秒数の型へ変える所が下流に散っている)
        if let violation = step.secondsArgumentViolation {
            return StepOutcome(status: .failed(violation), failureKind: .argumentRejected)
        }
        if let violation = step.linkTextArgumentViolation {
            return StepOutcome(status: .failed(violation), failureKind: .argumentRejected)
        }
        if let refusal = await appLeftRefusal(step: step) {
            return StepOutcome(status: .failed(refusal.message), failureKind: refusal.kind)
        }
        // executeAction が投げた後でも、注入していれば集めた事実を失敗の StepOutcome に載せる
        var thrownResponse: ResponseMeasurementRecord?
        var thrownOpensReadyObservation = false
        do {
            if let action = step.action {
                // 計測の prepare / collect は phase の外(actionMs / waitMs に入れない)。durationMs には入る
                // (ステップの壁時計の所要のままにする)。失敗してもステップの結果は変えない
                let measuring = responseMeasurement && step.isScreenMovingOperation
                var prepared: ResponsePrepareResult?
                if measuring {
                    prepared = try? await driver.prepareResponseMeasurement(
                        quietMs: tunables.responseQuietMs, timeoutMs: tunables.responseQuietTimeoutMs,
                        observeMs: tunables.responseObserveMs)
                }
                let outcome: StepOutcome
                do {
                    outcome = try await executeActionCollectingTrace(
                        action, step: step, fingerprint: fingerprint, phase: &phase)
                } catch {
                    // 投げた経路でも collect してブリッジの記録(armed)を残さず、集めた事実は失敗の outcome に載せる。
                    // 前の計測ステップ j はここでは判定しない(i が解決した対象が無い)。注入していれば i の観測を保留にする
                    // (シナリオは失敗で中断するので通常は使われず、endResponseMeasurement が捨てる)
                    if measuring {
                        let collected = try? await driver.collectResponseMeasurement()
                        let record = ResponseMeasurementRecord.make(prepare: prepared, collect: collected)
                        thrownResponse = record
                        pendingResponseObservation = StepResponseFacts.injectionFacts(
                            collected, awaitsFirstFrame: StepResponseFacts.awaitsFirstFrame(prepare: prepared, record: record))
                        thrownOpensReadyObservation = pendingResponseObservation != nil
                    }
                    throw error
                }
                var response: ResponseMeasurementRecord?
                var readyUpdate: ResponseReadyUpdate?
                var opensReadyObservation = false
                if measuring {
                    let collected = try? await driver.collectResponseMeasurement()
                    let made = ResponseMeasurementRecord.make(prepare: prepared, collect: collected)
                    response = made
                    if let facts = StepResponseFacts.injectionFacts(
                        collected, awaitsFirstFrame: StepResponseFacts.awaitsFirstFrame(prepare: prepared, record: made)) {
                        if let previous = pendingResponseObservation {
                            readyUpdate = await judgeReadiness(of: previous, step: step)
                        }
                        pendingResponseObservation = facts
                        opensReadyObservation = true
                    }
                }
                if outcome.status.isSuccess { await noteCoverOpenedBySwipe(action: action) }
                // XCUITest ランナーは自分で読み返し、続く欄へ移った事実を応答の注記の文だけで返す(in-app の回は読み返したホストが立てる)
                if outcome.driverFallback?.contains(TypeReadback.carriedOnNote) == true { noteCodesThisStep.insert(.typeCarriedToNextFields) }
                // 止めたまま(Android)の `select` は前面の別アプリの木で空を返す = 「無い」で通る側。注記は検証と同じ
                // **何も見つけなかった select だけ**(`outcome.selectNotFound`。実際の欄を読んで確かめたものには付けない)
                if action == "select", outcome.selectNotFound, appUnderTestStopped,
                   AbsenceStep.readAnotherApp(isAndroid: isAndroid, step: step, owner: lastTreeOwnerThisStep,
                                              appUnderTest: appUnderTestBundleID) {
                    noteCodesThisStep.insert(.absenceCheckedOnAnotherApp)
                    if let owner = lastTreeOwnerThisStep { absenceReadWhileStoppedThisStep = (owner, appUnderTestStoppedCommand) }
                }
                // 止めていないのに前面が別の画面(アプリが背面へ回った)の回も、条件に使われる「無い」なので同じ注記
                if action == "select", outcome.selectNotFound, !appUnderTestStopped, otherAppInFront(lastTreeThisStep) != nil {
                    noteCodesThisStep.insert(.absenceCheckedOnAnotherApp)
                }
                if outcome.status.isSuccess { noteActedOnOtherApp(action: action, step: step) }
                // package なしで配った openURL の後、前面の別のアプリの画面で通った操作(DR-303)
                if outcome.status.isSuccess { noteOpenedURLLanding(step: step) }
                // 失敗したなら、登録の無いシステムアラートが前面に無いかを1回だけ聞いて文言に添える
                let status = annotatedWithSelectorTextOnScreen(annotatedWithPrecedingNudge(await noteLandscapeWithoutRotate(
                    onFailure: annotatedWithClipRecovery(await annotatedWithSystemAlert(outcome.status, phase: &phase))), step: step),
                    step: step)
                noteHoldAlreadyReleased(onFailureOf: step, status: status)
                return StepOutcome(status: status, healedStep: outcome.healedStep,
                                   healedByFingerprint: outcome.healedByFingerprint,
                                   timing: StepTiming(durationMs: DurationConversion.milliseconds(clock.now - start),
                                                      snapshotMs: phase.snapshotMs,
                                                      actionMs: phase.actionMs, waitMs: phase.waitMs,
                                                      guardMs: phase.guardMs, ocrMs: phase.ocrMs),
                                   driverFallback: noteWithInterrupt(
                                       Self.joinNotes(outcome.driverFallback, Self.droppingNote(systemAlertAdvisoryThisStep,
                                                      carriedBy: status.failureMessage, from: systemAlertAdvisoryThisStep), readerNotesText()),
                                       failed: !status.isSuccess, failureText: status.failureMessage),
                                   notes: collectedNotes(),
                                   trace: finishedTrace(),
                                   // `select` は可視性検証に入る(skipped の注記を立てる)ので、入った事実も載せる。載せないと
                                   // guardSkipped が guarded を超える
                                   guardEntered: guardEnteredThisStep,
                                   // アクションは**解決した時点**で立てる(操作の成否より前)ため、
                                   // 失敗した操作の要素を持ち帰らないようここで落とす
                                   resolvedElement: outcome.status.isSuccess
                                       ? resolvedElementThisStep : nil,
                                   notVisibleSelection: outcome.status.isSuccess
                                       ? notVisibleSelectionThisStep : nil,
                                   scrollSwipes: scrollSwipesThisStep, slowDrags: slowDragsThisStep, reverseSweep: reverseSweepSpentThisStep,
                                   failureKind: failureKind(for: outcome.status),
                                   evidenceImage: failureEvidenceImage(status),
                                   evidenceSource: failureEvidenceSource(status),
                                   imageMatches: outcome.status.isSuccess ? imageMatchesThisStep : nil,
                                   ambiguousMatchCount: ambiguousMatchCountThisStep,
                                   ambiguousMatchReplaced: ambiguousMatchReplacedThisStep,
                                   selectNotFound: outcome.selectNotFound,
                                   response: response,
                                   readyUpdateForPreviousStep: readyUpdate,
                                   opensReadyObservation: opensReadyObservation)
            }
            if let assert = step.assert {
                var status = try await executeAssert(assert, step: step, phase: &phase)
                // **アサートが落ちて素性が立っていなければ「期待と違った」**(定義上そう) ——
                // 見つからない・到達できないは内側で先に立っているので上書きされない
                if case .failed = status { markFailure(.assertion) }
                // 時間切れの原因が前面のシステムアラートなら題名を添える(登録が無いときだけ・1往復)
                // 読んだ木が別アプリのものでアプリのプロセスが居ないなら、通した検証も落ちた検証もその事実にする(DR-317)
                if status.isSuccess || (status.isFailed && !searchReportedAppGoneThisStep),
                   let gone = await appGoneFailure(owner: lastTreeOwnerThisStep, sentSwipes: scrollSwipesThisStep ?? 0) {
                    status = failedWithoutKind(gone)
                }
                if status.isSuccess,
                   AbsenceStep.readAnotherApp(isAndroid: isAndroid, step: step, owner: lastTreeOwnerThisStep,
                                              appUnderTest: appUnderTestBundleID) {
                    noteCodesThisStep.insert(.absenceCheckedOnAnotherApp)
                    // 対象アプリをこのシナリオが止めたまま = 前面の別アプリは「シナリオが起こした」ものではない(事実を言い直す)
                    if appUnderTestStopped, let owner = lastTreeOwnerThisStep {
                        absenceReadWhileStoppedThisStep = (owner, appUnderTestStoppedCommand)
                    }
                }
                if status.isSuccess { noteOpenedURLLanding(step: step) }
                status = await annotatedWithSystemAlert(status, phase: &phase)
                status = await noteLandscapeWithoutRotate(onFailure: annotatedWithPrecedingNudge(status, step: step))
                status = annotatedWithSelectorTextOnScreen(status, step: step)
                noteHoldAlreadyReleased(onFailureOf: step, status: status)
                noteAssertionForRenderCollapse(assert, step: step, status: status)
                if renderCollapseEveryAssertion, status.isSuccess {
                    assertionsWithoutPixelProof = [assert]
                    if let message = await renderCollapseVerdict() { status = .failed(message) }
                }
                return StepOutcome(status: status,
                                   timing: StepTiming(durationMs: DurationConversion.milliseconds(clock.now - start),
                                                      snapshotMs: phase.snapshotMs,
                                                      actionMs: phase.actionMs, waitMs: phase.waitMs,
                                                      guardMs: phase.guardMs, ocrMs: phase.ocrMs),
                                   driverFallback: noteWithInterrupt(readerNotesText(),
                                                                     failed: !status.isSuccess),
                                   notes: collectedNotes(),
                                   trace: finishedTrace(),
                                   guardEntered: guardEnteredThisStep,
                                   observedChecked: observedCheckedThisStep,
                                   resolvedElement: resolvedElementThisStep,
                                   scrollSwipes: scrollSwipesThisStep, slowDrags: slowDragsThisStep, reverseSweep: reverseSweepSpentThisStep,
                                   failureKind: failureKind(for: status),
                                   evidenceImage: failureEvidenceImage(status),
                                   evidenceSource: failureEvidenceSource(status),
                                   absenceMatchedLocators: absenceMatchedLocatorsThisStep)
            }
            return StepOutcome(status: .skipped("step has neither an action nor an assertion"))
        } catch let thrown {
            let error = await attributingBackgroundedApp(thrown)
            if let absent = absenceOnStoppedAppOutcome(step: step, error: error, durationMs: DurationConversion.milliseconds(clock.now - start), phase: phase) { return absent }
            noteHoldAlreadyReleased(onFailureOf: step, status: .failed(""))
            noteSilentInAppBridge(error)
            if DriverError.isUndeliveredBySystemAlert(error) { noteCodesThisStep.insert(.systemAlertPresent) }
            return StepOutcome(status: .failed(await driverFailureTextNotingSentSwipes(for: error, step: step)),
                               timing: StepTiming(durationMs: DurationConversion.milliseconds(clock.now - start),
                                                  snapshotMs: phase.snapshotMs,
                                                  actionMs: phase.actionMs, waitMs: phase.waitMs,
                                                  guardMs: phase.guardMs, ocrMs: phase.ocrMs),
                               notes: collectedNotes(),
                                   trace: finishedTrace(),
                               // **注記を載せる枝は分母も載せる** —— ガードに入って
                               // stale/skipped を立てた後に例外が出ると、分子だけ数えて
                               // 分母が落ちる(guardStaleFrame > guarded が起こりうる)
                               guardEntered: guardEnteredThisStep,
                               scrollSwipes: scrollSwipesThisStep, slowDrags: slowDragsThisStep, reverseSweep: reverseSweepSpentThisStep,
                               // 投げられたエラーは**型で**仕分ける(文言一致で数えない)。
                               // 分からない型は nil のまま = 推測しない
                               failureKind: StepFailureKind.of(thrown: error)
                                   ?? failureKindThisStep,
                               thrownDriverError: (error as? DriverError).map {
                                   gestureDeliveredThisStep ? $0.afterDeliveredGesture() : $0
                               },
                               response: thrownResponse,
                               opensReadyObservation: thrownOpensReadyObservation)
        }
    }

    /// 前の計測ステップ j の木の履歴を、このステップ i が実際に解決して操作した対象で判定する。
    /// 判定できない構成は nil(更新を出さない = j は判定されないまま):
    /// i が対象に着くまでに自分で画面を動かした(スクロール探索・寄せ)と、i が使った枠は履歴の木の枠と
    /// 別の座標系になり、条件(枠が等しい)が成り立たないのに「揃う前に撃たれた」と言ってしまうため
    func judgeReadiness(of previous: ResponseInjectionFacts, step: FlowStep) async -> ResponseReadyUpdate? {
        guard step.locator != nil, let used = resolvedElementThisStep else {
            return await attachingFirstFrame(to: ResponseReadyJudge.missing(.noTarget, facts: previous), of: previous)
        }
        if (scrollSwipesThisStep ?? 0) > 0 || (slowDragsThisStep ?? 0) > 0 {
            // t2 は判定しない(画面の位置がずれる)が、最初のフレームはこのステップの注入で締まった観測から決まる
            return await attachingFirstFrame(to: nil, of: previous)
        }
        let observation: ResponseObservation
        do {
            observation = try await driver.fetchResponseObservation(firstDownTimeMs: previous.firstDownTimeMs)
        } catch {
            return ResponseReadyJudge.missing(.bridgeError, facts: previous)
        }
        let update = ResponseReadyJudge.judge(
            observation: observation, facts: previous,
            resolve: { LocatorResolver.resolve(step: step, in: $0)?.0 },
            isOccluded: { OcclusionGeometry.overlayCovering($0, in: $1.elements, screen: $1.screen) != nil },
            usedFrame: used.frame)
        return ResponseReadyJudge.attachingFirstFrame(
            update, observation: observation, decidesFirstFrame: previous.awaitsFirstFrame)
    }

    /// シナリオの終わりに、締まっていない観測をブリッジに止めさせる(失敗しても何もしない。届かなければ
    /// ブリッジは次の所有者の最初の注入で捨てる)。保留の宛先も捨てる
    /// 最後の計測ステップの最初のフレームがまだ決まっていなければ、stop で締めた観測から決めた更新を返す
    /// (ブリッジの stop は締めた1件を残す。呼び手が保留中のステップへ当てる)
    @discardableResult
    public func endResponseMeasurement() async -> ResponseReadyUpdate? {
        guard responseMeasurement else { return nil }
        let pending = pendingResponseObservation
        pendingResponseObservation = nil
        guard (try? await driver.stopResponseObservation()) != nil, let pending else { return nil }
        return await attachingFirstFrame(to: nil, of: pending)
    }

    /// t2 を判定しない経路でも、観測を取って締まった時刻と(未決なら)最初のフレームを足す。
    /// 取れない・足すものが無ければ `update` のまま
    private func attachingFirstFrame(to update: ResponseReadyUpdate?,
                                     of previous: ResponseInjectionFacts) async -> ResponseReadyUpdate? {
        guard let observation = try? await driver.fetchResponseObservation(firstDownTimeMs: previous.firstDownTimeMs)
        else { return update }
        let attached = ResponseReadyJudge.attachingFirstFrame(
            update ?? ResponseReadyUpdate(), observation: observation, decidesFirstFrame: previous.awaitsFirstFrame)
        return attached == (update ?? ResponseReadyUpdate()) ? update : attached
    }

    /// このステップで立った注記。順序を rawValue 固定にするのは、記録が run 間で決定的に
    /// 比較できるようにするため(Set の反復順はプロセスごとに変わる)
    /// **failed のときだけ**素性を載せる。skipped / inconclusive は「落ちた」ではないので
    /// 素性を付けない(付けると読み手の「失敗の内訳」に走っていないステップが混ざる)
    private func failureKind(for status: StepResult.Status) -> StepFailureKind? {
        if case .failed = status { return failureKindThisStep }
        return nil
    }
}

extension StepExecutor {
    /// アプリは生きているのに in-app ブリッジが答えなかった事実を型から残す(文言で仕分けない)
    func noteSilentInAppBridge(_ error: Error) {
        switch error as? DriverError {
        case .bridgeUnreachable(let context, _)?, .bridgeConnectionRefused(let context, _)?:
            if context.appFate == .aliveButNotAnswering { noteCodesThisStep.insert(.appAliveInAppBridgeSilent) }
        default: break
        }
    }
}
