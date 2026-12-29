// RunEnvironment.swift
// 実行環境変数(FT_PRE_ACTION_PING 等)の注入を1箇所にする唯一の定義元。
// 呼び手: fleetest の run の各経路(ProfileRunner / ApiRunCommand / Fleetest.swift)と fleetest-mcp
// (resolveProfileTarget・ft_run_scenario)。**値の意味は ProfileRunner に揃える**。
//
// キーの唯一の定義元は `RunEnvironmentKeys`。読み手(WebViewDelegatingDriver.preActionPing / AdbInstallVerifier.bypassEnabled)はここを参照する。

import Foundation

public enum RunEnvironmentKeys {
    /// WebViewDelegatingDriver.preActionPing が読む
    public static let preActionPing = "FT_PRE_ACTION_PING"
    /// AnimationPolicy.animationsEnabled が読む(唯一の定義元は AnimationPolicy 側なのでここは転写)
    public static let animations = AnimationPolicy.environmentKey
    /// AdbInstallVerifier.bypassEnabled が読む
    public static let playProtectBypass = "FT_PLAY_PROTECT_BYPASS"
}

public enum RunEnvironment {
    /// 何を書くか(純粋関数。setenv は `apply` 側の責務)。
    /// - preActionPing: false のときだけ "0" を書く(true は書かない = 既定のまま)
    /// - animations: **必ず**書く。`enableAnimations || 現在の環境で既に ON` の論理和 ——
    ///   `--set enableAnimations=true` と手動 export の両方を尊重するため、単純な上書きにしない
    /// - playProtectBypass: false のときだけ "0" を書く。**true でも "1" は書かない** ——
    ///   環境側のキルスイッチ(手動 export の "0")を上書きしてはならない
    public static func variables(
        iosPreActionPing: Bool, enableAnimations: Bool,
        playProtectBypass: Bool,
        current: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var result: [String: String] = [:]
        if !iosPreActionPing { result[RunEnvironmentKeys.preActionPing] = "0" }
        let animations = enableAnimations || AnimationPolicy.animationsEnabled(environment: current)
        result[RunEnvironmentKeys.animations] = animations ? "1" : "0"
        if !playProtectBypass { result[RunEnvironmentKeys.playProtectBypass] = "0" }
        return result
    }

    /// 最初の `apply` より前の値(手で export した分)。**今の環境を土台にしない** —— fleetest-mcp は1プロセスで
    /// プロファイルを切り替えるので、前の呼び出しが書いた値が「手で export した値」に化ける
    private static let launchValues: [String: String] = ProcessInfo.processInfo.environment.filter {
        managedKeys.contains($0.key)
    }

    private static let managedKeys = [RunEnvironmentKeys.preActionPing, RunEnvironmentKeys.animations,
                                      RunEnvironmentKeys.playProtectBypass]

    /// 子プロセスへ継がせる環境から `apply` が書いた値を外し、起動時の値へ戻す。子(`fleetest run`)は継いだ値を
    /// 「手で export した値」と読むので、外さないと前のプロファイルの設定が別の run へ持ち越る
    public static func restoringLaunchValues(in environment: [String: String]) -> [String: String] {
        var restored = environment
        for key in managedKeys { restored[key] = launchValues[key] }
        return restored
    }

    public static func apply(iosPreActionPing: Bool, enableAnimations: Bool,
                             playProtectBypass: Bool) {
        let launch = launchValues
        let written = variables(iosPreActionPing: iosPreActionPing, enableAnimations: enableAnimations,
                                playProtectBypass: playProtectBypass, current: launch)
        for key in managedKeys {
            if let value = written[key] ?? launch[key] {
                setenv(key, value, 1)
            } else {
                unsetenv(key)
            }
        }
    }

    public static func apply(_ resolved: ResolvedProfile) {
        apply(iosPreActionPing: resolved.iosPreActionPing,
              enableAnimations: resolved.enableAnimations, playProtectBypass: resolved.playProtectBypass)
    }

    public static func apply(_ settings: DeviceIndependentRunSettings) {
        apply(iosPreActionPing: settings.iosPreActionPing,
              enableAnimations: settings.enableAnimations, playProtectBypass: settings.playProtectBypass)
    }
}
