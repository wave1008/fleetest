// DSL のステップが投げられたドライバのエラーを失敗文にするときの整形。本体は StepExecutor.swift の execute の catch。
// MCP と共有する判定は持たない: ここは「ランナーが MCP 向けに書いた文を、DSL の書き手が従える事実の形に直す」だけ。

import Foundation

extension StepExecutor {
    /// XCUITest ランナーが type(replace:) / clearInput の消去の途中で欄が木から消えたときに返す 422 の本文の先頭
    /// (`Runner/FleetestRunnerUITests/BridgeRouter+TextInput.swift` の `requirePresent`。`DriverFailureTextTests` が両者の一致を固定する)。
    /// **整形だけに使う**: failureKind は決めない(DR-1。仕分けは `DriverError` の case)
    static let runnerFieldWentAwayPrefix = "the field went away while it was being cleared"

    /// 横向きの SpringBoard のアラートのボタンは押せない(MN-66.6)。縦へ戻すと押せる。DSL の `tap` の 422 と、登録の押しが失敗した文が
    /// 同じ対処を言う(MCP のブリッジの断り `refuseLandscapeSpringBoardTap` も「縦へ戻してから」と言う)
    static let landscapeAlertRemedy = "Call rotateTo(.portrait) first, then press the button (and rotate back if the scenario needs landscape). An alert raised in landscape can keep its buttons outside its frame after rotating back, so they still cannot be pressed: register iosAlertHandler before the step that raises the alert, or raise it in portrait"

    /// 縦向きなのに、ステップが名指したアラートのボタンを押せなかったときの対処(横向きで出たアラートは縦へ戻してもボタンが枠の外に残ることがある)
    static let keptButtonsAlertRemedy = "If the alert was raised in landscape, its buttons can stay outside its frame after rotating back: register iosAlertHandler before the step that raises the alert, or raise it in portrait"

    /// 投げられたエラーの失敗文。素のドライバ文は `error.localizedDescription`
    /// `step`: 失敗したステップ(横向きのアラートの断りで、対象がそのアラートのボタンかを見分けるのに使う)
    func driverFailureText(for error: Error, step: FlowStep? = nil) async -> String {
        let plain = error.localizedDescription
        if case DriverError.badResponse(422, let body)? = error as? DriverError, body.hasPrefix(Self.runnerFieldWentAwayPrefix) {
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
            if let step, let alert = await alertWhoseButtonTheStepTargets(step) {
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
        let fb = fallbackDriver ?? driver
        guard case .value(let probe) = await fb.systemAlert(), SystemUIGate.isCovered(probe),
              let tree = try? await fb.snapshot(),
              let hit = LocatorResolver.resolveDetailed(step: step, in: tree),
              SystemUIGate.isButtonOnAlert(hit.element, probe: probe) else { return nil }
        return SystemUIGate.frontAlertPhrase(probe)
    }

    /// システムアラートの門が期限で落ちるときの失敗文(操作の門と検証の門の共有)。押す手が失敗した事実があれば「一致しない」と言わず、
    /// 横向きなら「縦へ戻してから」を添える
    func alertGateFailureMessage(covering: String?, actualButtons: [String]) async -> String {
        var landscape = false
        if lastAlertPressFailure != nil { landscape = (try? await driver.status())?.orientation == .landscape }
        return SystemUIGate.failureMessage(covering: covering, actualButtons: actualButtons,
                                           declaredButtons: systemAlertWatchlist.describedRules,
                                           pressFailure: lastAlertPressFailure,
                                           landscapeRemedy: landscape ? Self.landscapeAlertRemedy : nil)
    }
}
