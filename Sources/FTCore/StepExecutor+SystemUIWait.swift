// StepExecutor+SystemUIWait.swift
// 操作の前の待ち(システム UI の被さり・アラートの除去・有効になるまで・打鍵先の焦点の取り直し)

import Foundation

extension StepExecutor {
    /// **OS のシステム UI が被さっている間は操作させない**(`FTCore.SystemUIGate`)。
    /// 戻り値 nil = 進んでよい / 非 nil = そのままステップの結果にする(失敗)。
    ///
    /// in-app の注入は OS のイベント経路を通らないので、覆われていても届いてしまう
    /// (= 人手では不可能な操作)。判定は XCUITest ランナーの `GET /systemalert` だけを見る
    /// (**約 73ms**。木を全部撮る 185ms は毎ステップ払えない。`applicationState` は
    /// 端末で割れて使えなかった —— SystemUIGate の doc)。
    ///
    /// 順序は3つ。**今の挙動を包含する**ように並べてある:
    ///   ① 対象が fallback(SpringBoard)の木でだけ解決できる → 何もしない
    ///      = シナリオ自身がそのアラートを操作している。下のドライバ切替がそのまま拾う。
    ///      裏のアプリの木でも解決できるときは `frontAlertTarget(of:…)` が分ける(アプリの木で先に解けて裏を押すため)
    ///   ② 登録済みの `iosAlertHandler` で閉じられる → 閉じて木を取り直す
    ///   ③ どちらでもない → **撃たずに待つ**。消えたら進み、待ち切れなければ失敗
    ///
    /// 予算はステップの `timeout`、無ければ既定の待ち(**新しい数字は作らない**。
    /// `waitUntilEnabledOutcome` と同じ規律)。
    ///
    /// **`iosAlertHandler` の登録が残っているときだけ働く**。
    /// アラートが出る操作は書き手が知っているので直前に登録でき、**登録の無い実行に
    /// 1往復(約 73ms)も払わせない**。登録があるのに一致するボタンが無いときは③で止める ——
    /// 登録は「次にアラートが出る」という予告でもあるため。
    /// fallback(XCUITest ランナー)が無い構成も同様に何もしない。
    ///
    /// **登録は `times` 枚押したら台帳から外れる**。全部外れたら以後この関数は即 nil を返す = 監視の解除。
    /// **アラートは重なり得る**ので、閉じたあとは戻らずに**もう一度確かめてから**進む
    func waitOutSystemUI(step: FlowStep,
                         phase: inout PhaseAccumulator) async throws -> StepResult.Status? {
        guard systemAlertWatchlist.isWatching, let fb = fallbackDriver else { return nil }
        let clock = ContinuousClock()
        var start = clock.now
        var probe = await probeSystemAlert(fb, phase: &phase)
        // 届いたか分からない押しが残る間は、照会が失敗した回を「覆われていない」と読まない(答えが来れば probeSystemAlert が印を外す)
        guard SystemUIGate.isCovered(probe) || uncertainAlertPress != nil else { return nil }
        systemUICoveredThisStep = true

        // このステップで最後に押したアラートの題名(押した直後は閉じる途中の同じアラートがまだ読める)。直前の ifCanSelect が押した分も含む
        var pressedTitle = pressedAlertStillClosing?.title
        var budget = AlertGateBudget(deadline: clock.now.advanced(by: .seconds(step.timeout ?? tunables.defaultTimeout)),
                                     window: alertClosingWindow)
        if let uncertain = uncertainAlertPress { budget.noteUncertainPress(at: uncertain.at) }   // `waitSeconds: 0` でも閉じ終わるのを見る
        budget.note(front: probe, afterPress: pressedTitle != nil, now: clock.now)
        var backoff = PollBackoff()
        var covering = SystemUIGate.describeCovering(probe)
        // **最後に読めたボタンの並び**を持ち回る(失敗の言い分に実際の名前を出すため。
        // 読めた回のものを残す = 消えかけの1枚で空になっても直前の観測を捨てない)
        var actualButtons = probe?.buttons ?? []
        // 最後に読めた前面のアラートの題名(`covering` は題名が無いとボタンの並びになるので、題名の比較には使わない)
        var frontTitle = probe?.title
        // `probe` が直近の照会の答えか(聞けずに前の答えを保った回は、もう前面に無いアラートかもしれない = 即失敗の根拠にしない)
        var frontIsFresh = true
        while true {
            // **予算は毎周確かめる**(②で閉じ続けられる限り回るので、③だけに置くと
            // 「閉じても消えない」画面で無限に回る ——
            // 変異テストで実際にハングして見つけた。消費が有限なのは偶然の歯止めであって設計ではない)
            guard clock.now < budget.deadline else {
                return failed(.systemUICovered,
                              await alertGateFailureMessage(covering: covering, actualButtons: actualButtons,
                                                            frontTitle: frontTitle, pressedTitle: pressedTitle))
            }
            start = clock.now
            let fsnap = try await fb.snapshot()
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            // ① シナリオ自身がアラートを操作している
            frontAlertTarget = await self.frontAlertTarget(of: step, alertTree: fsnap, probe: probe, phase: &phase)
            switch frontAlertTarget {
            case .alertOnly: return nil
            // 登録が閉じるアラートは登録どおりに閉じ(②)、直前に押したアラートは閉じ終わるのを待って(③)からアプリの側を撃つ
            case .buttonOverTwin(_, let title):
                let ruleCloses = !handlersSuppressed && uncertainAlertPress == nil && systemAlertWatchlist.buttonToTap(in: fsnap.elements, screen: fsnap.screen) != nil
                if !ruleCloses, title == nil || pressedAlertStillClosing?.title != title { return nil }
                frontAlertTarget = .none
            case .none: break
            }
            // ② 宣言があれば閉じる。**閉じたら戻らずに確かめ直す** —— 権限アラートは
            //    重なることがあり(位置情報の直後に通知など)、1枚閉じただけで進むと
            //    2枚目に覆われたまま撃つことになる
            if await dismissSystemAlert(in: fsnap, via: fb, until: budget.deadline) != nil {
                pressedTitle = lastPressedAlert?.title
                noteCodesThisStep.insert(.waitedForSystemUI)
                let read = await probeSystemAlert(fb, phase: &phase)
                frontIsFresh = read != nil
                probe = SystemUIGate.frontAfter(read, last: probe, pressedTitle: pressedTitle)
                covering = SystemUIGate.describeCovering(probe) ?? covering
                if let probe { frontTitle = probe.title }
                if let read = probe?.buttons, !read.isEmpty { actualButtons = read }
                budget.note(front: probe, afterPress: true, now: clock.now)
                if !SystemUIGate.isCovered(probe) { return nil }
                continue   // 次の1枚を同じ順序で扱う
            }
            if let uncertain = uncertainAlertPress {
                budget.noteUncertainPress(at: uncertain.at)
                noteCodesThisStep.insert(.waitedForSystemUI)
            }
            if uncertainPressSettledThisStep { pressedTitle = lastPressedAlert?.title }
            // 1枚押した後に、残りの登録のどれも閉じない別の題名のアラートが前面なら、待っても閉じるものが無い(Apple マップの
            // 初回起動 = 位置情報の次に連絡先。5 秒を丸ごと待ってから落ちていた)。題名が同じ・読めないうちは、押したアラートが
            // 閉じる途中かもしれないので待つ
            if frontIsFresh, let pressedTitle, let probe, let title = probe.title, !title.isEmpty, title != pressedTitle, !probe.buttons.isEmpty,
               !systemAlertWatchlist.rules.contains(where: { SystemAlertDismissal.ruleApplies($0, to: probe) }) {
                return failed(.systemUICovered,
                              await alertGateFailureMessage(covering: covering, actualButtons: actualButtons,
                                                            frontTitle: frontTitle, pressedTitle: pressedTitle))
            }
            // ③ 撃たずに待つ(予算の確認はループ先頭)
            start = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - start)
            let read = await probeSystemAlert(fb, phase: &phase)
            frontIsFresh = read != nil
            probe = SystemUIGate.frontAfter(read, last: probe, pressedTitle: pressedTitle)
            covering = SystemUIGate.describeCovering(probe) ?? covering
            if let probe { frontTitle = probe.title }
            if let read = probe?.buttons, !read.isEmpty { actualButtons = read }
            budget.note(front: probe, afterPress: pressedTitle != nil || uncertainAlertPress != nil, now: clock.now)
            if !SystemUIGate.isCovered(probe), uncertainAlertPress == nil {
                noteCodesThisStep.insert(.waitedForSystemUI)
                return nil
            }
        }
    }

    /// `FlowStep` を通らない XCUITest の操作(home() / back() / appSwitcher() / tapAppIcon())の前の門。`tap` と同じ
    /// `waitOutSystemUI` = 登録のボタンだけを押す・登録が無ければ何も聞かない。nil = 撃ってよい(操作はまだ送っていない)
    public func registeredAlertRefusalBeforeDirectOperation(action: String) async throws
        -> (message: String, kind: StepFailureKind)? {
        lastAlertPressFailure = nil   // ステップの入口を通らないので、前のステップの控えを持ち越さない
        uncertainPressSettledThisStep = false
        var phase = PhaseAccumulator()
        guard case .failed(let message)? = try await waitOutSystemUI(step: FlowStep(action: action), phase: &phase)
        else { return nil }
        return (message, .systemUICovered)
    }

    /// **fallback の木にシステム許可アラートが居たら、登録(iosAlertHandler)のボタンを押す**。
    /// 戻り値 = 押したラベル(nil = 押していない)。呼び出し側は木を取り直して解決をやり直す。
    ///
    /// 呼ぶのは「**要求された要素が primary でも fallback でも解決できなかった**」ときだけ ——
    /// 解決できているなら、シナリオ自身がそのアラートを操作しようとしている(`tap("許可")` /
    /// `ifCanSelect("許可")`)ので、自動処理が横から奪ってはいけない。
    /// 判断は FTCore.SystemAlertDismissal の1箇所(推測しない理由もそこ)。
    ///
    /// どれを押すか・押した後の台帳からの除去は **台帳(`SystemAlertWatchlist`)が全部持つ**。
    /// ここは選定 → タップ → 確定記録の順序だけ: タップは失敗し得るので、押せたと確定してから
    /// 記録する。押し続けても終わらない画面は `waitOutSystemUI` の予算が打ち切る
    @discardableResult
    public func dismissSystemAlert(in snapshot: SnapshotResponse,
                                   via fallback: AppDriver, until deadline: ContinuousClock.Instant? = nil) async -> String? {
        // 抑止中(suppressHandler / disableHandler)は押さない。覆われている事実は変わらないので門の判断は呼び手に残す
        guard !handlersSuppressed else {
            if systemAlertWatchlist.buttonToTap(in: snapshot.elements, screen: snapshot.screen) != nil { suppressedInterruptionSeenThisStep = true }
            lastAlertPressFailure = nil
            return nil
        }
        if let uncertain = uncertainAlertPress {
            settleUncertainAlertPress(tree: snapshot)
            guard uncertainAlertPress == nil else {
                lastAlertPressFailure = uncertain.failure
                return nil
            }
        }
        guard let snapshot = await treeAfterPressedAlertCloses(snapshot, via: fallback, until: deadline) else {
            lastAlertPressFailure = nil
            return nil
        }
        guard let (button, index, alert) = systemAlertWatchlist.buttonToTap(in: snapshot.elements, screen: snapshot.screen),
              let label = button.label else {
            // 一致しない回は前のアラートの「押せなかった」を引きずらない。ただし題名もラベルも一致して枠がアラートの外へ
            // はみ出して押せない形(横向き・見えている部分が薄い)は「一致しない」でなく、押さなかった事実として控える
            lastAlertPressFailure = systemAlertWatchlist.matchedButtonOutsideFrame(in: snapshot.elements, screen: snapshot.screen)
                .flatMap { hit in hit.label.map {
                    SystemUIGate.PressFailure(label: $0, reason: Self.alertButtonOutsideReason(screen: snapshot.screen), mayHaveLanded: false)
                } }
            return nil
        }
        do { try await fallback.tap(ref: button.ref) } catch where DriverError.systemAlertPressMayHaveLanded(error) {
            // 届いたか分からない(DR-136)。押せていれば閉じる途中なので、次の周で同じボタンを押し直すと裏のアプリに当たる
            let failure = SystemUIGate.PressFailure(label: label, reason: error.localizedDescription, mayHaveLanded: true)
            lastAlertPressFailure = failure
            uncertainAlertPress = (alert.label ?? "", index, failure, ContinuousClock.now)
            onSystemAlertDismissed?(SystemAlertDismissal.uncertainPressDescription(button: button, on: alert))
            return nil
        } catch {
            // 一致したが押せなかった(横向きの SpringBoard 等)。台帳は進めない。門の失敗文が「一致しない」と言わないよう控える
            lastAlertPressFailure = SystemUIGate.PressFailure(label: label, reason: error.localizedDescription, mayHaveLanded: false)
            return nil
        }
        lastAlertPressFailure = nil
        lastPressedAlert = alert.label.map { ($0, ContinuousClock.now) }
        systemAlertWatchlist.notePressed(index)
        onSystemAlertDismissed?(
            SystemAlertDismissal.actionDescription(pressed: button, on: alert))
        return label
    }

    static func alertButtonOutsideReason(screen: FTRect) -> String {
        "the button's frame extends beyond the alert's frame"
            + (screen.height > screen.width ? " and too little of it is visible inside" : "") + ", so it was not tapped"
    }

    /// 届いたか分からない押しの相手が閉じたと、照会の答えで言えたら印を外す。**前面が別の題名なだけでは外さない** ——
    /// 照会は最前面の1枚しか返さず、相手がその裏に残っていれば押し直してしまう(木で確かめるのは `settleUncertainAlertPress(tree:)`)
    func settleUncertainAlertPress(front: SystemAlertProbeResponse) {
        if !front.present { countUncertainAlertPress() }
    }

    private func settleUncertainAlertPress(tree: SnapshotResponse) {
        guard let uncertain = uncertainAlertPress,
              SystemAlertDismissal.showsOnlyOtherAlerts(in: tree.elements, than: uncertain.title) else { return }
        countUncertainAlertPress()
    }

    /// 相手が閉じたので、普通に押せた1枚と同じ扱いにする(数えないと `times` より多く押しうる)
    private func countUncertainAlertPress() {
        guard let uncertain = uncertainAlertPress else { return }
        uncertainAlertPress = nil
        uncertainPressSettledThisStep = true
        lastAlertPressFailure = nil
        lastPressedAlert = (uncertain.title, ContinuousClock.now)
        systemAlertWatchlist.notePressed(uncertain.ruleIndex)
    }

    /// 届いたか分からない押しの相手が、閉じたと言えないまま照会にも答えが無い回の失敗
    func failedByUncertainAlertPress(_ failure: SystemUIGate.PressFailure) async -> StepResult.Status {
        lastAlertPressFailure = failure
        return failed(.systemUICovered, await alertGateFailureMessage(covering: nil, actualButtons: [], frontTitle: nil, pressedTitle: nil))
    }

    /// `ifCanSelect` と検証の門用: 届いたか分からない押しの相手が閉じるのを `alertClosingWindow` まで待つ。
    /// 戻り値 = 閉じたと言えなかったときの事実(nil = 印が無いか、閉じた)
    public func uncertainAlertStillInFront(via fallback: AppDriver) async -> String? {
        var backoff = PollBackoff()
        var phase = PhaseAccumulator()
        while let uncertain = uncertainAlertPress {
            let front = await probeSystemAlert(fallback, phase: &phase)
            if let title = front?.title, !title.isEmpty, title != uncertain.title, let tree = try? await fallback.snapshot() {
                settleUncertainAlertPress(tree: tree)
            }
            guard uncertainAlertPress != nil else { return nil }
            guard ContinuousClock.now - uncertain.at < alertClosingWindow,
                  (try? await Task.sleep(for: backoff.nextDelay())) != nil else {
                return "a press of \"\(uncertain.failure.label)\" on the system alert \"\(uncertain.title)\" was sent without knowing"
                    + " whether it reached the alert (\(uncertain.failure.reason)); it was not pressed again"
            }
        }
        return nil
    }

    /// 登録は押した後も残りうる(`times`)ので、**押した直後の木に写る閉じる途中の同じアラートを2枚目と読んで押さない**
    /// (押すと枚数を無駄にし、消えたアラートの跡 = 裏のアプリに指が届く)。同じ題名に当たる間は `alertClosingWindow` まで撮り直す。
    /// 窓を過ぎても残るなら、閉じなかったか同じ題名の次の1枚なので、そのまま返して押させる。
    /// nil = 押さない: 呼び手の期限(`deadline`)が来た・撮り直せなかった(古い ref)・前面が変わった(**呼び手は撮り直す前の木で「シナリオ自身の操作ではない」と決めている**ので、
    /// 新しく出た別のアラートは次の周の判断に任せる)
    private func treeAfterPressedAlertCloses(_ snapshot: SnapshotResponse, via fallback: AppDriver,
                                             until deadline: ContinuousClock.Instant?) async -> SnapshotResponse? {
        guard let pressed = lastPressedAlert else { return snapshot }
        var tree = snapshot
        var backoff = PollBackoff()
        while let hit = systemAlertWatchlist.buttonToTap(in: tree.elements, screen: tree.screen), hit.alert.label == pressed.title,
              ContinuousClock.now - pressed.at < alertClosingWindow {
            guard deadline.map({ ContinuousClock.now < $0 }) ?? true,
                  (try? await Task.sleep(for: backoff.nextDelay())) != nil,
                  let fresh = try? await fallback.snapshot(),
                  systemAlertWatchlist.buttonToTap(in: fresh.elements, screen: fresh.screen)?.alert.label == pressed.title else { return nil }
            tree = fresh
        }
        return tree
    }

    /// **ツールが時間を使って待った後(有効待ち・ロケータの再試行)、撃つ前にシステムアラートをもう一度確かめる**(入口の門は待つ前の1回
    /// だけ = 待ちの間に出た権限アラートの裏へ撃って ✅ になった)。登録があれば門が閉じる(閉じたら木を撮り直して
    /// 引き直す = executor.md の ref の規律)・閉じられなければ門が撃たずに落とす。**登録が無くても1回だけ聞き、前面なら撃たずに落とす**
    /// (DR-298。普通のステップには足さない = ツールが待った後だけ。閉じない。呼ぶのはアプリの木の要素を撃つ直前だけなので、アラートの中に同じ条件の要素が在っても通さない)。
    /// 撃つ前なので届いたか分からない操作の撃ち直しではない。nil = 撃ってよい
    func recheckSystemUIAfterToolWait(step: FlowStep, element: inout ElementInfo, snapshot: inout SnapshotResponse,
                                      phase: inout PhaseAccumulator) async throws -> StepOutcome? {
        resolvedElementThisStep = element
        if !systemAlertWatchlist.isWatching {
            return await refuseUnregisteredAlertAfterToolWait(step: step, phase: &phase)
        }
        let closedEarlier = noteCodesThisStep.contains(.waitedForSystemUI)
        noteCodesThisStep.remove(.waitedForSystemUI)
        frontAlertTarget = .none
        if let blocked = try await waitOutSystemUI(step: step, phase: &phase) {
            if closedEarlier { noteCodesThisStep.insert(.waitedForSystemUI) }
            return StepOutcome(status: blocked)
        }
        // 待った相手はアプリの要素。アラートの中にも同じ条件の要素が在れば、進むとその裏へ撃つ(門が撮った木で ref も古い)
        if frontAlertTarget != .none {
            return StepOutcome(status: failed(.systemUICovered, Self.alertAfterToolWaitFact(step.locatorSummary)))
        }
        guard noteCodesThisStep.contains(.waitedForSystemUI) else {
            if closedEarlier { noteCodesThisStep.insert(.waitedForSystemUI) }
            return nil
        }
        let start = ContinuousClock.now
        let treeChosenFrom = snapshot.elements
        snapshot = try await freshSnapshot(.afterOwnMove)
        phase.snapshotMs += DurationConversion.milliseconds(ContinuousClock.now - start)
        guard let (again, _) = SameTargetResolution.resolve(step: step, original: element,
                                                            originalElements: treeChosenFrom, in: snapshot) else {
            return StepOutcome(status: failed(.notFound, "element not found: \(step.locatorSummary) — a system alert appeared while the tool was waiting for or scrolling to it; it was closed, and the element was no longer on the screen, so it was not tapped"))
        }
        element = again
        resolvedElementThisStep = element
        return nil
    }

    /// 登録が無いときの待ちの後の1問。前面なら撃たずに `systemUICovered`。文言は事実だけ —— 題名・ボタン・iosAlertHandler の対処は
    /// 失敗時の `annotatedWithSystemAlert` が同じ照会の形で添える(ここで足すと二重に出る)
    func refuseUnregisteredAlertAfterToolWait(step: FlowStep, phase: inout PhaseAccumulator) async -> StepOutcome? {
        guard await unregisteredSystemAlert(phase: &phase) != nil else { return nil }
        return StepOutcome(status: failed(.systemUICovered, Self.alertAfterToolWaitFact(step.locatorSummary)))
    }

    /// いつ出たかは言わない(待つ前から出ていたかを観測していない)
    static func alertAfterToolWaitFact(_ target: String) -> String {
        "a system alert is in front of the app, so the step was not performed (checked after the tool had waited for or scrolled to \(target))"
    }

    /// スクロール探索の**始点の読み**で対象がアプリの木に無いとき、登録の無いアラートの中に在るか(判定は待ちの打ち切りと同じ
    /// `targetIsOnUnregisteredSystemAlert`。DR-359)。true なら呼び手は1本も払わない(払うとアラートの裏のアプリを動かして
    /// 「見つからない」になる)。撃つのは後段のドライバ切替。対象が在る回は聞かない
    func targetIsOnAlertBeforeSearch(step: FlowStep, in snapshot: SnapshotResponse,
                                     phase: inout PhaseAccumulator) async -> Bool {
        guard LocatorResolver.resolveDetailed(step: step, in: snapshot, strictForAssert: step.assert != nil) == nil else { return false }
        return await targetIsOnUnregisteredSystemAlert(step: step, action: step.action ?? "", phase: &phase) == true
    }

    /// tap の撃つ前の有効待ち。有効になれば要素と木をその読みへ差し替えて注記の文を返す。待ち切れなければ撃つ直前の読みへ
    /// 差し替え(element と snapshot は必ず対 = ref の名前空間を混ぜない)、待った時間を返す
    func awaitEnabledBeforeTap(step: FlowStep, element: inout ElementInfo, snapshot: inout SnapshotResponse,
                               phase: inout PhaseAccumulator) async throws -> (note: String?, timedOutMs: Int?, replaced: Bool, lostMs: Int?) {
        switch try await waitUntilEnabledOutcome(step: step, original: element, originalElements: snapshot.elements,
                                                 phase: &phase) {
        case .notWaited:
            return (nil, nil, false, nil)
        case .lost(let waitedMs):
            return (nil, nil, false, waitedMs)
        case .enabled(let waitedElement, let waitedSnapshot, let waitedMs):
            (element, snapshot) = (waitedElement, waitedSnapshot)
            noteCodesThisStep.insert(.waitedForEnabled)
            return ("waited \(waitedMs)ms for the target to become enabled", nil, true, nil)
        case .timedOut(let lastElement, let lastSnapshot, let waitedMs):
            guard let lastElement, let lastSnapshot else { return (nil, waitedMs, false, nil) }
            (element, snapshot) = (lastElement, lastSnapshot)
            return (nil, waitedMs, true, nil)
        }
    }

    /// Android で、打つ・消す欄の中心が木に出ない小窓の下なら、小窓が消えるのを待つ(別の欄を触った直後のカーソルのつまみは約4秒で消える)。
    /// 予算はステップの `timeout`、無ければ既定の待ち。消えなければ nil(後段の `overlayWindowFieldRefusal` が撃たずに断る)。
    /// 焦点がその欄にありキーボードが出ていれば欄に触れずに打つので待たない
    func awaitOverlayWindowGone(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep,
                                phase: inout PhaseAccumulator) async throws -> (element: ElementInfo, snapshot: SnapshotResponse, note: String)? {
        func covered(_ e: ElementInfo, _ s: SnapshotResponse) -> Bool {
            OverlayWindowOcclusion.resolve(reported: s.overlayWindowFrames).covers(e)
        }
        guard covered(element, snapshot), !fieldFocusedWithKeyboardShown(element, in: snapshot) else { return nil }
        let clock = ContinuousClock()
        let began = clock.now
        let deadline = began.advanced(by: .seconds(step.timeout ?? tunables.defaultTimeout))
        var backoff = PollBackoff()
        while clock.now < deadline {
            var start = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - start)
            start = clock.now
            var fresh = try await freshSnapshot(.afterOwnMove)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            try await dismissInterruption(in: &fresh, phase: &phase)
            guard let (again, _) = SameTargetResolution.resolve(step: step, original: element,
                                                                originalElements: snapshot.elements, in: fresh),
                  !covered(again, fresh) else { continue }
            return (again, fresh, "waited \(DurationConversion.milliseconds(clock.now - began))ms for a window drawn over the field to go away")
        }
        return nil
    }

    /// 有効待ちの結果。呼び手(`StepExecutor+Actions`)が `.timedOut` のときだけ
    /// `TapTargetGeometry.disabledAfterWaitAdvisory` を言う(待たなかった `.notWaited` は従来の文言)
    enum EnabledWaitOutcome {
        case notWaited
        case enabled(element: ElementInfo, snapshot: SnapshotResponse, waitedMs: Int)
        /// 期限まで無効のままだった。`element` / `snapshot` は撃つ直前の最後の読み(解決できなかったら nil)
        case timedOut(element: ElementInfo?, snapshot: SnapshotResponse?, waitedMs: Int)
        /// 期限の最後の読みで対象を引けなかった。読んだ時点で ref の表は作り直されている = 待つ前の ref では撃てない(executor.md の ref の規律)
        case lost(waitedMs: Int)
    }

    /// 対象が**操作可能になるまで**待つ(指で触る操作 = `TouchAction.interactsByTouch`。呼び手は `awaitEnabledBeforeTap`。DR-44)。予算はステップの `timeout`、無ければ既定の待ち
    /// (`tunables.defaultTimeout`。**新しい数字は作らない**)。
    ///
    /// **`enabled` を明示したセレクタでは待たない** —— `&&enabled=false` は
    /// 「無効なものを狙って掴む」宣言なので、待つと必ず予算を捨てる
    func waitUntilEnabledOutcome(step: FlowStep, original: ElementInfo, originalElements: [ElementInfo],
                                 phase: inout PhaseAccumulator) async throws -> EnabledWaitOutcome {
        let constrained = ([step.locator] + (step.fallbacks ?? []))
            .contains { $0?.enabled != nil }
        guard !constrained else { return .notWaited }
        let clock = ContinuousClock()
        let began = clock.now
        let deadline = began.advanced(by: .seconds(step.timeout ?? tunables.defaultTimeout))
        var backoff = PollBackoff()
        var lastElement: ElementInfo?
        var lastSnapshot: SnapshotResponse?
        var lastReadUnresolved = false
        while clock.now < deadline {
            var start = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - start)
            start = clock.now
            var snapshot = try await freshSnapshot(.afterOwnMove)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            // **待っている間に湧いた割り込みはここで閉じる**。待ちは
            // 「撃つまでの時間」を伸ばすので、閉じないと**モーダルが被さる窓を自分で広げる**
            // ことになる(有効になった瞬間に覆いの上を撃つ)。解決の前に閉じるのは
            // executeAction 入口と同じ規律。宣言が無ければコストゼロ
            try await dismissInterruption(in: &snapshot, phase: &phase)
            // 有効になるのを待つのは撃つと決めた要素。並びが動いてもセレクタの先頭へ乗り換えない
            guard let element = SameTargetResolution.resolve(step: step, original: original,
                                                             originalElements: originalElements, in: snapshot)?.0
                ?? SameTargetResolution.relabeledInPlace(step: step, original: original,
                                                         originalElements: originalElements, in: snapshot) else {
                lastElement = nil; lastSnapshot = nil; lastReadUnresolved = true
                continue
            }
            if RowStatePart.isUsable(element, in: snapshot.elements) {
                return .enabled(element: element, snapshot: snapshot, waitedMs: DurationConversion.milliseconds(clock.now - began))
            }
            lastElement = element; lastSnapshot = snapshot; lastReadUnresolved = false
        }
        if lastReadUnresolved { return .lost(waitedMs: DurationConversion.milliseconds(clock.now - began)) }
        return .timedOut(element: lastElement, snapshot: lastSnapshot, waitedMs: DurationConversion.milliseconds(clock.now - began))
    }

    /// 直前のタップが**叩いた対象へ焦点を立てられていなかった**ときに、入れ直す先を決める。
    /// nil = フォーカス中要素へそのまま送ってよい(焦点が叩いた対象そのもの/内側にある、
    /// または先が一意に決まらない)。**焦点が叩いた対象の外の別の欄に残っているだけでも
    /// 救済へ進む**(前の欄の焦点が外れないまま容器を叩く Android の形)。
    /// **木は撮り直す** —— ref は木ごとに振り直されるので、タップ時の ref は使えない。
    /// 判定と選び方は `InputFocusRescue`(純関数)に置く
    func retypeTargetIfUnfocused(after tapped: ElementInfo,
                                 phase: inout PhaseAccumulator) async throws -> ElementInfo? {
        let clock = ContinuousClock()
        let start = clock.now
        var snapshot = try await freshSnapshot(.afterOwnMove)
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        // 焦点が無い理由が**割り込みに持っていかれた**ことなら、閉じてから見る
        // (閉じずに入れ先を選ぶと、覆いの下の欄を名指しして ref で撃つことになる)
        try await dismissInterruption(in: &snapshot, phase: &phase)
        guard case .elsewhere = focusPlace(from: tapped, in: snapshot) else { return nil }
        guard let field = InputFocusRescue.fieldToType(after: tapped, in: snapshot.elements, before: tapTreeForRescue) else { return nil }
        // 呼び出し元(type のキーボード押し上げ検知)へ「打つ前」の状態を渡す橋渡し
        // (retypeRescueKeyboardFrame の doc。戻り値の型は変えない)
        retypeRescueKeyboardFrame = snapshot.keyboardFrame
        retypeRescueTreeBefore = snapshot.elements
        return field
    }

    /// `InputFocusRescue.place` + 記録の始末。アプリが焦点を次の欄へ進めていたら、叩いた欄・打った欄の記録を捨てる
    func focusPlace(from tapped: ElementInfo, in snapshot: SnapshotResponse) -> InputFocusRescue.FocusPlace {
        let place = InputFocusRescue.place(from: tapped, in: snapshot, before: tapTreeForRescue, typedSinceTap: typedSinceTap)
        if case .movedOn = place {
            tapTargetBeforeThisStep = nil
            lastTapTarget = nil
            typedFieldBeforeThisStep = nil
            lastTypedField = nil
        }
        return place
    }

}
