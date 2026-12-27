// 中断を1度受けて後始末に入った run の印(~/.fleetest/run-stopping/<pid>)。拡張の「すべて終了」が読み、印のある run へ
// 2回目の SIGTERM(= 後始末を飛ばす強制終了)を送らない。同期相手: vscode-fleetest/src/signalledRuns.ts の findMarkedStoppingPids。
// 消さずに終わった印と pid の使い回しは、読む側が「印の更新時刻 ≧ そのプロセスの起動時刻」で見分ける

import Foundation
import FTCore

enum RunStoppingMark {
    static func directory(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent(".fleetest", isDirectory: true).appendingPathComponent("run-stopping", isDirectory: true)
    }

    static func write(pid: Int32 = ProcessInfo.processInfo.processIdentifier, directory: URL = directory()) {
        let fm = FileManager.default
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in (try? fm.contentsOfDirectory(atPath: directory.path)) ?? [] {
            if let old = Int32(name), old != pid, !ProcessLiveness.isAlive(old) {
                try? fm.removeItem(at: directory.appendingPathComponent(name))
            }
        }
        try? Data().write(to: directory.appendingPathComponent(String(pid)))
    }
}
