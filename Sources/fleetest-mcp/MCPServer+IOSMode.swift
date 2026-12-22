// MCP の画面操作(ft_run_scenario 以外の ft_*)は iOS では常に XCUITest で動く(DR-363)。モードを選ぶ引数は無い。
// `ft_run_scenario` / `ft_start_run` だけがプロファイルの iosMode に従う(`scenarioIOSMode`)。

import Foundation
import FTCore

extension MCPServer {

    /// 起動の応答の末尾に、次の手をまとめるかを問う1行。サーバは依頼文を見られないので判断はエージェントに委ねる。
    /// 起動の直後 = 次の手を決める直前に必ず読まれる場所(Bench で手順を名指しした課題のまとめる率 4/10 → 8/10。DR-357)。
    /// ft_batch の `launch:` からの起動は ftLaunch を直接呼ぶので付かない(既にまとめている)
    static let batchHintAfterLaunch = "Next: if the request already names the next steps (\"open General, then About\") or this screen "
        + "shows their targets, send them as ONE ft_batch, not one ft_tap per step."

    static func appendingBatchHint(_ content: [[String: Any]]) -> [[String: Any]] {
        content + [["type": "text", "text": batchHintAfterLaunch]]
    }

    /// 供給へ渡すモード。実機は常に xcuitest(MCP は実機へ注入しない。供給に任せると実機へ注入する)
    static func suppliedIOSMode(requested: String, isPhysical: Bool) -> String {
        isPhysical ? IOSMode.xcuitest : requested
    }

    /// ブロッキングの I/O(simctl・プロセス表・ソケット接続・ビルド)を協調スレッドプールの外で走らせる
    static func offPool<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await Task.detached { body() }.value
    }
}
