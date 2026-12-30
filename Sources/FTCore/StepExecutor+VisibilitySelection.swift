// StepExecutor+VisibilitySelection.swift
// DSL の `visibility:`(`Visibility`)で、同じセレクタの一致のうちどれを採るかを決める。
// 判定そのものは `occlusionFlip`(StepExecutor+VisibilityPipeline.swift)の1か所 —— ここは一致を順に渡して結果を3つに分けるだけ。

import Foundation

/// 1つの一致に対するテキストの可視性検証の結果。`.undetermined` = 緑だが描かれていると確かめていない
/// (照合が無効・型や説明だけのラベルの足切り・古い絵 など)
enum VisibilityVerdict: Equatable {
    case drawn
    case notDrawn
    case undetermined

    /// 緑の出口のうち「描かれている」を画素で確かめたもの: 起動直後の門を可視として消費した出口(OCR・FM・突き合わせ)と、
    /// V12(インク)・V16(OCR の近道)。それ以外の緑(足切り・古い絵・判定不能・V17 の行 = 読めていない行も緑で抜ける)は確かめていない
    static func passConfirmsDrawn(stage: VisibilityStage, gate: FirstFrameGateUse) -> Bool {
        if case .consume(visible: true, _) = gate { return true }
        return stage == .inkCutoff || stage == .ocrShortcut
    }

    /// 赤の出口のうち「描かれていない」と言えるもの。**`.hidden` はこの赤で緑になる**ので、判定の誤りでも出る赤は数えない
    /// (止まった画面では撮り直しの絵がバイトまで同じ = 判定の控えが同じ答えを返すので、2回の観測は判定の誤りを防がない):
    /// - V2(画面外・細い要素)の幾何の赤は数える
    /// - 画素の赤(FM の赤・OCR だけの赤)は、状態が「読める文字が無い」(notRendered)で、反対の事実が無いときだけ。
    ///   読み違い(textMismatch)・先頭だけ/末尾だけ読めた(mostlyHidden / covered = 一部は描かれている)は数えない。
    ///   反対の事実 = 読める文字が無いのに領域にインクがある(`inkWithoutReading`)・OCR がその領域で文字を読んだ(`ocrReadText`)
    /// - 画面全体が描かれていない絵(一色・文字が画面のどこにも無い = `undrawnScreenFact`。起動画面・描画の崩れ)は数えない
    /// - V17(行の OCR)の赤ほか、状態を控えていない赤は数えない
    /// - キーボードが中心を覆う赤(`keyboardCoveredRed`)は反対の事実を書く前に返る = notRendered なら数える(覆われて見えない)
    static func ofRed(_ facts: VisibilityEvalFacts) -> VisibilityVerdict {
        if facts.redStage == .offscreen { return .notDrawn }
        guard !facts.screenUndrawn, !facts.inkWithoutReading, !facts.ocrReadText,
              facts.redState == TranscriptMatch.State.notRendered.rawValue else { return .undetermined }
        return .notDrawn
    }
}

extension VisibilityVerdict {
    /// 一致ごとではなくステップの事実の注記(FM・OCR の無回答・待ち)。`observeHidden` が採らなかった一致の注記を戻すときも残す
    static let stepWideNotes: Set<StepNote> = [.visibilityGuardSkipped, .ocrBudgetExhausted, .ocrShortcutNotReady,
                                               .ocrCompileWaited, .ocrCompileCapped, .judgmentCaptureFellBack, .screenshotUnreadable]
}

/// 直近の `occlusionFlip` の出口の事実。occlusionFlip の入口で毎回戻す(`visibilityVerdict` だけが読む)
struct VisibilityEvalFacts {
    /// `visibilityVerdict` の評価中だけ真(occlusionFlip の入口の初期化でも引き継ぐ)= 事実のためだけの追加の計測(インク)はこの間だけ払う
    var wanted = false
    /// 緑が「描かれている」を確かめた緑か(`VisibilityVerdict.passConfirmsDrawn`)
    var positive = false
    /// 赤を返した段
    var redStage: VisibilityStage?
    /// 画素で決めた赤の `TranscriptMatch.State`(FM の赤・OCR だけの赤。キーボードの赤も含む)
    var redState: String?
    /// 赤の絵が画面全体の未描画だった(失敗文に `undrawnScreenFact` を添えた回)
    var screenUndrawn = false
    /// 読める文字が無い(notRendered)と出たのに領域にインクがあった(V21 の `emptyTranscriptOnInk`・FM / OCR だけの赤で `hasInk`)
    var inkWithoutReading = false
    /// OCR がその領域で1行以上読んだ
    var ocrReadText = false

    /// 領域に何か描かれているか。境は V21 と同じ `firstFrameBlankStdDevCeiling`(量子化1段階未満 = 構造が無い)。
    /// nil(絵を復号できない・切り抜きが空)はインク有りに数える = 無地と確かめられない絵で `.hidden` を通さない
    static func hasInk(_ sd: Double?) -> Bool { sd.map { $0 > StepExecutor.firstFrameBlankStdDevCeiling } ?? true }
}

extension StepExecutor {
    /// 一致1つを可視性検証へ通して3つに分ける。照合はステップの指定に関わらず掛ける(呼び手が `.visible` / `.hidden` のときだけ呼ぶ)。
    /// 絵が木に追いついていない回(`guardFrameStaleThisEval`)は判定できない側
    /// 起動直後の門(`firstFrameGatePending`)とその観測は使わずに戻す —— 消費すると、続く通常の exist が起動直後の猶予を受けられない。
    /// 起動画面は門ではなく `screenUndrawn`(画面全体が描かれていない)で除く: 門は V12・V16 の緑では消費されず長く開くので、
    /// 門の白紙の観測(要素の切り抜きが無地)で除くと、描かれていない文字(背景が無地)の `.hidden` が起動後ずっと通らない
    func visibilityVerdict(of element: ElementInfo, locator: FlowLocator?, in snapshot: SnapshotResponse,
                           treeSource: StaleFrameDetector.TreeSource,
                           phase: inout PhaseAccumulator) async throws -> VisibilityVerdict {
        let gateWasPending = firstFrameGatePending
        let blankBefore = firstFrameBlankObserved
        visibilityEvalFacts.wanted = true
        defer { firstFrameGatePending = gateWasPending; firstFrameBlankObserved = blankBefore; visibilityEvalFacts.wanted = false }
        let flip = try await occlusionFlip(
            element: element, expectedText: element.label ?? locator?.label ?? "",
            elements: snapshot.elements, treeSource: treeSource, screen: snapshot.screen,
            keyboardShown: KeyboardWait.isShown(snapshot), keyboard: snapshot.keyboardFrame,
            looseMatch: locator.map { LocatorResolver.quality(of: element, for: $0) == .substring } ?? false,
            perStepGuard: true, expectedIsUserText: locator?.label != nil, app: snapshot.sessionBundleID, phase: &phase)
        if guardFrameStaleThisEval { return .undetermined }
        if flip != nil { return VisibilityVerdict.ofRed(visibilityEvalFacts) }
        return visibilityEvalFacts.positive ? .drawn : .undetermined
    }

    /// 選び分けの対象になる一致(木の順)。序数(`[n]`)と相対ステップは「どの1つか」を書き手が決めているので、その1つだけ。
    /// 主のロケータだけを見る(フォールバックは見ない = `visibleOtherMatch` と同じ)
    func visibilityCandidates(_ step: FlowStep, in snapshot: SnapshotResponse) -> [ElementInfo] {
        guard let locator = step.locator else { return [] }
        if locator.index == nil, locator.relative?.isEmpty ?? true {
            return LocatorResolver.candidates(locator, elements: snapshot.elements, screen: snapshot.screen) ?? []
        }
        return LocatorResolver.resolveDetailed(step: step, in: snapshot, strictForAssert: true).map { [$0.element] } ?? []
    }

    /// `.hidden` の1回の観測: 描かれていないと出た最初の一致(`hiddenIndex` = 一致の並びの中の位置)と、それより前の一致の内訳
    struct HiddenObservation {
        var hidden: ElementInfo?
        var hiddenIndex: Int?
        var matchCount = 0
        var drawnCount = 0
        var undeterminedCount = 0
    }

    func observeHidden(_ step: FlowStep, in snapshot: SnapshotResponse, treeSource: StaleFrameDetector.TreeSource,
                       phase: inout PhaseAccumulator) async throws -> HiddenObservation {
        var observation = HiddenObservation()
        let matches = visibilityCandidates(step, in: snapshot)
        observation.matchCount = matches.count
        for (index, match) in matches.enumerated() {
            // 採らなかった一致の注記(覆い 等)を、採った一致のステップに残さない。FM・OCR が答えなかった事実はステップの事実なので残す
            let notesBefore = noteCodesThisStep
            let verdict = try await visibilityVerdict(of: match, locator: step.locator, in: snapshot, treeSource: treeSource, phase: &phase)
            switch verdict {
            case .notDrawn:
                observation.hidden = match
                observation.hiddenIndex = index
                return observation
            case .drawn: observation.drawnCount += 1
            case .undetermined: observation.undeterminedCount += 1
            }
            noteCodesThisStep = notesBefore.union(noteCodesThisStep.intersection(VisibilityVerdict.stepWideNotes))
        }
        return observation
    }

    /// `.hidden` で採る一致を、**撮り直した木と絵でも描かれていないと出た同じ一致**に限って返す(揺れ = アニメーションの途中の1枚で
    /// 描かれていないと読んだ一致を採らない)。ref は撮った木の中でしか有効でないので、同じ一致かは一致の並びの位置・id・状態
    /// (`sameStateForRetake`)で突き合わせる(位置を見ないと、同じラベルのカードが動く間に A → B と入れ替わった組を通す)
    func confirmedHidden(_ step: FlowStep, first: HiddenObservation,
                         phase: inout PhaseAccumulator) async throws -> (element: ElementInfo, snapshot: SnapshotResponse)? {
        guard let firstHidden = first.hidden else { return nil }
        invalidateScreenshotCache()
        let retaken = try await freshSnapshot(.afterOwnMove)
        let again = try await observeHidden(step, in: retaken, treeSource: .init(ofMainDriver: retaken), phase: &phase)
        guard let hidden = again.hidden, again.hiddenIndex == first.hiddenIndex,
              hidden.identifier == firstHidden.identifier, ElementCorrespondence.sameStateForRetake(firstHidden, hidden) else { return nil }
        return (hidden, retaken)
    }

    /// `exist(…, visibility: .hidden)`: 木に在り、描かれていないと(2回続けて)確かめられた一致があれば緑。締め切りまで待つ
    /// (畳む・閉じるアニメーションの終わりを待てる)。**判定できない一致しか無ければ赤**(緑にすると誤った緑)
    func executeAssertExistsHidden(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepResult.Status {
        if step.direction != nil {
            return .failed("exist(visibility: .hidden) does not take scroll: — scroll to the element first, then check it")
        }
        let clock = ContinuousClock()
        let timeout = step.timeout ?? tunables.defaultTimeout
        let deadline = Date().addingTimeInterval(timeout)
        var backoff = PollBackoff()
        var last = HiddenObservation()
        var lastWasUnconfirmed = false
        var freshRetry = AssertFreshRetry(bypassOnRepoll: repollBypassesCache, bypassOnComposeTree: repollMayBypassOnComposeTree)
        while true {
            let start = clock.now
            var snapshot = try await assertionSnapshot(&freshRetry)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            try await dismissInterruption(in: &snapshot, phase: &phase)
            last = try await observeHidden(step, in: snapshot, treeSource: .init(ofMainDriver: snapshot), phase: &phase)
            lastWasUnconfirmed = false
            if last.hidden != nil {
                if let confirmed = try await confirmedHidden(step, first: last, phase: &phase) {
                    visibilityFailureThisStep = nil
                    resolvedElementThisStep = confirmed.element
                    return .passed
                }
                lastWasUnconfirmed = true
            }
            if Date() >= deadline { break }
            let waitStart = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
        }
        visibilityFailureThisStep = nil
        let secs = FTSeconds.format(timeout)
        if last.matchCount == 0 {
            return failed(.notFound, "element not found: \(step.locatorSummary) (visibility: .hidden needs it in the tree; timeout \(secs)s)")
        }
        if lastWasUnconfirmed {
            return failedWithoutKind("cannot tell whether \(step.locatorSummary) is drawn: a match read as undrawn was not read as undrawn"
                                     + " again on a retaken screen (the screen may still be moving; visibility: .hidden passes only when"
                                     + " two consecutive reads agree; timeout \(secs)s)")
        }
        if last.drawnCount > 0, last.undeterminedCount == 0 {
            return .failed("visibility check failed: \(step.locatorSummary) is drawn on the screen"
                           + " (\(last.drawnCount) match(es), all drawn; visibility: .hidden; timeout \(secs)s)")
        }
        return failedWithoutKind("cannot tell whether \(step.locatorSummary) is drawn: \(last.undeterminedCount) of \(last.matchCount)"
                                 + " match(es) could not be checked and none was confirmed undrawn ("
                                 + HiddenUnreadableText.reasonClause(textChecksOff: !occlusionGuardEnabled
                                     || (occlusionOCRMode == .off && !fmVisibilityCheckEnabled)) + ")"
                                 + HiddenUnreadableText.remedy)
    }

    /// `select(…, visibility: .hidden)`: 描かれていないと(2回続けて)確かめられた最初の一致。無ければ nil(呼び手が空の要素を返す)
    /// 戻りの `reason` は空の要素を返すときの事実(`driverFallback` に載せる)
    func selectHidden(_ step: FlowStep, in snapshot: SnapshotResponse, treeSource: StaleFrameDetector.TreeSource,
                      phase: inout PhaseAccumulator) async throws -> (chosen: (element: ElementInfo, snapshot: SnapshotResponse)?, reason: String) {
        let first = try await observeHidden(step, in: snapshot, treeSource: treeSource, phase: &phase)
        defer { visibilityFailureThisStep = nil }
        guard first.hidden != nil else {
            return (nil, "no match was read as undrawn (visibility: .hidden; \(first.matchCount) match(es): \(first.drawnCount) drawn,"
                    + " \(first.undeterminedCount) could not be checked)")
        }
        if let confirmed = try await confirmedHidden(step, first: first, phase: &phase) { return (confirmed, "") }
        return (nil, "a match read as undrawn was not read as undrawn again on a retaken screen (visibility: .hidden)")
    }
}

/// `select` が掴む一致。`.empty` = 掴めなかったので空の要素を返す(ステップは緑)
enum SelectChoice {
    case use(ElementInfo, SnapshotResponse)
    case empty(StepOutcome)
}

extension StepExecutor {
    /// `select` の可視性の扱い(exist と同じ規律: 覆われた要素を掴んで値を読むと、画面に見えていない値でテストが通る)。
    /// `.any` は occlusionFlip の入口で素通り。`.hidden` は `selectHidden`
    func chooseSelectTarget(step: FlowStep, element: ElementInfo, snapshot: SnapshotResponse,
                            treeSource: StaleFrameDetector.TreeSource,
                            phase: inout PhaseAccumulator) async throws -> SelectChoice {
        if step.requiresHidden == true {
            // 探索は画面内へ送ってから「描かれていない」を求める = ほぼ必ず空(exist の .hidden と同じく断る)
            if step.direction != nil {
                return .empty(StepOutcome(status: .failed("select(visibility: .hidden) does not take scroll: — scroll first, then select")))
            }
            let hidden = try await selectHidden(step, in: snapshot, treeSource: treeSource, phase: &phase)
            if let chosen = hidden.chosen { return .use(chosen.element, chosen.snapshot) }
            resolvedElementThisStep = nil
            return .empty(StepOutcome(status: .passed, driverFallback: hidden.reason + ": returned an empty element"))
        }
        func flips(_ target: ElementInfo, _ tree: SnapshotResponse, _ treeSource: StaleFrameDetector.TreeSource, phase: inout PhaseAccumulator) async throws -> Bool {
            try await occlusionFlip(
                element: target, expectedText: target.label ?? step.locator?.label ?? "",
                elements: tree.elements, treeSource: treeSource, screen: tree.screen,
                keyboardShown: KeyboardWait.isShown(tree), keyboard: tree.keyboardFrame,
                looseMatch: false, perStepGuard: step.occlusionGuard,
                expectedIsUserText: step.locator?.label != nil, app: tree.sessionBundleID, phase: &phase) != nil
        }
        guard try await flips(element, snapshot, treeSource, phase: &phase) else { return .use(element, snapshot) }
        // **「見えない」と出た回だけ、木と絵を1回撮り直してから決める**(遷移の途中の1枚で決めていた = 速く返った tap の
        // 直後の select が固定領域のラベルを空にした・手元 4/16)。待ちの秒数は置かない(FM の応答を待つ間に遷移は終わっている)。
        // 撮り直しは1回だけ = 本当に見えない要素の select を締切まで待たせない。絵の控えも捨てる(捨てないと同じ1枚で同じ判定を繰り返す)
        invalidateScreenshotCache()
        if let retaken = try? await freshSnapshot(.afterOwnMove) {
            let retakenSource = StaleFrameDetector.TreeSource(ofMainDriver: retaken)
            // 触れない先頭の一致を替えて掴んだ回(`touchableSwap`)は、撮り直した木でも同じ替え方で引く。飛ばした一致は代わりにも採らない
            let resolvedAgain = LocatorResolver.resolve(step: step, in: retaken)
            let swap = touchableSwap(of: resolvedAgain, step: step, in: retaken)
            let again = swap?.match ?? resolvedAgain?.0
            // 撮り直しは「同じ状態の見え方」を確かめ直すだけ。状態(押せるか・ラベル・値・チェック)が変わっていたら画面が先へ
            // 進んだ = 後の状態を掴まない(骨組みの間に掴んだ行を、読み込みの終わった押せる行にすり替えて enabledIsFalse が赤だった =
            // E2EY-Android の 53 S0020・98b9e8314 の退行)
            // 撮り直しの間に一覧が流れて最初に掴んだ一致が触れない側へ移り、替え先が隣の行へずれた回は、掴んだ一致の状態で「先へ進んでいない」を確かめる
            let slidAway = swap.map { listSlidUnderRetake(element, skipped: $0.skipped, in: retaken) } ?? false
            if let again, slidAway || ElementCorrespondence.sameStateForRetake(element, again) {
                if try await !flips(again, retaken, retakenSource, phase: &phase) {
                    if slidAway { noteCodesThisStep.insert(.visibleOtherMatchSelected) }
                    return .use(again, retaken)
                }
                // 同じ状態の先頭の一致が2回続けて描かれていなかった(揺れではない)→ 同じセレクタの後ろの一致で描かれているもの
                // (exist と同じ `visibleOtherMatch`)。状態が変わった・先頭を引けない回は置き換えない(先へ進んだ画面の別の行を掴む)
                if let other = try await visibleOtherMatch(of: step, besides: again, in: retaken, treeSource: retakenSource,
                                                           expectedIsUserText: step.locator?.label != nil,
                                                           expectedText: { swap?.skipped.contains($0.ref) == true ? nil : $0.label ?? step.locator?.label ?? "" },
                                                           phase: &phase) {
                    return .use(other, retaken)
                }
            }
        }
        // **見えないときは失敗させず空要素を返す**(呼び出し側が `.text == nil` で分岐できる)。
        // exist(検証)と違い select は「掴む」操作なので、見えない事実は値で表す
        resolvedElementThisStep = nil
        notVisibleSelectionThisStep = element
        return .empty(StepOutcome(status: .passed, driverFallback: "not visible: returned an empty element"))
    }

    /// 最初に掴んだ一致が、撮り直した木でも同じ状態のまま、飛ばされた(触れない)側に居るか = 画面は先へ進まず、一覧が流れただけ。
    /// Compose は枠の外へ出た行の文字を消すので、枠の外に居て文字だけが消えた行は同じ状態と数える
    func listSlidUnderRetake(_ element: ElementInfo, skipped: Set<Int>, in retaken: SnapshotResponse) -> Bool {
        guard let now = ElementCorrespondence.sameElementMoved(element, in: retaken.elements), skipped.contains(now.ref) else { return false }
        if ElementCorrespondence.sameStateForRetake(element, now) { return true }
        return (now.label ?? "").isEmpty && now.enabled == element.enabled && now.checked == element.checked
            && ContainerGeometry.isOutsideContainer(now, in: retaken.elements, screen: retaken.screen)
    }
}
