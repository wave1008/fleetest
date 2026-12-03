// IOSSoftwareKeyboard.swift
// シミュレータでソフトキーボードを出す(com.apple.keyboard.preferences AutomaticMinimizationEnabled = false)。
// iOS はハードウェアキーボードがあると見なすとソフトキーボードを縮めて隠す(欄に焦点は立つが木にも絵にも出ない)。
// 実測: Mac の再起動の後、この値が true のデバイスだけ keyboardIsShown が決定的に赤(E2E-CMP / Flutter
// の 03)。false にすると Simulator の起動し直し無しで次の焦点から出る。Simulator.app 側の
// ConnectHardwareKeyboard は無関係(シミュレータは Simulator.app 無しの画面なしで動いている)。
// 実機はホストから変えられないので呼び出し側で弾く(IOSReduceMotion と同じ)。

import Foundation
import FTCore

public enum IOSSoftwareKeyboard {
    public static func writeArguments(udid: String) -> [String] {
        ["xcrun", "simctl", "spawn", udid,
         "defaults", "write", "com.apple.keyboard.preferences", "AutomaticMinimizationEnabled", "-bool", "false"]
    }

    /// 書き込みの上限(秒)。根拠: 負荷下の実測 0.9〜1.1 秒(PT-14)の10倍超。超えるのは CoreSimulator が詰まった形
    /// (再起動中の台など)。尽きたら子を止めて上限切れの警告を返す。呼び手の待ちの最大はこれに `Shell` の kill の猶予と
    /// 出力の回収の猶予を足した分(D 状態で死なない子は `Shell` 側の待ちに残る)。上限が無いと、裏で走らせる呼び手
    /// (`RunOrchestrator.prepareBeforeScenario`)がレーンの終了ごと止まる
    public static let writeTimeoutSeconds: Double = 15

    /// 失敗は非致命(警告を渡して続行)
    public static func apply(udid: String, warn: (String) -> Void) {
        let result: Shell.Result?
        do {
            result = try Shell.run(writeArguments(udid: udid), timeout: writeTimeoutSeconds)
        } catch ShellError.timedOut {
            warn("⚠️ Keeping the software keyboard shown did not finish within \(Int(writeTimeoutSeconds))s (\(udid)) — "
                 + "CoreSimulator may be busy or stuck. If iOS treats a hardware keyboard as attached, the on-screen keyboard stays hidden")
            return
        } catch {
            result = nil
        }
        guard result?.status != 0 else { return }
        warn("⚠️ Failed to keep the software keyboard shown (\(udid)). "
             + "If iOS treats a hardware keyboard as attached, the on-screen keyboard stays hidden")
    }
}
