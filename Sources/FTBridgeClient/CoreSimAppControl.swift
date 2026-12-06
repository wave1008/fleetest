// CoreSimulator 直叩き(FTCoreSimShim)によるアプリ起動/インストール確認。
// SimulatorCatalog のデバイス列挙(simctl 567ms → 6ms)と同じ作法: シム利用不能/失敗時は
// 呼び出し側が次の手段へ進む(起動・インストール確認は devicectl、それが「デバイスを知らない」ときだけ simctl)。
// FT_SIMULATOR_CONTROL=simctl はこの直叩きを止めるだけ(simctl へ戻す口ではない)。

import Foundation
import FTCore
import FTCoreSimShim

enum CoreSimAppControl {

    static var enabled: Bool {
        ProcessInfo.processInfo.environment[ProcessEnvironmentKey.simulatorControl] != "simctl"
    }

    struct LaunchResult {
        let success: Bool
        let pid: Int32?
        let error: String?
    }

    /// 起動の直呼びの期限(秒)。根拠: 同じ「アプリの起動」の devicectl 経路の期限(`InAppLauncher.simulatorDevicectlLaunchTimeoutSeconds`)
    /// と同じ長さ(Simulator の起動直後の全コア 100% を切らない)。尽きたら起動の失敗(`timeoutFailureText`)にする
    static let launchTimeoutSeconds: Double = InAppLauncher.simulatorDevicectlLaunchTimeoutSeconds

    static let timeoutFailureText =
        "CoreSimulator launchApplication did not return within \(Int(launchTimeoutSeconds))s (the Simulator looks hung);"
        + " not retried, since the launch may have reached the app. Restart the Simulator"

    /// 同期呼び出しは中断できないので別スレッドで撃って期限まで待つ。nil = 期限切れ。
    /// **期限切れの後も body のスレッドは戻るまで残る**(止める手段が無い。固まった Simulator では戻らないことがある)
    static func runWithDeadline<T: Sendable>(timeout: Double, _ body: @escaping @Sendable () -> T) -> T? {
        let box = LockedValue<T?>(nil)
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            let value = body()
            box.withLock { $0 = value }
            done.signal()
        }
        guard done.wait(timeout: .now() + timeout) == .success else { return nil }
        return box.withLock { $0 }
    }

    /// nil = シム利用不能(呼び出し側は simctl launch へフォールバックする契約)。
    /// environment は **接頭辞なし**のキー名で渡すこと(simctl の SIMCTL_CHILD_ 接頭辞は
    /// CoreSimulator 経路に無い。呼び出し側で剥がす)
    static func launch(udid: String, bundleID: String, environment: [String: String],
                       terminateRunningProcess: Bool) -> LaunchResult? {
        launch(timeout: launchTimeoutSeconds) {
            FTCoreSimLaunch(udid, bundleID, environment, terminateRunningProcess)
        }
    }

    /// `call` は FTCoreSimLaunch の代わり(テストが偽の起動で期限の経路を通す口)
    static func launch(timeout: Double, call: @escaping @Sendable () -> [String: Any]?) -> LaunchResult? {
        guard enabled else { return nil }
        guard let outcome = runWithDeadline(timeout: timeout, { UncheckedTransfer(call()) }) else {
            // 期限切れは非 nil の失敗で返す = 呼び手は simctl / devicectl へ倒さず撃ち直さない(届いたか分からない。DR-136)
            return LaunchResult(success: false, pid: nil, error: timeoutFailureText)
        }
        guard let dict = outcome.value else { return nil }
        return LaunchResult(success: (dict["success"] as? Bool) ?? false,
                            pid: (dict["pid"] as? NSNumber)?.int32Value,
                            error: dict["error"] as? String)
    }

    /// nil = シム利用不能(呼び出し側は simctl get_app_container へフォールバックする契約)
    /// `timeout` = 呼び手の段で共有する期限(`simulatorInstallVerdict`。尽きたら nil で次の段へ = 残りの期限で撃つ)
    static func isInstalled(udid: String, bundleID: String, timeout: Double) -> Bool? {
        guard enabled,
              let outcome = runWithDeadline(timeout: timeout,
                                            { UncheckedTransfer(FTCoreSimIsInstalled(udid, bundleID)) }),
              let result = outcome.value else { return nil }
        return result.boolValue
    }
}
