// 遅いドライバ呼び出しの記録(測る口。判定には使わない)。シナリオ実行の子プロセスの `ActionCountingDriver` が書き、
// `StepExecutor` がステップの終わりに足跡の段 `slow-driver-calls` へ移す(どこで待ったかを読む材料。遮られた XCUITest のドラッグの約 7 秒の待ち等)。
// 子プロセスは1シナリオを1本ずつ実行するので、記録はプロセスに1つでよい(MCP はこの包みを使わない = 何も書かれない)

import Foundation

public enum SlowDriverCalls {
    /// 記録する下限(ミリ秒)。根拠: 木の読み・1回の操作は通常 1 秒未満(ブリッジの往復は数十〜数百 ms)で、それを超える呼び出しだけが
    /// 「どこで待ったか」の候補になる。下げると普通の読みで欄が埋まる
    public static let thresholdMs = 1000
    /// 1ステップで残す上限(超えた分は数だけ `… N more` で言う)
    public static let maxEntries = 12

    private static let log = LockedValue<[String]>([])

    public static func record(_ name: String, role: String, ms: Int) {
        guard ms >= thresholdMs else { return }
        log.withLock { $0.append("\(role).\(name) \(ms)ms") }
    }

    /// 溜まった記録を取り出して空にする
    public static func drain() -> [String] {
        log.withLock { value in
            let taken = value
            value = []
            return taken
        }
    }

    static func bounded(_ lines: [String]) -> [String] {
        guard lines.count > maxEntries else { return lines }
        return Array(lines.prefix(maxEntries - 1)) + ["… \(lines.count - maxEntries + 1) more"]
    }
}
