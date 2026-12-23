// 対象アプリ(実行プロファイルのアプリ)をこのシナリオで起こしたか・止めたかの**唯一の持ち主**。StepExecutor が持ち、DSL(FTDriveCore)が
// 書き、両方が読む。写しを置かない(DSL と StepExecutor に別々に持っていた頃、照会で「居る」と分かったときに片方だけが起動済みへ戻った)。
// 「止めた後に起こしうる操作で解ける印」(FTDriveCore の appStoppedByScenario)とは意味が違うので統合しない

import Foundation

/// **起動の手でだけ `.launched` へ戻る**(間に別のステップが通っても `.stoppedByScenario` のまま)。読み手:
/// back() / activate の「止めたアプリを起こさない」照会を止めた後だけに限る・失敗の時点にプロセスが居なかった事実を
/// `appCrash`(processGone)に記録するのを `.launched`(起こして、その後このシナリオが止めていない)のときだけに限る・
/// Android の止めたアプリへの読み・送りの断り。Android の openURL は対象アプリへ届いたと分かる回だけ戻す。iOS の openURL 等、DSL が知らない起動では戻らない = 記録しない側に倒れる
public enum AppUnderTestLife: Sendable, Equatable { case notLaunched, launched, stoppedByScenario }

public final class AppUnderTestLifeRecord: Sendable {
    // 止めたコマンド名は `.stoppedByScenario` のときだけ意味を持つ(再び動かす手順の案内が removeApp だけ違う = StoppedAppAdvice)
    // reinstalled = removeApp の後に installApp が通った(入っているが起動していない)。事実の `stoppedCommand` は removeApp のまま
    private let state = LockedValue<(life: AppUnderTestLife, stoppedCommand: String?, reinstalled: Bool)>((.notLaunched, nil, false))
    public init() {}

    public var life: AppUnderTestLife { state.withLock { $0.life } }
    /// 止めたままなら止めたコマンド名(`terminateApp` / `removeApp` / `clearAppData`)。それ以外は nil
    public var stoppedCommand: String? { state.withLock { $0.life == .stoppedByScenario ? $0.stoppedCommand : nil } }
    public var isStopped: Bool { life == .stoppedByScenario }
    /// 「再び動かす手順の案内」(`StoppedAppAdvice.startAgain`)に渡すコマンド名。removeApp の後に入れ直し済みなら、消した事実とは別に
    /// 入れ直しを勧めない側(nil = `launchApp()` だけ)へ倒す。**案内にだけ使う**(「止めたのは何か」の文言は `stoppedCommand`)
    public var adviceCommand: String? {
        state.withLock { $0.life == .stoppedByScenario && !$0.reinstalled ? $0.stoppedCommand : nil }
    }

    public func noteStopped(by command: String) { state.withLock { $0 = (.stoppedByScenario, command, false) } }
    /// 起動の手(launchApp / restartApp / tapAppIcon)が対象アプリを起こした
    public func noteLaunched() { state.withLock { $0 = (.launched, nil, false) } }
    /// installApp が通った。removeApp で止めたままのときだけ入れ直し済みにする(対象アプリの起動ではない = 止めたまま)
    public func noteReinstalled() {
        state.withLock { if $0.life == .stoppedByScenario, $0.stoppedCommand == "removeApp" { $0.reinstalled = true } }
    }
    /// 入れたパッケージの ID が対象アプリと分かるときだけ入れ直し済みにする。**別のアプリ・ID を引けないときは何もしない**
    /// (別のアプリを入れても対象は消えたまま)
    public func noteReinstalled(installedPackageID: String?, targetBundleID: String) {
        guard let installedPackageID, installedPackageID == targetBundleID else { return }
        noteReinstalled()
    }
    /// 止めた後に照会が「居る」と答えた(DSL の知らない起動)。止めたままのときだけ起動済みへ戻す
    public func noteFoundRunning() {
        state.withLock { if $0.life == .stoppedByScenario { $0 = (.launched, nil, false) } }
    }
}
