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
    static let landscapeAlertRemedy = "The device is in landscape, where a system alert's buttons cannot be pressed:"
        + " rotateTo(.portrait) first, then press the button (and rotate back if the scenario needs landscape)"

    /// 投げられたエラーの失敗文。素のドライバ文は `error.localizedDescription`
    func driverFailureText(for error: Error) async -> String {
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
        if case DriverError.systemAlertBlocked? = error as? DriverError,
           (try? await driver.status())?.orientation == .landscape {
            return "execution error: " + plain + ". " + Self.landscapeAlertRemedy
        }
        return "execution error: " + plain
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
