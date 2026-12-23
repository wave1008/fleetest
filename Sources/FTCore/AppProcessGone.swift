// 「起こしたアプリのプロセスが居ないのに、木の持ち主が別のアプリになっている」の判定を1箇所に置く
// (DSL の StepExecutor と MCP の ft_batch / ft_scroll_to が StepExecutor 経由で共有する。判定の材料は `ForegroundState.judge`)。
// Android のアプリが落ちると前面はランチャーや下のアプリへ移る。同じ id を持つ別アプリが前面なら、セレクタは別アプリの木で
// 解決して ok になる(誤った成功)ので、プロセスが居ないと確定したときだけ撃たずに断る。
// **前面が別アプリというだけでは断らない**(openURL・権限ダイアログ・アプリ内のリンクで別アプリへ移るシナリオは正しい)。

import Foundation

public enum AppProcessGone {

    /// `launched` のプロセスが居ないと確定し、木の持ち主(`owner`)が別のものか。
    /// `processRunning` は**持ち主が違うときだけ**呼ぶ(通常の呼び出しでは adb を払わない)。nil = 判定できない(断らない)
    public static func isGone(launched: String, owner: String?,
                              processRunning: () async -> Bool?) async -> Bool {
        guard let owner, !owner.isEmpty, owner != launched else { return false }
        // 照会を撃つ前に、プロセスの有無が結論を変えない持ち主(SpringBoard・システムのダイアログ)を除く
        guard owner != ForegroundState.springboard, !ForegroundState.systemDialogPackages.contains(owner) else { return false }
        let running = await processRunning()
        let verdict = ForegroundState.judge(ForegroundFacts(
            launched: launched, sessionBundleID: owner,
            processRunning: running.map { .value($0) } ?? .notAnswerable))
        return verdict == .processGone
    }

    /// 断り文(事実だけ。操作は撃つ前に断る = 何も送っていない。検証は元々何も送らない)
    public static func message(launched: String, owner: String) -> String {
        "the app process (\(launched)) is not running, and the screen read for this step belongs to \(owner)"
            + " — nothing was sent. The selector can match another app's screen, so the result would not be about \(launched)"
            + FailureTextLayout.remedyLine("Relaunch \(launched) before the next step")
    }

    /// 探索が送りを撃って終わった後の読みで消えていた回の断り文(`message` の「何も送っていない」は事実に反する)。
    /// 送りがどこに当たったか・いつ落ちたかは測っていないので言わない
    /// `swipeKind`: 送りの呼び名(探索 = "search"・scrollDown 等の繰り返し = "scroll"・flick = "flick")
    public static func messageAfterSwipes(launched: String, owner: String, sentSwipes: Int, swipeKind: String = "search") -> String {
        "the app process (\(launched)) is not running, and the screen read for this step belongs to \(owner)"
            + " — this step sent \(sentSwipes) \(swipeKind) swipe(s) before that read and nothing after it. The selector can match"
            + " another app's screen, so the result would not be about \(launched)"
            + FailureTextLayout.remedyLine("Relaunch \(launched) before the next step")
    }

    /// 逆走査の遅いドラッグが撃てず、その後の生死の照会でプロセスが居なかった回の断り文。ドラッグが届いたかは測っていないので言わない
    /// (撃ち直さない)。木の持ち主は読まない(読みが答えない・別のアプリのことがある)
    public static func messageAfterFailedDrag(launched: String, sentSwipes: Int, sentDrags: Int) -> String {
        "the app process (\(launched)) is not running — a slow drag of the reverse sweep could not be sent (after \(sentSwipes) swipe(s)"
            + " and \(sentDrags) earlier drag(s)) and the app was gone when it was checked, so the search stopped"
            + FailureTextLayout.remedyLine("Relaunch \(launched) before the next step")
    }

    /// 対象を持たない操作(`back()`・送り・セレクタ無しの打鍵)の断り文。前面は別のアプリなので、送ればそちらへ効く
    public static func operationMessage(launched: String, owner: String) -> String {
        "the app process (\(launched)) is not running, and what is in front belongs to \(owner)"
            + " — nothing was sent, because this step has no target and would act on \(owner) instead of \(launched)"
            + FailureTextLayout.remedyLine("Relaunch \(launched) before the next step")
    }

    /// セレクタ無しの `waitForSettle` の断り文
    public static func settleMessage(launched: String, owner: String) -> String {
        "the app process (\(launched)) is not running, and the screen read for this step belongs to \(owner)"
            + " — nothing was sent. A still screen there would say nothing about \(launched)"
            + FailureTextLayout.remedyLine("Relaunch \(launched) before the next step")
    }

    /// 探索の途中で落ちた回の断り文(それまでに送りを撃っている = `message` の「何も送っていない」は言わない)。
    /// 送りがどこに当たったかは測っていないので言わない
    public static func messageAfterSearch(launched: String, owner: String, sentSwipes: Int) -> String {
        "the app process (\(launched)) is not running, and the screen read during the search now belongs to \(owner)"
            + " — the search stopped after \(sentSwipes) swipe(s). The selector can match another app's screen, so the result"
            + " would not be about \(launched)"
            + FailureTextLayout.remedyLine("Relaunch \(launched) before the next step")
    }

    /// in-app ブリッジが切れた失敗文(ドライバへ届かない失敗)の1行目へ足す節。ステップがその中で送りを撃ち終えていた本数だけを言う
    /// (送ったのは事実・どこに当たったか・届いたか・送りの後に別の操作を撃ったかは言わない。切れた瞬間に撃っていた1本は数えない)
    public static func bridgeWentAwayAfterSwipes(sentSwipes: Int) -> String {
        " — this step had sent \(sentSwipes) swipe(s) before the bridge went away"
    }
}
