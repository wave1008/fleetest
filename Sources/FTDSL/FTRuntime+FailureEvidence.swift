// FTRuntime+FailureEvidence.swift
// ステップが赤になったときの証跡(スクショ・要素一覧・凍結の推定・止めたアプリ/落ちたアプリ/前面の窓の事実)の採取。状態は FTRuntime.swift の FTDriveCore が持つ
// (`record` / `appLaunchedInThisProcess` / `markDeviceFrozen` は別ファイルのこの拡張から触るため private を外してある)

import FTCore
import Foundation

extension FTDriveCore {
    /// perform を通らないコマンド(ifCanSelect の構文エラー)からも呼ぶため internal。
    /// `systemAlertPresent`: このステップの失敗が、前面のシステムアラート
    /// (`StepNote.systemAlertPresent`。呼び手が既に得ている `outcome.notes` から渡す)を伴うか。
    /// **文言の一致では判定しない** —— アラートで非アクティブになったアプリの in-app スクショは
    /// 一様な白になり、白フレーム検査が「画面凍結」と誤判定していた。事実が分かっている間は
    /// 白フレームを凍結の根拠にしない
    /// `failureKind`: 失敗の素性(DriverError の case 等から採ったもの)。**撃っていない失敗**(構文・引数の断り・解決できない)には
    /// 「窓に操作が吸われたかも」を付けない(文言の一致で決めない)。`.notFound` は探索の払い(スワイプ)を撃った後にも起きるので、
    /// `nothingFiredThisStep`(呼び手が outcome から「払いも操作も1つも撃っていない」と確かめたとき true。既定 false = 言えない)のときだけ撃っていない側に数える
    func handleFailure(stepDescription: String, reason: String, systemAlertPresent: Bool = false,
                       failureKind: StepFailureKind? = nil, nothingFiredThisStep: Bool = false) {
        // 失敗したら**シナリオ全体を中断**する(Shirates と同じ。scene を跨いで続行しない。
        // afterEach だけは runLifecycle(allowAfterFailure:) がこのフラグを一時解除して実行する)
        scenarioAborted = true
        // 呼び手の渡し忘れに依存しないよう素性からも導く(登録の門で落ちた回は注記 system-alert-present が立たない)
        let underSystemAlert = systemAlertPresent || self.executor.failureIsUnderSystemAlert(failureKind)

        // 失敗時のスクリーンショット+要素一覧。Android は画面凍結(白フレーム)で
        // 証跡が無効になり得るため、blank を検知したら最大3回撮り直して回復を待つ
        // (回復しなければ evidenceBlank で無効マークする)。
        let driver = self.driver
        // 白フレーム=画面凍結の推定を行うか。**仮想デバイスなら OS を問わず行う**。
        // **実機だけ外す**理由は「画面が消灯しているだけ」を凍結と誤断するため。
        //
        // **Android 限定にしない**(実測): iOS シミュレータでも
        // まったく同じ病理が起きる —— 画面は真っ黒なのに **a11y ツリーは健全なホーム画面を返し、
        // タップだけが1つも届かない**。E2E-CMP/ios-xcuitest の `-06` で `tap("#nav_scroll")` が
        // 9/9 で飲まれ、MCP から手で叩いても再現した(2回連続タップも不発 =「容器が最初の1タッチを
        // 吸う」型ではない)。**ファイルサイズでは検出できない**(黒一色でも 42KB あった)ので、
        // 画素をサンプルする BlankFrameDetector が唯一の判定手段。
        // これを外していたため、環境起因の全滅が「テストの失敗」として無警告で記録されていた
        let inferFrozenFromBlankFrame = !physical
        // 証跡の絵は**画面全体**を撮れる XCUITest(inapp-boost モードの fallbackDriver = XCUIScreen)を先に使う。
        // in-app の /screenshot はアプリ自身の window を描き直すだけなので、SpringBoard のアラート
        // (権限の要求等)が出ていても写らない = 「出なかった」のか「出ていたのに見つけられなかった」の
        // かを証跡から判別できない。撮れなければ主ドライバへ落ちる。fallbackDriver が無い
        // (Android・XCUITest ブリッジが無いとき)なら主ドライバのまま。xcuitest モードの fallbackDriver は主と
        // 同じランナーなので同じ絵になる
        let wholeScreen = executor.fallbackDriver
        // 最後に採れた絵の出どころ。主ドライバが in-app(`primaryCaptureOmitsSystemUI`)で、そちらへ落ちた絵はアプリの window の描き直し
        // = 白でもデバイスの凍結の根拠にしない(`FrozenFrameJudgement`)
        let primaryRedrawsAppWindowOnly = executor.primaryCaptureOmitsSystemUI
        let shotFromAppWindowOnly = LockedValue(false)
        let captureFailure = LockedValue<String?>(nil)
        let takeScreenshot: () async -> Data? = {
            if let wholeScreen, let shot = try? await wholeScreen.screenshot() {
                shotFromAppWindowOnly.withLock { $0 = false }
                return shot
            }
            do {
                let shot = try await driver.screenshot()
                shotFromAppWindowOnly.withLock { $0 = primaryRedrawsAppWindowOnly }
                return shot
            } catch {
                let reason = error.localizedDescription.split(separator: "\n").first.map(String.init) ?? "unknown error"
                captureFailure.withLock { $0 = reason }
                return nil
            }
        }
        // 背面で停止したアプリの木は読まない(StepExecutor.appStillInBackground。読むと 45 秒返らない)。絵は XCUITest が撮る
        let executor = self.executor
        let appInBackground = FTSync.run { await executor.appStillInBackground() } ?? false
        let screenReportedOff = self.screenReportedOff
        let context = FTSync.run { () async -> (Data?, Bool, String?, Bool, Bool) in
            let snapshot = appInBackground ? nil : try? await driver.snapshot()
            // **アラートが前面にある失敗では、背面のアプリの要素一覧を載せない**(MCP と同じ規律 = `AlertTreeScope`):
            // 押せなかった画面の一覧を読むと「対象はあったのに撃てなかった」と原因を取り違える。システムアラートは
            // 一覧ごと伏せ(原因は失敗文言とスクショが言う)、アプリ内のアラートはその部分木だけを残す
            let elementsText: String? = underSystemAlert ? nil : snapshot.map { snapshot in
                AlertTreeScope.frontInAppAlert(in: snapshot)
                    .map { SnapshotRenderer.render(AlertTreeScope.alertOnly($0, in: snapshot)) }
                    ?? SnapshotRenderer.render(snapshot)
            }
            var screenshot = await takeScreenshot()
            var evidenceBlank = false
            if inferFrozenFromBlankFrame, let shot = screenshot,
               BlankFrameDetector.isUniformBlank(pngData: shot) {
                evidenceBlank = true
                for _ in 0..<3 {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    guard let retry = await takeScreenshot() else { continue }
                    screenshot = retry
                    if !BlankFrameDetector.isUniformBlank(pngData: retry) {
                        evidenceBlank = false
                        break
                    }
                }
            }
            // 消灯の事実は木(ロック画面・常時表示 = 失敗文が言う根拠)か端末の申告。申告の問い合わせは白のときだけ
            let lockScreen = snapshot.map {
                SystemUITreeKind.isLockScreenOrAlwaysOn(
                    sessionBundleID: $0.sessionBundleID, identifiers: $0.elements.map(\.identifier))
            } ?? false
            let screenOff = evidenceBlank && (lockScreen || screenReportedOff?() == true)
            return (screenshot, evidenceBlank, elementsText,
                    snapshot.map(FailureScreenshotFacts.omitsSecureKeyboard) ?? false, screenOff)
        }
        if let (screenshot, evidenceBlank, elementsText, secureKeyboard, screenOff) = context {
            withState {
                let index = sceneIndexForWriting()
                record.scenes[index].failureScreenshot = FailureEvidenceImage.displayOriented(screenshot)
                record.scenes[index].failureScreenshotMissing = screenshot == nil ? captureFailure.value : nil
                record.scenes[index].evidenceBlank = evidenceBlank
                record.scenes[index].failureUnderSystemAlert = underSystemAlert
                record.scenes[index].evidenceFromAppWindowOnly = shotFromAppWindowOnly.value
                record.scenes[index].failureElements = elementsText
                record.scenes[index].failureWithScreenOff = screenOff
                record.scenes[index].failureScreenshotNote = secureKeyboard ? .screenshotOmitsSecureKeyboard : nil
            }
            if screenshot == nil, let reason = captureFailure.value {
                emit(.log("⚠️ No screenshot of the failure was saved: \(reason)"))
            }
            if secureKeyboard { emit(.log("⚠️ " + StepNote.screenshotOmitsSecureKeyboard.text)) }
            // 判定は FrozenFrameJudgement(純関数)。システムアラートに覆われている間の白は
            // 凍結の証拠にしない
            if FrozenFrameJudgement.shouldMarkFrozen(evidenceBlank: evidenceBlank,
                                                     systemAlertPresent: underSystemAlert,
                                                     capturedFromAppWindowOnly: shotFromAppWindowOnly.value,
                                                     screenOff: screenOff) {
                markDeviceFrozen()
            }
        } else {
            withState {
                let index = sceneIndexForWriting()
                record.scenes[index].failureScreenshotMissing = "the capture did not finish in time"
            }
        }
        // **process が無いことは window の覆いより優先度が高い容疑**なので先に確かめる
        // (プロセスが落ちていれば別プロセスの window どうこうは無意味な情報になる)
        // **このシナリオが止めたアプリなら、居ないのは当然**: 「クラッシュしたかも」と言わず、止めた事実を言う
        // (ここで問うと .ips の待ちを払ううえ、前の回の報告をこのシナリオのクラッシュとして記録しうる)
        let stoppedByScenario = appStoppedByScenario
        if stoppedByScenario {
            // 「止まっている」事実は失敗文の1行目(`appFateMessage`)が言う = ここは止めたコマンドの名指しだけ(言い直さない)
            let stopper = appStoppedCommand ?? "terminateApp"
            emit(.log(launchFailedAfterStop
                ? "The app was stopped by this scenario's \(stopper)(), and a later launch attempt failed"
                : "The app was stopped by this scenario's \(stopper)() and no later step started it again"))
        }
        // 直前の back() がキーボードを閉じただけなら、「戻る操作の結果」を待つ検証の赤の原因はそこにある(back() の行の注記は
        // 失敗文だけを読む人に届かない。`precedingStepWasBackLeftApp` と同じ形)
        if precedingStepWasBackClosedKeyboard {
            emit(.log("⚠️ The preceding back() only closed the soft keyboard and \(BackEffect.keyboardClosedFact) \(BackEffect.keyboardClosedAdvice)"))
        }
        // 直前の back() が戻っていない形の注記なら名指す(失敗文の案内は木だけで決まり前のステップを見ない = 従っても届かない「送れ」を出しうる)。
        // 言うのは back() がしたことだけ(その後にアプリが自分で画面を替えた回は除けない)。言い切るのは撃っていない no-gesture だけ・
        // ineffective は直後に1回読んだ木が同じだっただけ(遅れて効いた回もありうる)なので推量で言う
        switch precedingStepBackStayNote {
        case .backNoGesture?:
            emit(.log("⚠️ The preceding back() did not swipe (nothing was touched), so it did not move the app off the screen it started from"
                      + " — if the scenario meant to leave it, tap() the screen's own back or close control"))
        case .backIneffective?:
            emit(.log("⚠️ The preceding back() appears not to have moved the app off the screen it started from"
                      + " (the tree right after it was identical to the one before) — see the note on that back() step"))
        default: break
        }
        let processEvidence = stoppedByScenario || (appProcessEvidenceRequiresLaunch && !appLaunchedInThisProcess)
            ? [] : collectProcessEvidence()
        if !processEvidence.isEmpty {
            withState { record.scenes[sceneIndexForWriting()].failureAppProcess = processEvidence }
            emit(.log("⚠️ The app process is not running — it may have crashed: "
                      + processEvidence.joined(separator: " / ")))
        }
        // アプリが別プロセスの window に覆われていたなら、それが第一の容疑
        // (要素一覧・スクショだけでは「なぜ操作が効かなかったのか」に辿り着けない)
        let overlays = OwnDialogWindows.linesLandedOn(appLaunchedInThisProcess && appUnderTestLife == .notLaunched ? [] : foregroundOverlays?(executor.lastLaunchedAppBundleID) ?? [], point: executor.lastOperationPoint)  // 起動が一度も成功していない(未インストール等)= 前面に出ていないので覆われたと言わない。試みた印 appLaunchedInThisProcess だけでは決まらない
        guard !overlays.isEmpty else { return }
        // 「吸われた」と言わない(ログと md が共有): 止めた・プロセスが居ない(窓はアプリが居なくなって出ただけ)・直前が抜けた back()
        // 撃っていない失敗(構文・引数の断り・解決できない)は、このステップが吸われた操作は無い。ただし**その前の tap が吸われた可能性は残る**
        // (tap でダイアログを開いた → 次の tap が解決できず赤、の形。撃っていない側は構文の断りも同じ条件に揃える)
        let nothingToSwallow = failureKind.map {
            Self.nothingToSwallow(kind: $0, nothingFiredThisStep: nothingFiredThisStep, precedingTap: executor.hasPrecedingTapInteraction)
        } ?? false
        let mayBeSwallowed = !(stoppedByScenario || !processEvidence.isEmpty || precedingStepWasBackLeftApp || nothingToSwallow)
        withState {
            let index = sceneIndexForWriting()
            record.scenes[index].failureForegroundWindows = overlays
            record.scenes[index].failureForegroundMaySwallow = mayBeSwallowed
        }
        // 直前がアプリを抜けた back() なら事実だけ添える(最初の画面とは限らないので理由は言わない)
        emit(.log("⚠️ Another window is in front of the app: \(overlays.joined(separator: ", "))"
                  + (mayBeSwallowed ? " (interactions may have been swallowed by it)" : "")
                  + (precedingStepWasBackLeftApp ? " — the preceding back() left the app" : "")))
    }

    /// 失敗の証跡でプロセスの生死を訊く相手。主は最後に起こしたアプリ。それが別のアプリのとき、対象アプリは
    /// このシナリオが起こして止めていないときだけ併せて訊く(起こしていないアプリの不在を「落ちた」と言わない)。
    /// SpringBoard はプロセスの照会で居ると読めないので訊かない。並びは主が後(クラッシュの記録は後勝ち)
    static func processEvidenceBundleIDs(lastLaunched: String?, appUnderTest: String, life: AppUnderTestLife,
                                         otherAppsStopped: Set<String>) -> [String] {
        let operated = lastLaunched ?? appUnderTest
        guard operated != appUnderTest else { return [appUnderTest] }
        var targets = life == .launched ? [appUnderTest] : []
        if operated != ForegroundState.springboard, !otherAppsStopped.contains(operated) { targets.append(operated) }
        return targets
    }

    /// 居なかったアプリの表示行。どのアプリのことかを各アプリの先頭行に添える
    private func collectProcessEvidence() -> [String] {
        Self.processEvidenceBundleIDs(lastLaunched: executor.lastLaunchedAppBundleID, appUnderTest: appBundleID,
                                      life: appUnderTestLife, otherAppsStopped: otherAppsStopped.union(launchRefusedApps))
            .flatMap { bundleID -> [String] in
                let lines = appProcessEvidence?(AppProcessEvidenceRequest(
                    bundleID: bundleID,
                    mayRecordProcessGone: bundleID == appBundleID && appUnderTestLife == .launched)) ?? []
                guard let first = lines.first else { return [] }
                return ["\(first) (\(bundleID))"] + lines.dropFirst()
            }
    }

    /// 構文・引数の断りは撃つ前に断る = 常に撃っていない。`.notFound` は呼び手が撃っていないと確かめたときだけ
    static let failureKindsThatFiredNothing: Set<StepFailureKind> = [.selectorSyntax, .argumentRejected]

    /// このステップが撃っておらず(`failureKindsThatFiredNothing` か、呼び手が確かめた `.notFound`)、その前の tap 系も残っていないとき true =
    /// 「窓に吸われたかも」と言う相手が無い
    static func nothingToSwallow(kind: StepFailureKind, nothingFiredThisStep: Bool, precedingTap: Bool) -> Bool {
        (failureKindsThatFiredNothing.contains(kind) || (kind == .notFound && nothingFiredThisStep)) && !precedingTap
    }
}

/// `FTDriveCore.appProcessEvidence` への問い合わせ
public struct AppProcessEvidenceRequest: Sendable, Equatable {
    public let bundleID: String
    /// 居なかったときに .ips の無い死(`AppCrashEvidence.processGone`)を記録してよいか。このシナリオが対象アプリを起こし、
    /// その後止めていないときだけ true(止めた・起こしていないアプリを「止めていないのに居ない」と言わない)
    public let mayRecordProcessGone: Bool

    public init(bundleID: String, mayRecordProcessGone: Bool) {
        self.bundleID = bundleID
        self.mayRecordProcessGone = mayRecordProcessGone
    }
}
