// 条件判定(ifCanSelect / repeatWhileCanSelect)が使う割り込みの閉じ方の入口(`perform` を通らない経路)

extension StepExecutor {
    /// 閉じた割り込みの注記の文言(「A ×2, B」)。種類の違う割り込みを続けて閉じても、名前ごとの回数で言う
    var interruptClosedSummary: String? {
        guard !interruptClosedKeys.isEmpty else { return nil }
        var order: [String] = []
        for key in interruptClosedKeys where !order.contains(key) { order.append(key) }
        return order.map { key in
            let count = interruptClosedKeys.filter { $0 == key }.count
            return count > 1 ? "\(key) ×\(count)" : key
        }.joined(separator: ", ")
    }

    /// `perform` を通らない条件判定(`ifCanSelect` / `repeatWhileCanSelect`)が
    /// **判定1回を1ステップとして**扱うための起点。呼ばないと直前のステップの回数を引き継ぎ、
    /// 上限に達していると1回も閉じられない
    public func beginInterruptionScope() { resetInterruptScope() }

    /// 閉じた割り込みと、閉じた**後**の画面。閉じていなければ nil
    public struct InterruptDismissal: Sendable {
        /// 検出セレクタの要約(ステップの注記に出す文言と同じもの)
        public let key: String
        /// このスコープで閉じた回数。0 = 押す前に自分で消えた(木だけ新しい)
        public let count: Int
        /// 注記に出す文言(perform 経路と同じ `interruptClosedSummary`。閉じていなければ key)
        public let summary: String
        /// 整定を待って撮り直した木
        public let snapshot: SnapshotResponse
    }

    /// 宣言された割り込みが写っていれば閉じて、整定後の木を返す(`dismissInterruption` と同じ実装)。
    /// **条件判定から使う** —— 覆いを閉じずに不成立を確定すると、分岐が黙って飛ぶ
    /// (受け手報告。失敗ではなく**誤った経路**として現れるので気付けない)。
    /// 宣言が無ければ何もしない = コストゼロ
    public func dismissDeclaredInterruption(in snapshot: SnapshotResponse) async -> InterruptDismissal? {
        guard !interruptHandlers.isEmpty else { return nil }
        var current = snapshot
        var phase = PhaseAccumulator()
        let before = interruptDismissalTotal
        try? await dismissInterruption(in: &current, phase: &phase)
        let closed = interruptDismissalTotal > before
        guard let key = closed ? lastDismissedInterrupt : interruptHandlers.first(where: {
            goneInterruptionKeys.contains($0.key) && $0.matchDetect(in: snapshot) != nil && $0.matchDetect(in: current) == nil
        })?.key else { return nil }
        current = (try? await untruncated(current, bypassingCache: driver.supportsCacheBypass)) ?? current
        return InterruptDismissal(key: key, count: closed ? interruptDismissalTotal : 0,
                                  summary: (closed ? interruptClosedSummary : nil) ?? key, snapshot: current)
    }

    /// 宣言された割り込みがこの木に写っていて、閉じるボタンもあるか(照合だけ。木は読まない・押さない)。
    /// 直前のステップで、押しても閉じなかった・届いたか分からない相手が居たら false(押し足さない。DR-136)
    public func canCloseDeclaredInterruption(in snapshot: SnapshotResponse) -> Bool {
        !handlersSuppressed && !interruptStuck && interruptDismissUncertain == nil && interruptLeftOpen == nil && interruptHandlers.contains { $0.matchDetect(in: snapshot) != nil && $0.matchDismiss(in: snapshot) != nil }
    }

    /// **ステップの外で対象を確かめる呼び手(ft_batch の ref)が、断られた後に**宣言された割り込みを閉じる(確かめ直すため)。覆われたままでは
    /// 対象が木に無く、別のアプリのダイアログ(Android の許可)なら前面のアプリも違って見える。`onPressed` は押すたびに押した時点で呼ぶ。
    /// 動いた相手・読めない窓は閉じずに返す(呼び手の確かめが今の画面で断る)。**届いたか分からない押しは投げる**(DR-136。
    /// 続けるとステップの入口が回数を戻し、同じボタンを押し直す)。宣言が無ければ木も読まない
    public func closeDeclaredInterruptionsBeforeResolving(onPressed: @escaping (String) -> Void) async throws {
        guard !interruptHandlers.isEmpty else { return }
        resetInterruptScope()
        onInterruptionPressed = onPressed
        defer {
            onInterruptionPressed = nil
            keepsInterruptScopeOnce = interruptStuck
        }
        var phase = PhaseAccumulator()
        do {
            var snapshot = try await freshSnapshot(.afterOwnMove)
            if snapshot.truncatedCount > 0, !SnapshotTruncation.isAtCeiling(snapshot) {
                // 間引かれた木では、割り込みが「無い」と言えない。`retakenAtElementLimitCeiling` は使わない(中で閉じるので下の門より先に押す)
                elementLimitCeilingLatchedThisStep = true
                snapshot = try await freshSnapshot(.afterOwnMove)
            }
            // 続けて出る2枚目・別の宣言の相手も閉じる(消えない相手は上限に達した扱いで飛ばす)。回数は宣言ごとの上限(InterruptDismissalLimit)が抑える
            while true {
                // 落ちたアプリの後ろに出た別のアプリのボタンは押さない(ステップの入口と同じ門。断りは呼び手の確かめが言う)
                guard await appGoneFailure(owner: snapshot.sessionBundleID) == nil else { return }
                let before = interruptDismissalTotal
                try await dismissInterruption(in: &snapshot, phase: &phase)
                guard interruptDismissalTotal > before else { return }
            }
        } catch where DriverError.isNoReadableWindow(error) || DriverError.isRetryableStaleRef(error) {}
    }

    /// 置き換えの消去の後、**まだ1文字も送っていない間に**消した欄が木に無いとき、宣言された割り込みが覆っていれば閉じて、撃つ側の
    /// ドライバで撮り直した木を返す(nil = 覆っていない・閉じられなかった)。打鍵を送った後には呼ばない(DR-136)。
    /// `tree` = 撃つ側の最後の木。押すのは主ドライバなので、撃つ側が別(`actingIsPrimary` = false)なら主の木を読む
    func treeAfterClosingInterruptionOverClearedField(_ tree: SnapshotResponse, actingDriver: any AppDriver, actingIsPrimary: Bool,
                                                      phase: inout PhaseAccumulator) async throws -> SnapshotResponse? {
        guard !interruptHandlers.isEmpty else { return nil }
        var seen = actingIsPrimary ? tree : try await freshSnapshot(.afterOwnMove)
        func covered() -> Bool { interruptHandlers.contains { $0.matchDetect(in: seen) != nil } }
        guard covered() else { return nil }
        let closedBefore = interruptDismissalTotal
        // 続けて出る2枚目も閉じる。回数は宣言ごとの上限(InterruptDismissalLimit)が抑える
        while true {
            let before = interruptDismissalTotal
            try await dismissInterruption(in: &seen, phase: &phase)
            guard interruptDismissalTotal > before, covered() else { break }
        }
        guard interruptDismissalTotal > closedBefore || !covered() else { return nil }
        return try await readActing(actingDriver, bypassingCache: actingDriver.supportsCacheBypass, phase: &phase)
    }

    /// 欄を指定しない入力(type / clearInput / pressEnter)の前に、宣言された割り込みを閉じる。欄を指定する手は対象の解決が
    /// 木を読むときに閉じるが、この3つは焦点の欄へ直に送るので、Android のブリッジは割り込みの前で焦点を4秒待って 409 で断る。
    /// - **入力を受ける欄が見えていれば閉じない**(焦点を申告する入力欄、またはキーボードと入力欄の両方)。そのまま送れば届く。焦点を奪わない
    ///   バナーを先に閉じると、そのタップが焦点を外して通っていた入力を落とす。入力欄でない要素(WebView・一覧・ダイアログのボタン)の
    ///   焦点では判断しない。キーボードだけが見えて欄が木に無いときは閉じる(許可のダイアログの後ろにキーボードが残る形と見分けられない)
    /// - 割り込みは直前のタップから遅れて出る(Google マップの許可で観測)ので、**欄もキーボードも無い間だけ** `FocusWait` の上限まで見続ける。
    ///   欄があるのに焦点を申告しない木(容器に id が付く Android・Flutter 等)では待たない
    /// - **木を読めない・閉じるボタンが動いた(stale-ref)失敗を外へ出さない**(この3つは元々木を読まずに送れる)。期限まで読み直し、
    ///   だめなら入力へ進む。stale-ref を投げるとステップごとやり直され、入口が捨てた「直前に触った欄」(lastFieldTouchTarget)が
    ///   戻らずに別の欄へ作用しうる
    /// - 宣言が無ければ木も読まない = コストゼロ
    /// `afterRefusal` = 送った入力が断られた後。割り込みが出るのを待たず(読めた木に無ければすぐ返る)、焦点を申告する欄だけを
    /// 「届く」と読む(キーボードと欄が見えていても断られたので、その2つでは判断しない)
    func dismissInterruptionBeforeFocusedInput(phase: inout PhaseAccumulator, afterRefusal: Bool = false) async throws {
        guard !interruptHandlers.isEmpty else { return }
        let clock = ContinuousClock()
        var deadline = clock.now + .seconds(FocusWait.waitSeconds)
        while true {
            let closedBefore = interruptDismissalTotal
            do {
                var snapshot = try await readBeforeFocusedInput(phase: &phase)
                if snapshot.truncatedCount > 0, !SnapshotTruncation.isAtCeiling(snapshot) {
                    // 間引かれた木では、欄も割り込みも「無い」と言えない。以後このステップは上限を上げて読む
                    elementLimitCeilingLatchedThisStep = true
                    snapshot = try await readBeforeFocusedInput(phase: &phase)
                }
                let fields = snapshot.elements.filter(TypeReadback.isTextInput)
                let keyboardShown = KeyboardWait.isShown(snapshot)
                if fields.contains(where: { $0.focused == true }) || (!afterRefusal && keyboardShown && !fields.isEmpty) { return }
                try await dismissInterruption(in: &snapshot, phase: &phase)
                if interruptDismissalTotal == closedBefore,
                   afterRefusal || handlersSuppressed || interruptStuck || keyboardShown || !fields.isEmpty { return }
            } catch where DriverError.isNoReadableWindow(error) || DriverError.isRetryableStaleRef(error) {}
            if interruptDismissalTotal > closedBefore {
                // 続けて出る2枚目(Android の許可)と、ほかの宣言も閉じる。回数は宣言ごとの上限(InterruptDismissalLimit)が抑える
                guard !interruptHandlers.isEmpty else { return }
                deadline = clock.now + .seconds(FocusWait.waitSeconds)
                continue
            }
            guard clock.now < deadline else { return }
            let waitStart = clock.now
            try await Task.sleep(for: .seconds(FocusWait.pollSeconds))
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
        }
    }

    /// 欄を指定しない入力を、宣言された割り込みを見張りながら送る。上の見張りが「欄に焦点がある」と読んでから欄へ届くまでの間
    /// (Android の実測で約0.6秒)に割り込みが出ると、ブリッジは欄を失って断る。**欄へ何も送らずに断ったとブリッジが確定した
    /// ときだけ**(`FocusedInputProbe`)、割り込みを閉じて送り直す(DR-380。DR-136 の「届いていないと確定した」の側)。
    /// - 1回目は焦点の待ちを `FocusWait` で切り上げる(出ている割り込みの前で上限まで待たない)。閉じるものが無ければ、ブリッジの
    ///   上限まで待つ送りを1回 = 宣言の無いときと同じ結果。`waitsForFocus` = false(待たずに断る pressEnter)は最初からこちら
    /// - 送り直しは1つ閉じるたびに1回 = 回数は宣言ごとの上限(`InterruptDismissalLimit`)が抑える
    /// - この理由を返すのは Android のブリッジだけ
    func sendingToFocusedField(waitsForFocus: Bool = true, phase: inout PhaseAccumulator,
                               _ send: (inout PhaseAccumulator) async throws -> StepOutcome) async throws -> StepOutcome {
        try await dismissInterruptionBeforeFocusedInput(phase: &phase)
        var cutsWaitShort = waitsForFocus
        while true {
            guard isAndroid, !interruptHandlers.isEmpty, !handlersSuppressed else { return try await send(&phase) }
            let probe = FocusedInputProbe(focusWaitMs: cutsWaitShort ? Int(FocusWait.waitSeconds * 1000) : nil)
            let codesBefore = noteCodesThisStep
            let result: Result<StepOutcome, Error>
            do {
                result = .success(try await FocusedInputProbe.$current.withValue(probe) { try await send(&phase) })
            } catch { result = .failure(error) }
            guard probe.nothingWasSent else { return try result.get() }
            // 断られても通ることがある(消去の拒否の後に、欄が空だと読めた回)
            if case .success(let outcome) = result {
                guard case .failed = outcome.status else { return outcome }
            }
            let codesOfRefused = noteCodesThisStep.subtracting(codesBefore)
            let closedBefore = interruptDismissalTotal
            try await dismissInterruptionBeforeFocusedInput(phase: &phase, afterRefusal: true)
            if interruptDismissalTotal > closedBefore {
                cutsWaitShort = waitsForFocus
                resentRefusedInputThisStep = true
            } else {
                guard cutsWaitShort else { return try result.get() }
                cutsWaitShort = false
            }
            // 送らなかった回が立てた注記(前面が別のアプリだった・消去を確かめられなかった)を、送り直した回へ持ち越さない
            noteCodesThisStep.subtract(codesOfRefused)
        }
    }

    private func readBeforeFocusedInput(phase: inout PhaseAccumulator) async throws -> SnapshotResponse {
        // Android は撮る前に頼んだ木にだけキーボードの表示を載せる(awaitFocusBeforeKeyInput と同じ)
        driver.captureKeyboardStateOnNextSnapshot()
        let clock = ContinuousClock()
        let start = clock.now
        defer { phase.snapshotMs += DurationConversion.milliseconds(clock.now - start) }
        return try await freshSnapshot(.afterOwnMove)
    }
}
