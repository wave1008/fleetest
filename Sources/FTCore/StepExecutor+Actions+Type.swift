// StepExecutor+Actions+Type.swift
// executeAction の type(呼び手は StepExecutor+Actions.swift の switch)

import Foundation

extension StepExecutor {
    /// 撃つ側のドライバで撮る。上限を上げたステップでは撮るたびに上げ直す(one-shot = `elementLimitCeilingLatchedThisStep` の doc)
    func readActing(_ actingDriver: any AppDriver, bypassingCache: Bool, phase: inout PhaseAccumulator) async throws -> SnapshotResponse {
        if elementLimitCeilingLatchedThisStep {
            actingDriver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling)
        }
        let clock = ContinuousClock(), start = clock.now
        defer { phase.snapshotMs += DurationConversion.milliseconds(clock.now - start) }
        return try await actingDriver.snapshot(bypassingCache: bypassingCache)
    }


    /// executeAction の `case "type"`。nil = case を抜けて executeAction の末尾へ進む / 値 = その結果で executeAction を終える。
    /// 書き換える局所変数は `locals` で受け、どの出口でも `defer` で書き戻す(本文は case のときのまま)
    func executeTypeCase(_ locals: inout ActionCaseLocals, step: FlowStep, action: String, clock: ContinuousClock,
                        actingDriver: AppDriver, switchedToFallbackDriver: Bool, status: StepResult.Status,
                        healedStep: FlowStep?, healedByFingerprint: Bool,
                        enabledWaitNote: String?, enabledWaitTimedOutMs: Int?,
                        phase: inout PhaseAccumulator) async throws -> StepOutcome? {
        var clearedContent = false
        let outcome: StepOutcome?
        do {
            outcome = try await typeCaseBody(&locals, step: step, action: action, clock: clock,
                                             actingDriver: actingDriver, switchedToFallbackDriver: switchedToFallbackDriver,
                                             status: status, healedStep: healedStep, healedByFingerprint: healedByFingerprint,
                                             enabledWaitNote: enabledWaitNote, enabledWaitTimedOutMs: enabledWaitTimedOutMs,
                                             clearedContent: &clearedContent, phase: &phase)
        } catch {
            throw clearedContent ? Self.notingClearedContent(error) : error
        }
        // 中身を消した後の失敗は、消した事実を言う(読み手が欄の今の中身を取り違えない)
        // nil = 打ち終えて共通の後始末へ進む(成功)
        if outcome?.status.isSuccess ?? true { typedTextMemory.typed(step.text, into: lastTypedField) }
        guard clearedContent, let outcome, case .failed(let message) = outcome.status else { return outcome }
        return StepOutcome(status: .failed(TypeReadback.notingClearedContent(message)))
    }

    /// `clearedContent` = replace の消去が、中身のあった欄を消した(失敗文へ足す事実。`executeTypeCase` が使う)
    private func typeCaseBody(_ locals: inout ActionCaseLocals, step: FlowStep, action: String, clock: ContinuousClock,
                              actingDriver: AppDriver, switchedToFallbackDriver: Bool, status: StepResult.Status,
                              healedStep: FlowStep?, healedByFingerprint: Bool,
                              enabledWaitNote: String?, enabledWaitTimedOutMs: Int?, clearedContent: inout Bool,
                              phase: inout PhaseAccumulator) async throws -> StepOutcome? {
        var start = locals.start
        var snapshot = locals.snapshot
        var element = locals.element
        var driverFallback = locals.driverFallback
        var keyboardClosedThisStep = locals.keyboardClosedThisStep
        defer { locals.start = start; locals.snapshot = snapshot; locals.element = element; locals.driverFallback = driverFallback; locals.keyboardClosedThisStep = keyboardClosedThisStep }
        // "\n" を含む入力だけ typeDriver(XCUITest)を優先する: typeText は改行を Return
        // キー押下として発火し iOS 既定の挙動と揃うが、in-app の insertText は改行の解釈が
        // フレームワーク任せで揃わない。"\n" を含まない入力は両経路で結果が同じなので、この
        // 振り分けはモード間の観測可能な挙動差を生まない。
        let text = step.text ?? ""
        // **確実に入力欄でないものへは、撃つ前に断る**(nonTextInputPreflightRefusal の doc)。
        // replace のクリアもタップを伴うので、それより前に置く
        if let refusal = await fieldPreflightRefusal(element, in: snapshot, step: step, action: "type") {
            return StepOutcome(status: .failed(refusal))
        }
        // 欄の中心が別ウィンドウの下なら焦点のタップが覆いを押す(replace は消去の段 = coveredFieldRefusal が同じ判定で断る)。
        // 焦点がすでにその欄にありキーボードが出ていれば触らずに打つので断らない
        // **replace の消去を省く回**(欄が空 = `ReplaceClearSkip`。DR-361)は消去の段が覆いを見ないので、ここで見る
        var skipsReplaceClear = step.replace == true
            && ReplaceClearSkip.skipsClear(profile: fastReplace, step: step.fastReplace, text: text, field: element)
        // **省く判定が通りそうなときは、キャッシュを迂回して撮った木で判定し直す**(Android のキャッシュの木は編集欄の text が古いまま出る =
        // `valueBeforeClear` の doc。実物に中身があるのに空の申告で省く形)。解決の木が迂回で撮られたかは持ち回っていない(持ち上げ・整定で
        // 差し替わる)ので、迂回できるドライバでは常に1枚足す(従来の消去が払っていた迂回の読みと同じ費用)。
        // **撃つ ref・以後の木もこの読みから引き直す**(撮った後に前の ref で撃たない = MN-92.4)。引き直せなければ省かず従来の消去へ
        // 追記が置き換えになったかの判定(`AppendOverwrite`)も打つ前の値を根拠にするので、キャッシュの古い値では判定しない
        var checksAppend = step.replace != true && AppendOverwrite.wantsCheck(before: element, typed: text)
        if skipsReplaceClear || checksAppend, actingDriver.supportsCacheBypass {
            if elementLimitCeilingLatchedThisStep {
                actingDriver.raiseElementLimitOnNextSnapshot(BridgeAPI.maxSnapshotElementsCeiling)
            }
            let rereadStart = clock.now
            // 読みの失敗は省かない側へ倒す。取り消しだけは握りつぶさない(同じファイルの他の撮影と同じ)
            let reread: SnapshotResponse?
            do { reread = try await actingDriver.snapshot(bypassingCache: true) }
            catch is CancellationError { throw CancellationError() }
            catch { reread = nil }
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - rereadStart)
            if let reread, let refound = ClearedFieldRelocation.relocateAfterClear(element, step: step, in: reread, before: snapshot.elements),
               checksAppend || ReplaceClearSkip.skipsClear(profile: fastReplace, step: step.fastReplace, text: text, field: refound) {
                element = refound
                snapshot = reread
            } else {
                // 追記には後で引き直す段(消去)が無い: 撮れた木で欄を決められなければ、番号のずれた前の ref で打たずに止める
                if checksAppend, reread != nil {
                    return StepOutcome(status: failed(.notFound, "the field could not be found again when the screen was read"
                        + " just before typing: \(step.locatorSummary) (nothing was typed)"))
                }
                skipsReplaceClear = false
                checksAppend = false
            }
        }
        if isAndroid, step.replace != true || skipsReplaceClear,
           !(KeyboardWait.isShown(snapshot) && element.focused == true),
           let refusal = overlayWindowFieldRefusal(element, in: snapshot, step: step, verb: "type") {
            return StepOutcome(status: .failed(refusal))
        }
        // **replace は3経路(typeDriver優先/通常/409フォールバック)より前に1回だけクリアする**(下の送り・キーボードの段の後)。
        // 空にできていないのに書き足すと検証対象と違う値になるので、clear が失敗したら
        // type を撃たずこのステップを失敗させる
        var replaceFallbackNote: String?
        // 撃つ前の値(注記用)。replace は消去の後に要素を引き直すので、その前に控える
        let priorValue = TypeReadback.normalizedValue(of: element)
        // **既存値の連結警告**(MCP の同名警告と揃える)。追加のデバイス往復はしない —
        // 撃つ前に解決済みの `element.value` だけを見る。secureTextField は値を伏せる
        // (マスク欄の実値をログへ出さない)。**replace は clear 済みなので空として扱う**
        let existingValue = step.replace == true ? "" : priorValue
        // 読み返しの有無は言わない: 消去は事後検証(performClearInput)・打鍵は各経路の読み返しが、読めなかったときに自分で注記する
        let existingValueNote: String? = step.replace == true
            ? (priorValue.isEmpty ? nil : "cleared the field's prior content before typing")
            : (priorValue.isEmpty ? nil
                : element.type == "secureTextField"
                    ? "the field already holds a value; a masked field may append or replace it,"
                        + " so the result may not be what you typed. Drop replace: false if you meant to replace it"
                    // **連結後の値を予告しない**(MCP 側の同名警告と同じ理由)——
                    // 空欄のヒント文字列が `value` に載り `placeholder` が来ないアプリ
                    // (Google メッセージの宛先欄が witness)では前の値が実在の内容ではなく、
                    // 予告は外れる。**ここでは読み返さない**(型ステップごとの往復を増やさない)
                    // ので、観測していない値は名乗らず「撃つ前に入っていた値」だけを言う
                    : "the field already held \"\(SnapshotRenderer.truncate(priorValue, 30))\";"
                        + " replace: false does not clear it, so the result will not simply be what you typed."
                        + " Drop replace: false if you meant to replace it" + Self.severalFieldsMatchedNote(step, in: snapshot.elements))
        // **キーボードの下の欄へは打たない**。焦点を当てるタップがキーボードに
        // 当たるので焦点が移らず、**打鍵が直前に焦点のあった欄へ流れ込む**
        // (受け手の 4.7 インチ実機で実測: 市区町村の欄に住所が3回ぶん追記された。
        // 読み返しが 422 で止めるが、別の欄はすでに壊れている)。tap と同じ規則で
        // 容器を送り、外せたら送った後の木で解決し直す。**送っても中心がキーボードの下に残るなら閉じてから打つ**
        // (reachPastKeyboard の doc。送れない画面 = 内容が収まっているフォーム等)
        if let lifted = try await liftCoveredTarget(
            element, in: snapshot, step: step, verb: "typing",
            snapshotSource: switchedToFallbackDriver ? .driver(actingDriver) : .primary, phase: &phase) {
            guard let liftedElement = lifted.element else {
                return StepOutcome(status: failed(.notFound, Self.coverLiftLostMessage(step, verb: "typing", after: lifted.snapshot)
                    + (await leftForegroundSuffix(snapshot.sessionBundleID))))
            }
            element = liftedElement
            snapshot = lifted.snapshot
            driverFallback = Self.joinNotes(driverFallback, lifted.note)
        }
        var relitAfterClose = false
        switch try await reachPastKeyboard(
            element, in: snapshot, step: step, action: "type", allowsVisiblePart: false, focusesVisiblePart: true,
            priorTap: tapTargetBeforeThisStep, retapsFocusedField: actingDriver.retapsFocusedFieldWithoutPriorTap,
            snapshotSource: switchedToFallbackDriver ? .driver(actingDriver) : .primary, phase: &phase) {
        case nil: break
        case .refused(let message)?: return StepOutcome(status: .failed(message))
        case .visiblePart?: preconditionFailure("allowsVisiblePart is false for this action")
        case .focusedVisiblePart(let focused, let after, let note)?:
            element = focused
            snapshot = after
            driverFallback = Self.joinNotes(driverFallback, note)
        case .reached(let reached, let after, let note)?:
            element = reached
            snapshot = after
            driverFallback = Self.joinNotes(driverFallback, note)
            keyboardClosedThisStep = true
            relitAfterClose = true
        }
        if keyboardClosedThisStep {
            switch try await settleCoverAfterKeyboardClose(
                element, in: snapshot, step: step, verb: "typing", relift: relitAfterClose, allowsVisiblePart: false,
                snapshotSource: switchedToFallbackDriver ? .driver(actingDriver) : .primary, phase: &phase) {
            case .refused(let message, let kind):
                return StepOutcome(status: kind.map { failed($0, message) } ?? .failed(message))
            case .settled(let settledElement, let settledSnapshot, let note):
                element = settledElement
                snapshot = settledSnapshot
                driverFallback = Self.joinNotes(driverFallback, note)
            }
        }
        // 焦点合わせのタップにも tap と同じ「中心が別の押せる要素に覆われている」判定を撃つ前に通す(覆いのボタンを押して
        // アプリの状態が変わった)。焦点が欄にありキーボードが出ていれば触らないので聞かない
        if !fieldFocusedWithKeyboardShown(element, in: snapshot),
           let refusal = await typeTouchRefusal(element, in: snapshot, step: step) {
            return StepOutcome(status: .failed(refusal))
        }
        var typesIntoFocusAfterClear = false
        var focusSetByClear = false
        var typesViaTypeDriverAfterClear = false
        // 打つドライバが消去も引き受ける回(`ReplaceClearSkip.joinsClear`)は、消去の往復と消えたかの読み直しを撃たない
        let joinsReplaceClear = step.replace == true && !skipsReplaceClear && !clearsBeforeTyping
            && ReplaceClearSkip.joinsClear(profile: fastReplace, step: step.fastReplace, text: text, field: element,
                                           in: snapshot, named: true, driver: actingDriver)
        // **replace の消去は、容器を送る・キーボードの向こうへ届かせる段の後**(消去も欄へ焦点を当てるタップを伴う。先に撃つと
        // キーボードの下の欄で焦点のタップがキーの上になり、ブリッジが撃たずに断って赤になった = 9周目の探索 im4 F1)
        if step.replace == true, !skipsReplaceClear, !joinsReplaceClear {
            let clearOutcome: ClearOutcome
            var emptyRefusal: Error?
            do {
                clearOutcome = try await performClearInput(element: element, step: step,
                                                           actingDriver: actingDriver, in: snapshot.elements,
                                                           keyboardWitness: snapshot.keyboardFrame, phase: &phase)
            } catch where UnemptiedFieldAppend.isEmptyRefusal(error) {
                emptyRefusal = error
                clearOutcome = .unemptied("\(error)")
            }
            switch clearOutcome {
            case .unemptied(let message):
                if let outcome = try await typeOnceIntoUnemptied(before: element, reader: actingDriver,
                                                                 runnerRefused: emptyRefusal != nil, text: text,
                                                                 clearFailure: message, phase: &phase) {
                    lastFieldTouchTarget = element
                    tapTreeForRescue = snapshot.elements
                    lastTypedField = element
                    if !step.skipsSettle {
                        pendingTypeKeyboard = TypeKeyboardMark(keyboardBefore: snapshot.keyboardFrame, endedWithNewline: false,
                                                               followsFieldTap: false)
                    }
                    return StepOutcome(status: outcome.status, healedStep: healedStep, healedByFingerprint: healedByFingerprint,
                                       driverFallback: Self.joinNotes(driverFallback, outcome.driverFallback))
                }
                if let emptyRefusal { throw emptyRefusal }
                return StepOutcome(status: .failed(message))
            case .cleared(let fallback, let actingSnapshot):
                replaceFallbackNote = fallback
                clearedContent = !priorValue.isEmpty
                focusSetByClear = true
                // **消去の後は撮り直した木で引き直してから撃つ**(ClearOutcome の doc)。最後の撮影が別のドライバなら
                // actingDriver で撮る。引けなければ撃たない(撃つ前の ref で打つと別の欄へ入って成功を報告した)
                let afterClear: SnapshotResponse
                if let actingSnapshot {
                    afterClear = actingSnapshot
                } else {
                    afterClear = try await readActing(actingDriver, bypassingCache: false, phase: &phase)
                }
                otherFieldWatch.beforeClear = snapshot.elements
                noteOtherFieldLoss(target: element, before: snapshot.elements, after: afterClear.elements, stage: "clear")
                var relocated = ClearedFieldRelocation.relocateAfterClear(element, step: step, in: afterClear, before: snapshot.elements)
                var relocatedSnapshot = afterClear
                // 1回の読みは、キーボードが上がってページが欄まで送られる途中のことがある(Android の WebView: 欄が画面の外に居る木で
                // 「消えた」と決めて赤になった)。引けなかった回だけ、動きが止まってから撃つ側のドライバで読み直す
                if relocated == nil {
                    _ = try await settledSignature(phase: &phase)
                    relocatedSnapshot = try await readActing(actingDriver, bypassingCache: actingDriver.supportsCacheBypass, phase: &phase)
                    relocated = ClearedFieldRelocation.relocateAfterClear(element, step: step, in: relocatedSnapshot, before: snapshot.elements)
                }
                if relocated == nil, let uncovered = try await treeAfterClosingInterruptionOverClearedField(
                    relocatedSnapshot, actingDriver: actingDriver, actingIsPrimary: !switchedToFallbackDriver, phase: &phase) {
                    relocatedSnapshot = uncovered
                    relocated = ClearedFieldRelocation.relocateAfterClear(element, step: step, in: uncovered, before: snapshot.elements)
                }
                let current = relocatedSnapshot
                // 閉じる手の失敗は握る: 投げると「消した・打っていない」の失敗文(clearLostTargetMessage)が生のエラーに化ける。
                // **中断だけは投げ直す**(run の停止を「欄が見つからない」に化けさせない)
                var keyboardClosed = false
                // `.closed` が持つ木は主ドライバが閉じたと確かめた最後の読み(その後に読んでいない = ref も有効)。
                // 撃つ側が主ドライバのままなら読み直さずそれを使う(別のドライバへ切り替えていたら ref はそのドライバの木でしか
                // 有効でないので従来どおり撃つ側で読む)
                var closedTree: SnapshotResponse?
                if relocated == nil, KeyboardWait.isShown(current) {
                    do {
                        if case .closed(_, let after, _) = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase) {
                            keyboardClosed = true
                            if !switchedToFallbackDriver { closedTree = after }
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {}
                }
                let rereadAfterClose: SnapshotResponse?
                if let closedTree { rereadAfterClose = closedTree }
                else if keyboardClosed { rereadAfterClose = try? await readActing(actingDriver, bypassingCache: false, phase: &phase) }
                else { rereadAfterClose = nil }
                if let reread = rereadAfterClose {
                    // キーボードが欄を押し下げて木から消す形(横向き・全画面 IME・CMP)。人は閉じてから打てる
                    // ので、撃つ前の規則(reachPastKeyboard)と同じ副作用の無い閉じ方(Enter は送らない)で閉じて一度だけ引き直す。
                    // 引き直しは撃つ側のドライバで撮り直した木で(ref はそのドライバの最後の木の中でだけ有効)
                    relocated = ClearedFieldRelocation.relocateAfterClear(element, step: step, in: reread, before: snapshot.elements)
                    relocatedSnapshot = reread
                    if relocated != nil {
                        replaceFallbackNote = Self.joinNotes(replaceFallbackNote,
                            "closed the keyboard — the field was not on the screen while it was up")
                    } else if let uncovered = try await treeAfterClosingInterruptionOverClearedField(
                        reread, actingDriver: actingDriver, actingIsPrimary: !switchedToFallbackDriver, phase: &phase) {
                        // 閉じるボタンがキーボードの下で押せなかった・キーボードを閉じる間に湧いた形
                        relocatedSnapshot = uncovered
                        relocated = ClearedFieldRelocation.relocateAfterClear(element, step: step, in: uncovered, before: snapshot.elements)
                    }
                }
                if relocated == nil, !keyboardClosed, KeyboardWait.isShown(current),
                   let still = try? await actingDriver.snapshot(), ClearedFieldRelocation.keepsFocusOffTree(still, driver: actingDriver) {
                    typesIntoFocusAfterClear = true
                    snapshot = still
                    replaceFallbackNote = Self.joinNotes(replaceFallbackNote, ClearedFieldRelocation.typedOffTreeNote)
                    break
                }
                if relocated == nil,
                   let finger = ClearedFieldRelocation.fingerBack(to: element, before: snapshot.elements, after: relocatedSnapshot.elements) {
                    var back = step
                    (back.direction, back.maxSwipes) = (finger.rawValue, ClearedFieldRelocation.swipesBack)
                    if try await runScrollSearch(step: back, phase: &phase).found {
                        relocatedSnapshot = try await readActing(actingDriver, bypassingCache: actingDriver.supportsCacheBypass, phase: &phase)
                        relocated = ClearedFieldRelocation.relocateAfterClear(element, step: step, in: relocatedSnapshot, before: snapshot.elements)
                        replaceFallbackNote = Self.joinNotes(replaceFallbackNote, ClearedFieldRelocation.scrolledBackNote)
                    }
                }
                guard let refound = relocated else {
                    clearedContent = false   // 文言が自分で言う
                    return StepOutcome(status: failed(.notFound, Self.clearLostTargetMessage(step)))
                }
                element = refound
                snapshot = relocatedSnapshot
                // **消去が焦点を立てた欄が丸ごとキーボードの下なら、打鍵は叩き直さずに焦点の欄へ入れる**(in-app だけ)。in-app は
                // 直前が tap のステップのときしか叩き直しを省かないので、消去の焦点立てで上がったキーボードの下の欄への打鍵を
                // 撃たずに断り続けた(RN の iOS・OI-202 ②)。焦点は消去が確かめたばかり = 入れ先は同じ欄
                let keyboardNow = KeyboardOcclusion.resolve(reported: relocatedSnapshot.keyboardFrame,
                                                            in: relocatedSnapshot.elements, screen: relocatedSnapshot.screen).frame
                typesIntoFocusAfterClear = actingDriver.retapsFocusedFieldWithoutPriorTap && refound.focused == true
                    && keyboardNow != nil
                    && !inAppLeavesFocusedFieldReachable(refound, keyboard: keyboardNow, elements: relocatedSnapshot.elements)
                // 焦点を木に出さない欄(Flutter の in-app)が丸ごとキーボードの下なら、in-app の叩き直しは断られる。焦点が見える
                // typeDriver で打つ(焦点がその欄にあると言えた回だけ = `typeIntoFocusedViaTypeDriver`)
                typesViaTypeDriverAfterClear = !typesIntoFocusAfterClear && actingDriver.retapsFocusedFieldWithoutPriorTap
                    && TapTargetGeometry.focusTapWouldBeUnderKeyboard(refound, keyboard: keyboardNow)
            case .failed(let message):
                return StepOutcome(status: .failed(message))
            }
        }
        // 改行で焦点は次の欄へ移りうる(続く操作を「同じ欄」と読ませない)
        lastFieldTouchTarget = (step.text ?? "").contains("\n") ? nil : element
        lastTypedField = lastFieldTouchTarget
        tapTreeForRescue = snapshot.elements
        // **入力欄でないものへ打とうとしていないか**(TypeReadback の doc に実測)。
        // 検証は両側とも空になる経路なので、せめて内側の欄を名指しして知らせる
        let nonInputNote = TapTargetGeometry.nonInputTypeTargetNote(element, in: snapshot.elements)
        // 事後の照合の「打つ前」(`TypedInputCheck`。element・snapshot は撃つ直前の解決結果)
        let typedPrior = TypedInputCheck.Prior(target: element, priorValue: priorValue, replace: step.replace == true,
                                               treeBefore: snapshot.elements)
        // **押し上げ検知の「打つ前」の基準**(TypeKeyboardMark.keyboardBefore の doc)。以下のどの経路
        // (typeDriver 優先/通常/409フォールバック)で打っても、成功したら等しく次のロケータ
        // 操作へ引き継ぐ —— モードで挙動を変えない(読み返しの有無に依存しない)
        let keyboardBefore = snapshot.keyboardFrame
        // **消去を省いた回の安全網**(失敗経路だけ。`ReplaceClearSkip`)。打った経路(typeDriver 優先/通常/409 フォールバック)の
        // どれでも、打った後に**打ったドライバで1回読み返し**、打った文字列のほかの中身があれば消して全文を打ち直す(1回まで)。
        // ランナー・注入器の読み返しは「撃つ前の値 + 本文」を目標にするので、判定が誤った回(撃つ前の値が実在)は一致と読んで通す = ここでしか拾えない
        func netAfterSkippedClear(reader: AppDriver) async throws -> String? {
            guard skipsReplaceClear else { return nil }
            let fieldElement = element
            let locate: (SnapshotResponse) -> ElementInfo? = { TypeReadback.match(of: fieldElement, in: $0.elements) }
            guard case .extra(let readSnapshot, let readField) = await readSkippedClear(
                reader: reader, locate: locate, text: text, phase: &phase) else { return nil }
            // **消す手は読み返した木の欄の ref で撃つ**(撃つ前の木の ref は読み返しの撮影でずれうる)
            switch try await performClearInput(element: readField, step: step, actingDriver: reader,
                                               in: readSnapshot.elements, keyboardWitness: readSnapshot.keyboardFrame, phase: &phase) {
            case .failed(let message), .unemptied(let message): return message
            case .cleared: break
            }
            return try await retypeAfterSkippedClear(reader: reader, locate: locate, text: text, phase: &phase)
        }
        var typedVia: AppDriver = actingDriver
        let appendBefore: ElementInfo? = checksAppend ? element : nil
        // 任せる回の actingDriver は XCUITest ランナーへ打つ(引き受けるのはそれだけ)= 改行のために typeDriver へ回す理由が無い
        if !joinsReplaceClear, let td = typeDriver, typesViaTypeDriverAfterClear || preferTypeDriver || text.contains("\n") {
            var routed: (typed: Bool, note: String?) = (false, nil)
            if typesViaTypeDriverAfterClear {
                routed = try await typeIntoFocusedViaTypeDriver(td, field: element, step: step, phase: &phase)
            }
            if !routed.typed, preferTypeDriver || text.contains("\n") {
                routed = try await typeViaTypeDriver(td, step: step, keyboardWitness: snapshot.keyboardFrame, phase: &phase)
            }
            if routed.typed {
                // settle:false は次のステップへ待ちを持ち越さない(印を立てない)
                if !step.skipsSettle {
                    pendingTypeKeyboard = TypeKeyboardMark(keyboardBefore: keyboardBefore, endedWithNewline: text.hasSuffix("\n"),
                                                           followsFieldTap: false)
                }
                if let failure = await typedInputFailure(td, prior: typedPrior, text: text, phase: &phase) {
                    return StepOutcome(status: .failed(failure))
                }
                // 描かれたかの確認は主経路と同じ条件で(この経路で返すと届かない)
                if let failure = await typedTextDrawnFailure(driver: actingDriver, element: element, elements: snapshot.elements,
                                                             step: step, text: text, fieldValue: existingValue + text, phase: &phase) {
                    return StepOutcome(status: .failed(failure))
                }
                if let failure = try await netAfterSkippedClear(reader: td) {
                    return StepOutcome(status: .failed(failure))
                }
                if let failure = await appendOverwriteFailure(reader: td, before: appendBefore, text: text, phase: &phase) {
                    return StepOutcome(status: .failed(failure))
                }
                // ランナーの打ち直しの申告(OKResponse.note)はこの経路でも拾う(下の主経路と同じ)
                return StepOutcome(status: .passed, healedStep: healedStep,
                                   healedByFingerprint: healedByFingerprint,
                                   driverFallback: Self.joinNotes(driverFallback, routed.note, td.lastActionNote,
                                                                  replaceFallbackNote, existingValueNote, nonInputNote))
            }
        }
        do {
            start = clock.now
            let firingElement = TapTargetGeometry.typeRefElement(element, in: snapshot.elements, isAndroid: isAndroid,
                                                                 bridgeRetapsFocused: actingDriver.retapsFocusedFieldWithoutPriorTap)
            try await RefExpectationScope.firing(firingElement) {
                try await TypeClearFirstScope.typing(clearFirst: joinsReplaceClear, replacing: step.replace == true, with: actingDriver) {
                    do {
                        try await actingDriver.type(ref: typesIntoFocusAfterClear ? nil : firingElement.ref, text: step.text ?? "")
                    } catch DriverError.staleRef(let detail) where focusSetByClear && !typesIntoFocusAfterClear {
                        // 消去の直後はまだ木にあった欄が、せり上がるキーボードで木から消えた形(上の `typesIntoFocusAfterClear` と同じ。MCP の ft_type にも同じ手がある)。
                        // stale-ref は届いていないと確定している断り。この形でなければ従来どおりステップのやり直しへ渡す
                        guard let still = try? await actingDriver.snapshot(),
                              ClearedFieldRelocation.relocateAfterClear(element, step: step, in: still, before: snapshot.elements) == nil,
                              ClearedFieldRelocation.keepsFocusOffTree(still, driver: actingDriver) else {
                            throw DriverError.staleRef(detail: detail)
                        }
                        try await actingDriver.type(ref: nil, text: step.text ?? "")
                        replaceFallbackNote = Self.joinNotes(replaceFallbackNote, ClearedFieldRelocation.typedOffTreeNote)
                    }
                }
            }
            // ランナーの打ち直しの申告(TypeReadback.Plan.retype → OKResponse.note)。tap と同じく合流
            driverFallback = Self.joinNotes(driverFallback, actingDriver.lastActionNote)
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            driverFallback = Self.joinNotes(driverFallback, replaceFallbackNote, existingValueNote,
                                            nonInputNote)
            // in-app は「200 が返った = 入った」を保証しない(insertText の成否しか見ていない)。
            // xcuitest ランナー/Android 注入器は自前で読み返し済みなので二重にしない
            // (verifiesTypedText == true のドライバはここへ来ない)
            if !actingDriver.verifiesTypedText {
                if TypeReadback.isTextInput(element) {
                    if let failure = try await verifyTypedText(actingDriver, element: element,
                                                                expected: existingValue + text,
                                                                typedOnly: text,
                                                                consumptionBaseline: snapshot.elements,
                                                                baselineKeyboardShown: KeyboardWait.shownState(snapshot),
                                                                phase: &phase) {
                        return StepOutcome(status: .failed(failure))
                    }
                } else if let field = TypeReadback.sameFrameInput(of: element, in: snapshot.elements) {
                    let fieldValue = step.replace == true ? "" : TypeReadback.normalizedValue(of: field)
                    if let failure = try await verifyTypedText(actingDriver, element: field,
                                                                expected: fieldValue + text,
                                                                typedOnly: text,
                                                                consumptionBaseline: snapshot.elements,
                                                                baselineKeyboardShown: KeyboardWait.shownState(snapshot),
                                                                phase: &phase) {
                        return StepOutcome(status: .failed(failure))
                    }
                }
            }
            // 改行入りの宛先の照合は typeDriver 経路だけでなく主経路にも要る(xcuitest モード・MCP の ft_batch は typeDriver が無い)
            if let failure = await typedInputFailure(actingDriver, prior: typedPrior, text: text, phase: &phase) {
                return StepOutcome(status: .failed(failure))
            }
            if let failure = await typedTextDrawnFailure(driver: actingDriver, element: element, elements: snapshot.elements,
                                                         step: step, text: text, fieldValue: existingValue + text, phase: &phase) {
                return StepOutcome(status: .failed(failure))
            }
        } catch {
            // 409 = inapp が非 UIKit 入力欄で first responder を張れない兆候。type は要素個別の
            // フォーカス有無に依存する一時的競合なので、press/swipe と違い 501 化しない
            // (判定は DriverError.isTextInputFallback)。
            guard DriverError.isTextInputFallback(error) else {
                throw Self.clearFocusRefusalInDSLTerms(error, step: step, element: element)
            }
            // **ブリッジの文言は ref を渡す前提で「ref を渡せ」と言う**が、ロケータで指す DSL には渡す口が無い。
            // ブリッジの文言は載せず、起きた事実だけを言う(判定は status の 409 = `isTextInputFallback`)
            guard let td = typeDriver else {
                return StepOutcome(status: failed(.driverError, Self.typeFocusMissMessage(step, tried: false, isAndroid: isAndroid)))
            }
            // **対象が確実に入力欄でないなら撃ち直さない**(TypeReadback.isPositivelyNonTextInput の
            // doc)。in-app の /type は撃つ前に合成タップを撃っており、ここで XCUITest が
            // もう一度タップすると対象(ボタン等)を2回押しかねない(送信・購入の二重実行)
            if TypeReadback.isPositivelyNonTextInput(element, selfRendered: uiFramework?.isSelfRendered) {
                return StepOutcome(status: .failed(Self.nonTextInputFallbackRefusal(
                    element, in: snapshot.elements, action: "type")))
            }
            // 消去を任せた回は同じ指定で打つ(付けないと前の中身を見ずに追記する。引き受けなければ断られ、消去からやり直す)
            let routed = try await TypeClearFirstScope.typing(clearFirst: joinsReplaceClear, replacing: step.replace == true, with: td) {
                try await typeViaTypeDriver(td, step: step, keyboardWitness: snapshot.keyboardFrame, phase: &phase)
            }
            guard routed.typed else {
                return StepOutcome(status: failed(.driverError, Self.typeFocusMissMessage(step, tried: true, isAndroid: isAndroid)
                    + (await inputGoneFromTreeHint(step))))
            }
            // 値の読み返しは XCUITest が済ませる。伏せ字の欄の文字数と描かれたかはランナーが判定しないので、他の経路と同じくここで通す
            if let failure = await typedInputFailure(td, prior: typedPrior, text: text, phase: &phase) {
                return StepOutcome(status: .failed(failure))
            }
            if let failure = await typedTextDrawnFailure(driver: actingDriver, element: element, elements: snapshot.elements,
                                                         step: step, text: text, fieldValue: existingValue + text, phase: &phase) {
                return StepOutcome(status: .failed(failure))
            }
            // セレクタは正しくドライバが変わっただけ = .passedViaFallback(ロケータ用)は立てない
            driverFallback = Self.joinNotes("fell back to XCUITest", routed.note, td.lastActionNote,
                                            replaceFallbackNote, existingValueNote, nonInputNote)
            typedVia = td
        }
        if let failure = try await netAfterSkippedClear(reader: typedVia) {
            return StepOutcome(status: .failed(failure))
        }
        if let failure = await appendOverwriteFailure(reader: typedVia, before: appendBefore, text: text, phase: &phase) {
            return StepOutcome(status: .failed(failure))
        }
        // **打った(do 成功/409フォールバックのどちらでも)ので、次のロケータ操作の解決で
        // 打つ前後のキーボードを比べる**(TypeKeyboardMark.keyboardBefore の doc)
        if !step.skipsSettle {
            pendingTypeKeyboard = TypeKeyboardMark(keyboardBefore: keyboardBefore, endedWithNewline: text.hasSuffix("\n"),
                                                   followsFieldTap: false)
        }
        return nil
    }
}

extension StepExecutor {
    /// type の焦点のタップの前の覆いの断り。iOS は `.refuse` だけ(`.part` は tap の仕様で type は中心を撃つ)。
    /// Android のブリッジは欄の中心を実タップするので、消去の段と同じ判定(`coveredFieldRefusal`。`.part` も断る)
    func typeTouchRefusal(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep) async -> String? {
        if isAndroid { return await coveredFieldRefusal(element, in: snapshot, step: step, verb: "type") }
        if case .refuse(let message) = await coveredTouchPlan(element, in: snapshot, step: step) { return message }
        return nil
    }
}
