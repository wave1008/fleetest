// ChildOutputEnd.swift
// 子が終わったことを `ScenarioHost.lineStream` の読み手へ知らせる合図。シナリオや beforeRun / afterRun が標準出力を
// 引き継いだ長生きの子孫を残すと EOF が来ないので、渡した読み手は子の終了の `Shell.outputDrainGraceSeconds` 後に
// パイプに今ある分を読んで終わる。子孫には触らない。

import Foundation
import Synchronization

/// 1本の読み手に1つ
final class ChildOutputEnd: Sendable {
    private struct State {
        var exited = false
        var action: (@Sendable () -> Void)?
    }
    private let state = Mutex(State())

    /// `ProcessExitWait.prepare*` の後・`process.run()` の前に呼ぶ。終了通知の受け口は1つ・AsyncStream の消費者も
    /// 1つなので、先に置いた受け口を包んで相乗りする
    static func follow(_ process: Process, _ ends: [ChildOutputEnd]) {
        let previous = process.terminationHandler
        process.terminationHandler = { process in
            for end in ends { end.childExited() }
            previous?(process)
        }
    }

    func childExited() {
        let action = state.withLock { state -> (@Sendable () -> Void)? in
            state.exited = true
            defer { state.action = nil }
            return state.action
        }
        action?()
    }

    /// 子の終了時に1回呼ぶ(既に終わっていればその場で)
    func onChildExit(_ action: @escaping @Sendable () -> Void) {
        let exited = state.withLock { state -> Bool in
            if !state.exited { state.action = action }
            return state.exited
        }
        if exited { action() }
    }

    /// パイプに今ある分だけを読む(待たない)。子が書いた分は終了の時点で全部パイプに入っているので取りこぼさず、
    /// 子孫が書き続けていても終わる。パイプの `st_size` は未読のバイト数
    static func pendingBytes(_ fd: Int32) -> Data {
        var info = stat()
        guard fstat(fd, &info) == 0 else { return Data() }
        var remaining = Int(info.st_size)
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        while remaining > 0 {
            let n = read(fd, &chunk, min(remaining, chunk.count))
            if n < 0 && errno == EINTR { continue }
            if n <= 0 { break }
            data.append(contentsOf: chunk[0..<n])
            remaining -= n
        }
        return data
    }
}
