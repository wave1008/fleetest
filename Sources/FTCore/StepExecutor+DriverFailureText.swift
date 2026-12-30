// DSL のステップが投げられたドライバのエラーを失敗文にするときの整形。本体は StepExecutor.swift の execute の catch。
// ここは「ランナーが MCP 向けに書いた文を、DSL の書き手が従える事実の形に直す」だけ(MCP と共有する判定は `FieldClearRefusal`)。

import Foundation

extension StepExecutor {
    /// 横向きの SpringBoard のアラートのボタンは押せない(MN-66.6)。縦へ戻すと押せる。DSL の `tap` の 422 と、登録の押しが失敗した文が
    /// 同じ対処を言う(MCP のブリッジの断り `refuseLandscapeSpringBoardTap` も「縦へ戻してから」と言う)
    static let landscapeAlertRemedy = rotateThenPress + SystemUIGate.registerOrRaiseInPortrait

    /// 登録が一致して押したが失敗した回の横向きの対処。登録は済んでいるので勧めない
    static let registeredLandscapeAlertRemedy = rotateThenPress + SystemUIGate.raiseInPortrait

    private static let rotateThenPress = "Call \(SystemUIGate.rotateToPortraitCall) first, then press the button (and rotate back if the scenario needs landscape). An alert raised in landscape can keep its buttons outside its frame after rotating back, where a tap on their centre misses the alert: "

    /// 縦向きなのに、ステップが名指したアラートのボタンを押せなかったときの対処(横向きで出たアラートは縦へ戻してもボタンが枠の外に残ることがある)
    static let keptButtonsAlertRemedy = "If the alert was raised in landscape, its buttons can stay outside its frame after rotating back: " + SystemUIGate.registerOrRaiseInPortrait

    /// 古い ref の断りの本文が末尾に付ける「撮り直して引き直せ」(MCP 向け。DSL は自動で撮り直した後なので従えない)を落とす。
    /// 書き出しは各ブリッジの断りで共通("; nothing was sent — take …")
    static func withoutSnapshotAdvice(_ detail: String) -> String {
        detail.range(of: "; nothing was sent — take ").map { String(detail[..<$0.lowerBound]) } ?? detail
    }

    /// 古い ref で撃てずに終わったステップの失敗文。文字だけが変わり続ける相手には打てる手を添える
    /// (`settle: false` が撃つ前の確かめを省くのはタップ系だけ)
    static func staleRefFailureText(detail: String, step: FlowStep?) -> String {
        let fact = "execution error: the driver refused to act on a stale reference; nothing was sent. "
            + withoutSnapshotAdvice(detail)
        guard detail.contains(StaleRefGuard.textChangedMarker) else { return fact }
        let byID = "If the app gives the element an #id, select it by that (a text change is then ignored)"
        let tap = step?.action == "tap" || step?.action == "doubleTap"
        return fact + FailureTextLayout.remedyLine(
            tap ? byID + "; otherwise add settle: false to the step to press where the last read saw it" : byID)
    }

    /// 投げられたエラーの失敗文。素のドライバ文は `error.localizedDescription`
    /// `step`: 失敗したステップ(横向きのアラートの断りで、対象がそのアラートのボタンかを見分けるのに使う)
    func driverFailureText(for error: Error, step: FlowStep? = nil) async -> String {
        let plain = error.localizedDescription
        if case DriverError.staleRef(let detail)? = error as? DriverError {
            return Self.staleRefFailureText(detail: detail, step: step)
        }
        if DriverError.isNoReadableWindow(error), await appProcessIsGone(), let launched = launchedBundleID {
            return "execution error: the app process (\(launched)) is not running, so the screen could not be read"
                + FailureTextLayout.remedyLine("Relaunch \(launched) before the next step")
        }
        if FieldClearRefusal.isFieldWentAway(error) {
            // ランナーの文は MCP 向け(「fresh snapshot を撮れ」「web view が読み直した」)で DSL では従えず、事実とも限らない。
            // 木が空なら画面が崩れた(アプリが落ちた・描画の例外)ことを言う
            var text = "execution error: the field went away from the tree while it was being cleared, so the step stopped"
                + " without typing (the XCUITest runner reported it)"
            if let after = try? await driver.snapshot(), after.elements.isEmpty {
                text += ". The screen read right after it has 0 elements — the app's screen may have collapsed (an error screen) or the app may have exited"
            }
            return text
        }
        if case DriverError.systemAlertBlocked? = error as? DriverError {
            let landscape = (try? await driver.status())?.orientation == .landscape
            // 対象がそのアラートのボタンなら、ブリッジの文(「先にボタンを押して閉じよ」= 今撃った手)を言わず事実と対処だけ言う。
            // 縦向きでも言う: 横向きで出たアラートは縦へ戻してもボタンが枠の外へはみ出して押せないことがある
            if let step, let target = await alertButtonTargeted(by: step) {
                // 裏のアプリにも当たる要素があると、解決はアプリの木が先 = 撃ったのはそちら(ランナーは届けずに断った)
                if await appAlsoMatches(step, alertMatch: target.quality) {
                    let fact = "execution error: \(target.alert) is in front of the app, and the tap was not delivered. "
                        + SystemUIGate.sameNameInAppFact
                    return (landscape ? fact + ". " + SystemUIGate.landscapeAlertFact : fact)
                        + FailureTextLayout.remedyLine(SystemUIGate.sameNameInAppRemedy)
                }
                let alert = target.alert
                let fact = "execution error: the tap on a button of \(alert) was not delivered"
                return landscape
                    ? fact + ". " + SystemUIGate.landscapeAlertFact + FailureTextLayout.remedyLine(Self.landscapeAlertRemedy)
                    : fact + FailureTextLayout.remedyLine(Self.keptButtonsAlertRemedy)
            }
            if landscape {
                return "execution error: " + plain + ". " + SystemUIGate.landscapeAlertFact + FailureTextLayout.remedyLine(Self.landscapeAlertRemedy)
            }
        }
        // pressEnter の 422 の本文(「did not press Enter: …」)は既に事実の文。「The driver returned an error (422):」の包みを1行目に残さない
        if case DriverError.argumentRejected(let detail)? = error as? DriverError, step?.action == "pressEnter" {
            // 本文の書き出し(Self.pressEnterRefusalPrefix)は残す: pressEnter では1行目の主文そのもの
            return "execution error: " + detail
        }
        // 接続できない失敗(接続拒否・応答なし)で Simulator が起動していないなら、ランナーの停止を推測する前に事実を先頭に言う
        if let fact = await simulatorNotBootedFact(for: error) {
            return "execution error: " + fact + " (read when the connection failed). " + plain
        }
        return "execution error: " + plain
    }

    /// 起こしたアプリのプロセスが居ないと確定できたか(照会が無い・答えない・起こしていない = false)
    func appProcessIsGone() async -> Bool {
        guard let launched = launchedBundleID, let probe = appProcessRunning else { return false }
        return await probe(launched) == false
    }

    /// 窓の遷移で画面が読めない(422・`DriverError.isNoReadableWindow`)まま落ちた**読むだけの検証**をやり直す。
    /// 始めるのはそのステップの待ち時間の中だけで、やり直しは待ち時間を最初から使う(合計は最大で約2倍。残りに縮めると失敗文の
    /// 「timeout Ns」が書いた値と食い違う)。操作と `scroll:` 付きの検証(払う)は撃ち直さない(DR-136)。アプリが居なければ待たない
    func executeStepRereadingUnreadableWindow(_ step: FlowStep,
                                              fingerprint: LocatorFingerprint?) async -> StepOutcome {
        var outcome = await rereadingUnreadableWindow(step, fingerprint: fingerprint)
        // 前面の照会は、やり直しが尽きて赤と決まった後の1回だけ(やり直しで緑になる回に払わない)
        if case .failed(let text) = outcome.status, let error = outcome.thrownDriverError {
            outcome.status = .failed(await namingUnreadableAppInFront(text, error: error))
        }
        return outcome
    }

    /// 画面が読めない(422)失敗文のうちブリッジの文(「アプリが前面に戻れば消える」)を、起こしたアプリが前面のままだと
    /// 確かめられた回だけ、その事実と起こし直しの案内に差し替える。止まっているとは断定しない(画面が切り替わる途中でも起きる)
    public func namingUnreadableAppInFront(_ text: String, error: Error) async -> String {
        let bridgeText = error.localizedDescription
        guard isAndroid, DriverError.isNoReadableWindow(error), text.contains(bridgeText), let launched = launchedBundleID,
              await ForegroundState.confirmedInFront(driver, bundleID: launched) else { return text }
        return text.replacingOccurrences(of: bridgeText, with: "\(launched) is in front, but the device is not returning the"
                + " elements of its screen, so the screen could not be read")
            + FailureTextLayout.remedyLine("This also happens while a screen is changing. If it repeats, the app may have stopped"
                + " responding: relaunch it with launchApp() or restartApp()")
    }

    private func rereadingUnreadableWindow(_ step: FlowStep, fingerprint: LocatorFingerprint?) async -> StepOutcome {
        let clock = ContinuousClock()
        let started = clock.now
        var outcome = await executeStep(step, fingerprint: fingerprint)
        let budget = step.timeout ?? tunables.defaultTimeout
        guard step.action == nil, step.assert != nil, step.direction == nil, budget.isFinite, budget > 0 else { return outcome }
        var backoff = PollBackoff()
        var waitedMs = 0
        while let error = outcome.thrownDriverError, DriverError.isNoReadableWindow(error),
              clock.now < started.advanced(by: .seconds(budget)) {
            if await appProcessIsGone() { break }
            let waitStart = clock.now
            do { try await Task.sleep(for: backoff.nextDelay()) } catch { break }
            waitedMs += DurationConversion.milliseconds(clock.now - waitStart)
            outcome = await executeStep(step, fingerprint: fingerprint)
        }
        // やり直した回は、前の試行と待ちも含めた所要にする(最後の1回ぶんだけだと、数秒待った検証が一瞬で通ったように残る)
        if waitedMs > 0, var timing = outcome.timing {
            timing.durationMs = DurationConversion.milliseconds(clock.now - started)
            timing.waitMs = (timing.waitMs ?? 0) + waitedMs
            outcome.timing = timing
        }
        return outcome
    }

    /// 接続拒否 / 応答なしの Simulator が起動していないという事実(`SimulatorBootState.notBootedFact`)。読めない・起動中・実機・Android は nil。
    /// 読みは失敗の経路でだけ1回
    func simulatorNotBootedFact(for error: Error) async -> String? {
        let context: DriverErrorContext
        switch error as? DriverError {
        case .bridgeConnectionRefused(let c, _)?, .bridgeUnreachable(let c, _)?: context = c
        default: return nil
        }
        guard !context.physicalDevice, context.bridge != .android, let reader = simulatorStateReader else { return nil }
        return SimulatorBootState.notBootedFact(await reader())
    }

    /// ブリッジが pressEnter を断る 422 の本文の書き出し。hideKeyboard が「Enter was not sent: 」で包むときは外す(同じ否定が二重に続く)
    /// 同期相手: InAppBridge/Sources/InAppBridge.swift の pressEnter の断り(dylib は単体でコンパイルされ共有できない。`KeyboardDismissPointTests` が突き合わせる)
    static let pressEnterRefusalPrefix = "did not press Enter: "

    /// XCUITest ランナーが焦点の無い Enter を断る 422 の本文の書き出し。hideKeyboard が自分の文言へ言い換える目印
    /// 文言の整形だけに使う(failureKind・撃ち直しをこの一致で決めない)
    /// 同期相手: Runner/FleetestRunnerUITests/BridgeRouter.swift の `handlePressEnter`(`KeyboardDismissPointTests` が突き合わせる)
    static let runnerPressEnterNoFocusPrefix = "nothing has keyboard focus, so Enter has nowhere to go"

    static func withoutPressEnterRefusalPrefix(_ detail: String) -> String {
        detail.hasPrefix(pressEnterRefusalPrefix) ? String(detail.dropFirst(pressEnterRefusalPrefix.count)) : detail
    }

    /// ステップの対象が前面のシステムアラートの中のボタンなら、そのアラートの名指し(「a system alert (…)」)。照会・木が取れなければ nil
    func alertWhoseButtonTheStepTargets(_ step: FlowStep) async -> String? {
        await alertButtonTargeted(by: step)?.alert
    }

    private func alertButtonTargeted(by step: FlowStep) async -> (alert: String, quality: LocatorResolver.MatchQuality)? {
        let fb = fallbackDriver ?? driver
        guard case .value(let probe) = await fb.systemAlert(), SystemUIGate.isCovered(probe),
              let tree = try? await fb.snapshot(),
              let hit = LocatorResolver.resolveDetailed(step: step, in: tree),
              SystemUIGate.isButtonOnAlert(hit.element, probe: probe),
              let phrase = SystemUIGate.frontAlertPhrase(probe) else { return nil }
        return (phrase, hit.quality)
    }

    /// アラートのボタンに当たるステップが、裏のアプリの木でも解けて、撃つ相手がそちらになるか(部分一致だけのアプリの要素は、
    /// アラート側の完全一致に負ける = 解決の規律と同じ)。システム UI の木を別に持たない構成では見分けられないので false
    private func appAlsoMatches(_ step: FlowStep, alertMatch: LocatorResolver.MatchQuality) async -> Bool {
        guard fallbackDriver != nil, let tree = try? await driver.snapshot(),
              let hit = LocatorResolver.resolveDetailed(step: step, in: tree) else { return false }
        return hit.quality != .substring || alertMatch != .exact
    }

    /// システムアラートの門が期限で落ちるときの失敗文(操作の門と検証の門の共有)。押す手が失敗した事実があれば「一致しない」と言わず、
    /// 横向きなら「縦へ戻してから」を添える
    func alertGateFailureMessage(covering: String?, actualButtons: [String], frontTitle: String?, pressedTitle: String?) async -> String {
        var landscape = false
        if lastAlertPressFailure != nil { landscape = (try? await driver.status())?.orientation == .landscape }
        return SystemUIGate.failureMessage(covering: covering, actualButtons: actualButtons,
                                           declaredButtons: systemAlertWatchlist.describedRules,
                                           pressFailure: lastAlertPressFailure, suppressed: handlersSuppressed,
                                           matchesFront: systemAlertWatchlist.rules.contains {
                                               SystemAlertDismissal.ruleApplies($0, to: SystemAlertProbeResponse(
                                                   present: true, title: frontTitle, buttons: actualButtons))
                                           },
                                           pressed: .init(pressedTitle: pressedTitle, frontTitle: frontTitle),
                                           landscapeRemedy: landscape ? Self.registeredLandscapeAlertRemedy : nil,
                                           inAppBridge: primaryCaptureOmitsSystemUI)
    }
}
