// 緑で終わったシナリオの終わりに、起こした対象アプリのプロセスが居ないときの警告(合否は変えない)の判定を1箇所に置く。
// 最後の操作の最中にアプリが落ちた回は、その後に読みが無ければ誰もプロセスの有無を見ずに緑で終わる(force-stop は crash バッファにも残らない)。

import Foundation

public enum UnobservedAppProcessLoss {

    /// `life == .launched`(起こして、その後このシナリオが止めていない)で、照会が「居ない」(false)と答えたときだけ true。
    /// 止めた後・未起動・居る・読めない(nil)は言わない
    public static func shouldWarn(passed: Bool, life: AppUnderTestLife, processRunning: Bool?) -> Bool {
        passed && life == .launched && processRunning == false
    }

    /// `launchApp()` / `openURL()`(起こし直した回だけ)の直前に対象アプリが居なかった事実を言うか。このシナリオが起こし、止めていないアプリだけ。
    /// `installedSinceLaunch`: installApp の入れ直しはアプリを止めるが生死の記録を動かさない。
    /// `restartApp` は自分で止めてから起こすので言わない
    public static func shouldNoteAbsentBeforeLaunch(command: String?, launchedBundleID: String?, target: String,
                                                    lifeBeforeLaunch: AppUnderTestLife, installedSinceLaunch: Bool,
                                                    bridgeRefused: Bool) -> Bool {
        (command == "launchApp" || command == "openURL") && launchedBundleID == target && lifeBeforeLaunch == .launched
            && !installedSinceLaunch && bridgeRefused
    }

    public static func absentBeforeLaunchNotice(bundleID: String, command: String) -> String {
        "the app (\(bundleID)) was not running just before \(command)(), or was running without the in-app bridge (nothing was listening on the bridge port), although this scenario had launched it and had not stopped it — no step observed when or why that changed"
    }

    /// 赤の回の失敗文はクラッシュを知らずに書かれている(アプリが起き直していると「直前のタップが飲まれたかも」と言う)ので、そのことを添える
    public static func crashNotice(passed: Bool, detail: String) -> String {
        "the app crashed while this scenario was running, "
            + (passed ? "but no step observed it" : "and the failure message was written without knowing it") + ": \(detail)"
    }

    public static func notice(package: String) -> String {
        "the app process (\(package)) was not running when this scenario finished green (nothing in this scenario stopped it; why it went away was not measured). If the last steps acted on the app, check their effect with an assertion after them"
    }
}

/// openURL の配送の前に、in-app のポートが接続を断ったので起こし直した事実を運ぶ箱(TaskLocal = AppDriver のシグネチャを変えない。
/// `LaunchTiming` に載せないのは、`launchApp(url:)` の起動の内訳を openURL が上書き・消去しないため)。
/// 立てるのは `InAppDriver.openURL`、読むのは DSL の `openURL`
public final class OpenURLRelaunchSink: Sendable {
    @TaskLocal public static var current: OpenURLRelaunchSink?
    private let fact = LockedValue(false)
    public init() {}
    public func noteRelaunchAfterRefusal() { fact.withLock { $0 = true } }
    public var relaunchedAfterRefusal: Bool { fact.withLock { $0 } }
}
