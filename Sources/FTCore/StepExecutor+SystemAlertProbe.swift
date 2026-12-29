// StepExecutor+SystemAlertProbe.swift
// 登録の無いシステムアラートの照会(`GET /systemalert` の唯一の口 probeSystemAlert)と、失敗文への添え方。
// 状態(systemAlertProbeFailure 等)は StepExecutor.swift に置く(stored property は extension に置けない)

import Foundation

extension StepExecutor {
    /// 失敗の素性がシステムアラートの下の失敗を言うか。`systemUICovered` はアプリスイッチャーが前面の断りにも使うので、
    /// スイッチャーの印が立つ間は数えない
    public func failureIsUnderSystemAlert(_ kind: StepFailureKind?) -> Bool {
        kind == .systemUICovered && !appSwitcherMayCover
    }

    /// いまシステムアラートが前面か(失敗の後の1問)。XCUITest を通る操作の断り(home() 等)はランナーの 422 に理由が付かず
    /// 素性から分からないので、要素の一覧を伏せる前に聞く。聞けない構成・照会の失敗は false
    public func systemAlertIsInFront() async -> Bool {
        guard let fb = fallbackDriver else { return false }
        var phase = PhaseAccumulator()
        return SystemUIGate.isCovered(await probeSystemAlert(fb, phase: &phase))
    }

    /// **登録が無いときだけ**1回 SpringBoard に聞き、前面に出ていれば申告(probe)を返す。
    /// **返すのは生の probe**(呼び手が `SystemUIGate.describeUnregistered`/`mayBeLeftover` へ
    /// 渡す。題名を素通りさせないと 「前の run の残りかも」判断ができない)。
    /// 登録がある間は `waitOutSystemUI` / `SystemUIGate` が担うので nil(二重に聞かない)。
    /// XCUITest ランナー(fallback)が無い構成も nil(聞く口が無い)。
    /// 契機は2つだけ(安さのため): launch 直後の最初の触る操作 / ステップの失敗。
    /// **操作は止めない**(閉じるのはシナリオの責務。新しい検知は警告から)
    func unregisteredSystemAlert(phase: inout PhaseAccumulator) async -> SystemAlertProbeResponse? {
        guard !systemAlertWatchlist.isWatching, let fb = fallbackDriver else { return nil }
        let probe = await probeSystemAlert(fb, phase: &phase)
        // 同じフェーズの画像判定は聞き直さずにこの答えを使う(照会が落ちたら nil のまま = 判定の側で聞く)
        if let probe { judgmentAlertCovering = SystemUIGate.isCovered(probe) }
        guard SystemUIGate.isCovered(probe) else { return nil }
        noteCodesThisStep.insert(.systemAlertPresent)
        return probe
    }

    /// 失敗したステップに「横向きで、このシナリオは回していない」を注記する(`StepNote.landscapeWithoutRotate`)。
    /// 1往復の /status だけ・答えない/向きを申告しないブリッジ(Android)では黙る。
    /// **失敗の文言にも添える**(実行器の注記は結果 JSON にしか載らず、人が読むレポートは文言を出す =
    /// annotatedWithSystemAlert と同じ見せ方)
    func noteLandscapeWithoutRotate(onFailure status: StepResult.Status) async -> StepResult.Status {
        guard case .failed(let message) = status, !rotatedThisScenario, notesLandscapeWithoutRotate, !landscapeCheckedOnFailure else { return status }
        landscapeCheckedOnFailure = true
        guard (try? await driver.status())?.orientation == .landscape else { return status }
        noteCodesThisStep.insert(.landscapeWithoutRotate)
        return .failed(FailureTextLayout.addingToFact(" (note: \(StepNote.landscapeWithoutRotate.text))", to: message))
    }

    /// 失敗ステータスに「前面のシステムアラート」を添える(登録のどれも閉じないものだけ・1往復)。
    /// 時間切れ・操作が効かなかった失敗の原因がアラートなら、その題名が失敗文言に出る
    func annotatedWithSystemAlert(_ status: StepResult.Status,
                                  phase: inout PhaseAccumulator) async -> StepResult.Status {
        guard case .failed(let message) = status else { return status }
        guard let probe = await alertNoRegistrationCloses(phase: &phase) else {
            // 照会が落ちていたら「アラートは無かった」とは言えない —— 確かめられなかったことを添える
            // (登録がある回は waitOutSystemUI / 検証の門で落ちたぶんが残っている)
            guard let reason = systemAlertProbeFailure else { return status }
            return .failed(FailureTextLayout.appending(" — " + Self.systemAlertProbeFailedAdvice(reason), to: message))
        }
        let advice = SystemUIGate.unregisteredAdvice(SystemUIGate.describeUnregistered(probe),
                                                      title: probe.title,
                                                      currentAppDisplayName: expectedAppDisplayName,
                                                      inAppBridge: primaryCaptureOmitsSystemUI,
                                                      guidance: unregisteredAlertGuidance.describing(
                                                          probe, watchlist: systemAlertWatchlist, suppressed: handlersSuppressed))
        return .failed(FailureTextLayout.appending(" — " + advice, to: message))
    }

    /// 失敗文に添えるアラート。登録が残っていても、そのどれも閉じないアラート(抑止中は全部)なら言う(1枚押した後も登録は残る = 黙ると原因の名前が消える)。
    /// 登録の門(`systemUICovered`)で落ちた回は、その失敗文がもう題名とボタンを言っている
    private func alertNoRegistrationCloses(phase: inout PhaseAccumulator) async -> SystemAlertProbeResponse? {
        guard systemAlertWatchlist.isWatching else { return await unregisteredSystemAlert(phase: &phase) }
        guard failureKindThisStep != .systemUICovered, let fb = fallbackDriver,
              let probe = await probeSystemAlert(fb, phase: &phase), SystemUIGate.isCovered(probe),
              handlersSuppressed || !systemAlertWatchlist.rules.contains(where: { SystemAlertDismissal.ruleApplies($0, to: probe) })
        else { return nil }
        noteCodesThisStep.insert(.systemAlertPresent)
        return probe
    }
    /// 待ちの周回でアラートを聞く間隔の下限。根拠: 打ち切りが遅れるのは最大この長さ(12 秒 → 約 1 秒)で、本物の待ちに足す照会は
    /// 1 秒に1問(SpringBoard への GET 1回)まで。尽きたとき = 照会しないだけ(待ちは従来どおり続く)
    static let unregisteredAlertCheckInterval: Duration = .seconds(1)

    /// 待ちの周回でアプリの木に相手が無いとき、システムアラートが前面にあり、SpringBoard の木でロケータが解けるか。
    /// true なら呼び手は待ちを打ち切る(撃つのは待ちの後のドライバ切替 = 解ける木の側)。払うのはアプリの木で外した周回だけ
    /// (照会1問。前面に出ているときだけ木を1回)。**登録の有無は問わない**(見るだけで閉じない。
    /// 登録は1枚押した後も残るので、残っている間に黙ると、別のアラートのボタンを相手にした scroll 付きの手が裏のアプリを払う)・`select` は掴むだけなので見ない
    /// **nil = 聞けなかった**(呼び手はこの待ちの間もう聞かない)。この照会は速さのためだけなので、落ちた跡(注記
    /// `.systemAlertProbeFailed` と理由)は残さない —— 残すと、照会の通らない構成(実機の token 無し等)で待った手が全部注記付きになる。
    /// 失敗時の1問(`annotatedWithSystemAlert`)は別に聞くので、落ちたステップの説明は従来どおり残る
    func targetIsOnUnregisteredSystemAlert(step: FlowStep, action: String, phase: inout PhaseAccumulator) async -> Bool? {
        guard action != "select", step.locator != nil, let fb = fallbackDriver else { return nil }
        let notedBefore = noteCodesThisStep.contains(.systemAlertProbeFailed)
        let reasonBefore = systemAlertProbeFailure
        let probe = await probeSystemAlert(fb, phase: &phase)
        if probe == nil {
            if !notedBefore { noteCodesThisStep.remove(.systemAlertProbeFailed) }
            systemAlertProbeFailure = reasonBefore
            return nil
        }
        guard SystemUIGate.isCovered(probe) else { return false }
        let clock = ContinuousClock()
        let start = clock.now
        defer { phase.snapshotMs += DurationConversion.milliseconds(clock.now - start) }
        guard let tree = try? await fb.snapshot() else { return false }
        return LocatorResolver.resolveDetailed(step: step, in: tree) != nil
    }

    /// SpringBoard への1問(`GET /systemalert`)の**唯一の口**。**失敗は「アラート無し」ではない** ——
    /// nil を返して呼び手を「覆われていない」側へ倒すが、注記 `.systemAlertProbeFailed` と理由を残す
    /// (P2: 登録があるのに照会が落ちると、吸われた操作が注記なしの緑になっていた。実機 SE3)。
    /// MCP 側の同じ規律は `MCPServer.systemAlertGate`
    func probeSystemAlert(_ fb: AppDriver, phase: inout PhaseAccumulator) async -> SystemAlertProbeResponse? {
        let clock = ContinuousClock()
        let start = clock.now
        defer { phase.snapshotMs += DurationConversion.milliseconds(clock.now - start) }
        switch await fb.systemAlert() {
        case .value(let probe):
            settleUncertainAlertPress(front: probe)
            return probe
        case .notAnswerable: return nil
        case .failed(let reason):
            noteCodesThisStep.insert(.systemAlertProbeFailed)
            systemAlertProbeFailure = reason
            return nil
        }
    }

    static func systemAlertProbeFailedAdvice(_ reason: String) -> String {
        "the check for a system alert in front of the app failed (\(reason)), so an alert could"
            + " not be ruled out as the cause"
            + FailureTextLayout.remedyLine("Check the bridge (token / LAN) before reading this as a scenario failure")
    }

    /// 登録の無いアラートが前面にあれば助言を立てる(`systemAlertAdvisoryThisStep`)。
    /// ステップ自身がアラートの中の要素(ボタン)を操作するなら、登録が無いのは正しい(シナリオが押して閉じる)ので注記しない
    /// (判定は waitOutSystemUI の① = SpringBoard の木でロケータが解決できるか)
    func adviseUnregisteredSystemAlert(step: FlowStep, phase: inout PhaseAccumulator) async {
        guard let probe = await unregisteredSystemAlert(phase: &phase) else { return }
        if let fb = fallbackDriver, step.locator != nil, let alertTree = try? await fb.snapshot() {
            frontAlertTarget = await self.frontAlertTarget(of: step, alertTree: alertTree, probe: probe, phase: &phase)
        }
        if frontAlertTarget != .none {
            noteCodesThisStep.remove(.systemAlertPresent)
        } else {
            systemAlertAdvisoryThisStep = SystemUIGate.unregisteredAdvice(
                SystemUIGate.describeUnregistered(probe), title: probe.title,
                currentAppDisplayName: expectedAppDisplayName,
                inAppBridge: primaryCaptureOmitsSystemUI, guidance: unregisteredAlertGuidance.describing(
                    probe, watchlist: systemAlertWatchlist, suppressed: handlersSuppressed))
        }
    }
}
