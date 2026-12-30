// FTRuntime+CanSelect.swift
// 分岐評価 canSelect(記録のみ・実行しない)。状態は FTRuntime.swift の FTDriveCore が持つ
import Foundation
import FTCore

extension FTDriveCore {
    /// 分岐の条件の失敗文「cannot decide <subject>」の語(文言は呼び手ごと)
    private static let branchConditionAbsenceSubject = "the branch condition"

    /// 分岐評価(記録のみ、実行はしない): セレクタが現在画面で解決できるか。
    /// waitSeconds: 0 = 即時1回判定(repeat-while が最低1回は回る契約は変えない)
    func canSelect(_ selector: FTSelector, waitSeconds: Double) -> CanSelectOutcome {
        // dry-run では成立側を列挙する(`.ifElse` 側は FTBranch が dry-run のときだけ併せて列挙する)
        if dryRun { return CanSelectOutcome(found: true, dismissed: nil) }
        if scenarioAborted { return CanSelectOutcome(found: false, dismissed: nil) }
        let step = FlowStep(locator: selector.primary,
                            fallbacks: selector.fallbacks.isEmpty ? nil : selector.fallbacks)
        let executor = self.executor
        // スイッチャー・背面の間は読まずに断る(読むと inactive のアプリの木で分岐を決める = StepExecutor.appLeftRefusal)
        // 待ちは waitSeconds(前面へ戻る途中を断らない)
        var gateStep = step
        gateStep.timeout = waitSeconds
        if let refusal = FTSync.run({ await executor.appLeftRefusal(step: gateStep) }) ?? nil {
            return CanSelectOutcome(found: false, dismissed: nil,
                                    unread: SnapshotReadFailure(reason: refusal.message, kind: refusal.kind))
        }
        // 判定1回 = 1ステップとして数え直す(直前のステップの回数を引き継がない)
        executor.beginInterruptionScope()
        var dismissed: String?
        // 直近の主ドライバの読みが失敗していればその事実。読めれば nil に戻る
        // (途中の一過性の失敗は、後の読みが成功すれば不成立の根拠に影響しない)
        var unread: SnapshotReadFailure?
        /// `unread` の元のエラー(投げられた読みの失敗だけ)。前面の照会は不成立と決まった後に1回だけ(`namingUnreadableAppInFront`)
        var unreadError: Error?
        // 最後に読めた主ドライバの木(要素が無かったとき、notExist と同じ材料で「判定できない」か「層の裏」かを言う)
        var lastPrimary: SnapshotResponse?
        // アプリのプロセスが居ないのに読んだ木が別のアプリのもの(Android のクラッシュ・外からの停止): その木で分岐を決めない
        // (検証・操作と同じ AppProcessGone。ランチャーの文字で成立・`#id` が不成立で「セレクタが古い」の集計に数えられた = DR-317)
        var appGone = false
        // 成立は「一度も解決しなかった id」の台帳にも解決として残す(perform を通らないので、残さないと前後の notExist に綴りの提案が付く)
        func matches(_ snapshot: SnapshotResponse) -> Bool {
            guard let (_, usedFallback) = LocatorResolver.resolve(step: step, in: snapshot, strictForAssert: true) else { return false }
            trackIDResolution(step: step, status: usedFallback.map { StepResult.Status.passedViaFallback($0) } ?? .passed,
                              description: selector.text, behindModal: false)
            return true
        }
        func readPrimary() -> SnapshotResponse? {
            unreadError = nil
            switch FTSync.runThrowing({ try await executor.conditionSnapshot(for: step) }) {  // 画面を動かした直後の1読みは迂回
            case .success(let snapshot):
                if let gone = FTSync.run({ await executor.appGoneFailure(owner: snapshot.sessionBundleID) }) ?? nil {
                    appGone = true
                    unread = SnapshotReadFailure(reason: gone, kind: nil, isDecision: true)
                    return nil
                }
                unread = nil
                lastPrimary = snapshot
                return snapshot
            case .failure(let raw):
                // 背面で止まったアプリへの不達は、その事実を付けてから仕分ける(StepExecutor.attributingBackgroundedApp)
                let error = FTSync.run({ await executor.attributingBackgroundedApp(raw) }) ?? raw
                unreadError = error
                unread = SnapshotReadFailure(reason: error.localizedDescription,
                                             kind: StepFailureKind.of(thrown: error))
                return nil
            case nil:
                unread = SnapshotReadFailure(
                    reason: "the screen could not be read: the snapshot timed out (\(Int(FTSync.commandTimeout))s)",
                    kind: .timeout)
                return nil
            }
        }
        func result(_ found: Bool) -> CanSelectOutcome {
            // Android でシナリオが止めたままなら、前面(ランチャー等)の木で読めた「無い」も止めた事実で説明する: 注記を付け、
            // 「セレクタが古い」の集計に数えない(`stoppedByScenario`)。読めた木が対象アプリのものなら探している要素が在れば found で来る
            if !found, unread == nil, platform == "android", appStoppedByScenario {
                return CanSelectOutcome(found: false, dismissed: dismissed, unread: nil, stoppedByScenario: true,
                                        stoppedCommand: appStoppedCommand)
            }
            // 意図して止めたアプリの読み失敗(接続拒否・「動いていない」)は、不成立の根拠にしてよい「無い」。
            // 型で絞る(driverUnreachable / driverError。timeout など別の失敗は止めた事実では説明できないので従来どおり)
            if !found, let unread, appStoppedByScenario,
               unread.kind == .driverUnreachable || unread.kind == .appNotRunning || unread.kind == .driverError
                || unread.kind == .appStoppedBySession {
                return CanSelectOutcome(found: false, dismissed: dismissed, unread: nil, stoppedByScenario: true,
                                        stoppedCommand: appStoppedCommand)
            }
            if !found, let failure = unread, let error = unreadError {
                let reason = FTSync.run({ await executor.namingUnreadableAppInFront(failure.reason, error: error) }) ?? failure.reason
                return CanSelectOutcome(found: false, dismissed: dismissed,
                                        unread: SnapshotReadFailure(reason: reason, kind: failure.kind))
            }
            if found || unread != nil { return CanSelectOutcome(found: found, dismissed: dismissed, unread: found ? nil : unread) }
            let onOtherApp: StepNote? = !appStoppedByScenario && executor.otherAppInFront(lastPrimary) != nil
                ? .absenceCheckedOnAnotherApp : nil
            // 「無い」と言う前に、notExist と同じ材料で見る(木が空なら判定できない = 赤・層の裏なら不成立のまま注記)
            // シナリオが止めたアプリは空の木の判定(DR-286)をしない = 従来の不成立のまま
            if !appStoppedByScenario, let last = lastPrimary,
               let reading = FTSync.run({ await executor.branchAbsenceReading(snapshot: last, step: step, subject: Self.branchConditionAbsenceSubject) }) {
                if let undecidable = reading.undecidable {
                    return CanSelectOutcome(found: false, dismissed: dismissed,
                                            unread: SnapshotReadFailure(reason: undecidable, kind: nil, isDecision: true))
                }
                return CanSelectOutcome(found: false, dismissed: dismissed, unread: nil, behindModal: reading.behindModal,
                                        onOtherApp: onOtherApp)
            }
            return CanSelectOutcome(found: found, dismissed: dismissed, unread: nil, onOtherApp: onOtherApp)
        }
        let deadline = Date().addingTimeInterval(waitSeconds)
        let foundWhilePolling: Bool = IdleAllowance.during(seconds: waitSeconds) {
            repeat {
                let snapshot = readPrimary()
                if appGone { return false }  // 待っても戻らない(起こし直すのはシナリオ)
                if let snapshot,
                   matches(snapshot) {
                    return true
                }
                // **宣言された割り込みが覆っていたら閉じて見直す**(受け手報告)。
                // 覆われた要素は木から落ちるので、閉じずに不成立を確定すると**分岐が黙って飛ぶ** ——
                // 失敗ではなく誤った経路として現れるため、注記が無いと気付けない。
                // **撮り足さない**: いま撮った木で照合するだけなので、宣言が無ければコストゼロ
                if let snapshot,
                   let closed = FTSync.run({ await executor.dismissDeclaredInterruption(in: snapshot) }) ?? nil {
                    if closed.count > 0 { dismissed = closed.summary }  // 0 = 押す前に自分で消えた
                    lastPrimary = closed.snapshot  // 「無い」の読み(branchAbsenceReading)は閉じた直後の木で判定する(閉じる前の木は覆いが残っている)
                    if matches(closed.snapshot) {
                        return true
                    }
                }
                // サブ秒の待ちが 0.5 秒刻みに丸められないよう、残り時間と 0.25 秒の小さい方で待つ
                let remaining = deadline.timeIntervalSinceNow
                if remaining > 0 {
                    Thread.sleep(forTimeInterval: min(remaining, 0.25))
                }
            } while Date() < deadline
            return false
        }
        if foundWhilePolling { return result(true) }
        if appGone { return result(false) }
        // 閉じるタップが届いたか分からないまま失敗した(撃ち直さない)。覆いが残っているかもしれないので「無い」と言わない
        if let uncertain = executor.interruptDismissUncertain {
            return CanSelectOutcome(found: false, dismissed: dismissed, unread: SnapshotReadFailure(
                reason: "the interruption \(uncertain.key) covered the screen and the tap to close it failed without knowing"
                    + " whether it reached the app (\(uncertain.error)); it was not sent again, so whether the selector is absent"
                    + " cannot be decided", kind: nil, isDecision: true))
        }
        if let left = executor.interruptionLeftOpen(in: lastPrimary) {
            return CanSelectOutcome(found: false, dismissed: dismissed, unread: SnapshotReadFailure(
                reason: "the interruption \(left.key) covers the screen and its close button could not be pressed"
                    + " (\(left.error)); nothing was sent, so whether the selector is absent cannot be decided",
                kind: nil, isDecision: true))
        }
        // 木が空のまま「無い」と言わない(起動直後の木は空で来ることがある)。notExist と同じ上限(defaultTimeout)まで読み直す
        if !appStoppedByScenario, let last = lastPrimary, EmptyTreeAbsence.isAwaitingRead(last) {  // 止めたアプリの空の木は待たない(DR-286 の対象外)
            let emptyDeadline = Date().addingTimeInterval(executor.emptyTreeRereadSeconds)
            while Date() < emptyDeadline, let snapshot = readPrimary(), EmptyTreeAbsence.isAwaitingRead(snapshot) {
                Thread.sleep(forTimeInterval: min(max(0, emptyDeadline.timeIntervalSinceNow), 0.25))
            }
            if let snapshot = lastPrimary, unread == nil,
               matches(snapshot) { return result(true) }
        }
        // **「無い」を確定する側で fallbackDriver を1回だけ照会する**。
        // inapp-boost モードでは SpringBoard のダイアログ(位置情報・通知の許可)が primary の snapshot に
        // 映らないので、ここを通さないと `ifCanSelect("許可")` が**原理的に成立しない** ——
        // tap(StepExecutor+Actions)と exist(同+Assert)は既に照会しているのに、
        // **docs が勧めていた ifCanSelect だけが唯一届かない書き方**だった(受け手報告)。
        // 規律は notExists の照会と同じ: **不成立が確定した1回だけ**払う(毎周回だと
        // springboard 再session の数百 ms が待ちを支配する)
        guard let fb = executor.fallbackDriver,
              let fsnap = FTSync.run({ try? await fb.snapshot() }) ?? nil else { return result(false) }
        if matches(fsnap) {
            return result(true)
        }
        // **どちらにも無いなら、システム許可アラートが被さっていないかを見る**。
        // 閉じたら primary を1枚撮り直して見直す —— 閉じる前の答え(不成立)をそのまま返すと、
        // **`ifCanSelect` のガード列がアラートの上を素通りして全部 not met になる**。
        // one-shot のガードは窓が過ぎたら戻ってこないので、後続の exist 系で自動押下が効いた頃には
        // 手遅れになる(受け手が実際に踏んだ形。Warmup のオンボーディング列が全滅した)。
        // **要求された要素が解決できたときはここへ来ない** = シナリオ自身のアラート操作は奪わない
        // 押したばかりのアラートが閉じる途中だった回は、閉じ終わるのを待った分だけ手元の木が古い。撮り直してもう1回だけ見る
        let wasClosing = executor.pressedAlertStillClosing != nil
        var pressed = FTSync.run({ await executor.dismissSystemAlert(in: fsnap, via: fb) }) ?? nil
        if pressed == nil, wasClosing, let again = FTSync.run({ try? await fb.snapshot() }) ?? nil {
            if matches(again) { return result(true) }
            pressed = FTSync.run({ await executor.dismissSystemAlert(in: again, via: fb) }) ?? nil
        }
        // 押した手が届いたか分からない(押し直さない)。閉じたと言えなければ「無い」と言わない(割り込みの interruptDismissUncertain と同じ)
        let pressUncertain = executor.uncertainAlertPress != nil
        let stillInFront = pressUncertain ? FTSync.run({ await executor.uncertainAlertStillInFront(via: fb) }) ?? nil : nil
        guard pressed != nil || wasClosing || pressUncertain else { return result(false) }
        guard let after = readPrimary() else { return result(false) }
        if matches(after) { return result(true) }
        guard let stillInFront else { return result(false) }
        return CanSelectOutcome(found: false, dismissed: dismissed, unread: SnapshotReadFailure(
            reason: stillInFront + ", so whether the selector is absent cannot be decided", kind: nil, isDecision: true))
    }
}
