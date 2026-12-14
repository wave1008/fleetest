// LocatorRetry.swift
// `waitSeconds:` を省いた操作がロケータを探し直す既定の回数と待ち(実行機・MCP・失敗文の案内が共有する定数)

import Foundation

public enum LocatorRetry {
    /// `waitSeconds:` を省いた操作がロケータを探し直す回数。待ちは `PollBackoff` の最初のこの回数ぶん
    /// (`defaultSeconds`)。変えるときは docs/commands.md の `waitSeconds:` 省略時の表と
    /// user-docs の tap / select_and_assert(約 0.7 秒と書いている)も直す
    /// MCP の `selector`(`withSelectorTarget`)も同じ回数・同じ間隔で探し直す(シナリオの行と同じ探し方)
    public static let defaultAttempts = 3

    /// 既定の探し直しの待ちの合計[秒](撮影の時間は含まない)。失敗文に出す数字の唯一の出どころ
    static var defaultSeconds: Double {
        var backoff = PollBackoff()
        let total = (0..<defaultAttempts).reduce(Duration.zero) { sum, _ in sum + backoff.nextDelay() }
        return DurationConversion.seconds(total)
    }
}
