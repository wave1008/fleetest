// 常駐 api コマンド(live serve / host-metrics / monitor)共通の終了保証。コマンドループが
// 1件の処理(応答しないブリッジへの HTTP 待ち等)でブロックしていると stdin EOF も
// SIGTERM/SIGINT も効かず、親(拡張ホスト)が Reload Window 等で消えると孤児として残り続ける。
// この2つの安全弁はメインループの状態と無関係に専用キューのタイマーで動くため、
// ブロック中でも確実に終了できる。

import FTCore
import Foundation
import Synchronization

enum ResidentProcessGuard {
    /// 全状態を1つの Mutex で守る。タイマーのハンドラ(専用キュー)からも読むが、
    /// どのハンドラも exit するか短い読み取りだけで、withLock の中でブロックしない
    private struct State {
        var watchdogTimer: DispatchSourceTimer?
        var forcedExitScheduled = false
        var commandStartedAt: DispatchTime?
        var commandAllowanceSeconds: Double = 0
        var commandWatchdogTimer: DispatchSourceTimer?
        /// 強制終了の直前に撃つ「この命令の結果は出せなかった」通知(操作の命令だけが持つ)。
        /// 命令が既に結果を出していれば撃たない(1命令に結果は1本)
        var stallNotice: (@Sendable (_ limitSeconds: Int) -> Void)?
        var resultEmitted = false
    }
    private static let state = Mutex(State())

    /// 起動時の親PIDを記録し、5秒間隔で監視して親が変わったら(reparent=親死亡による孤児化)
    /// stderr に1行ログして exit(0) する。起動時点で親が既に pid 1(意図的なデーモン化)なら
    /// 何もしない(inert)。
    static func startOrphanWatchdog(logLabel: String) {
        let initialParentPID = getppid()
        guard initialParentPID != 1 else { return }

        state.withLock { state in
            guard state.watchdogTimer == nil else { return }

            let queue = DispatchQueue(label: "fleetest-resident-process-guard-watchdog")
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 5, repeating: 5)
            timer.setEventHandler {
                guard getppid() != initialParentPID else { return }
                logStderr(logLabel, "Parent process exited — shutting down (watchdog)")
                exit(0)
            }
            timer.resume()
            state.watchdogTimer = timer
        }
    }

    /// EOF/シグナル検知後、afterSeconds(既定2秒。拡張側の SIGTERM→SIGKILL の猶予と同じ意図)
    /// 後に stderr に1行ログして終わる安全弁(既定は非0 = 処理中の命令は届いたか分からない。live serve の 0 は、拡張が「断って終わった = 届いていない」と読む)。通常はコマンドループが先に自然終了するため
    /// 発火しない。EOF・シグナルの両経路から呼ばれうるので多重呼び出しは1回に潰す。
    static func scheduleForcedExit(afterSeconds: Double = 2.0, exitCode: Int32 = EXIT_FAILURE, logLabel: String) {
        let alreadyScheduled = state.withLock { state in
            defer { state.forcedExitScheduled = true }
            return state.forcedExitScheduled
        }
        guard !alreadyScheduled else { return }

        let queue = DispatchQueue(label: "fleetest-resident-process-guard-forced-exit")
        queue.asyncAfter(deadline: .now() + afterSeconds) {
            logStderr(logLabel, "Still running \(Int(afterSeconds))s after the stop request — force-quitting")
            exit(exitCode)
        }
    }

    /// live serve のようなコマンド駆動の常駐コマンド向けの安全弁。1コマンドの処理が maxSeconds を
    /// 超えて停止(協調スレッドプールが CPU spin で埋まる等)したら exit(1) する。専用キューの
    /// タイマーで動くため、メインループ/協調プールがブロックしても確実に発火する(startOrphanWatchdog
    /// と同じ思想)。コマンド境界は noteCommandStart()/noteCommandEnd() で知らせること。
    /// maxSeconds は拡張側の1リクエストタイムアウト(monitorLiveController.ts の
    /// SERVE_REQUEST_TIMEOUT_MS=20秒)より大きくする: 通常は拡張が先に kill→respawn し、これは
    /// 拡張が kill しない場合(パネル閉等)の最終安全弁。
    static func startCommandWatchdog(maxSeconds: Double, logLabel: String) {
        state.withLock { state in
            guard state.commandWatchdogTimer == nil else { return }

            let queue = DispatchQueue(label: "fleetest-resident-process-guard-command-watchdog")
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 1, repeating: 1)
            timer.setEventHandler {
                let (started, allowance) = Self.state.withLock { ($0.commandStartedAt, $0.commandAllowanceSeconds) }
                let limit = maxSeconds + allowance
                guard let started else { return }
                let elapsed = Double(DispatchTime.now().uptimeNanoseconds &- started.uptimeNanoseconds)
                    / 1_000_000_000
                if elapsed > limit {
                    logStderr(logLabel,
                        "A single command stalled for over \(Int(limit))s — force-quitting (command watchdog)")
                    Self.emitStallNotice(limitSeconds: Int(limit))
                    exit(1)
                }
            }
            timer.resume()
            state.commandWatchdogTimer = timer
        }
    }

    /// 1コマンドの処理開始を記録する(startCommandWatchdog の監視対象)。
    /// `allowanceSeconds` = そのコマンドが正当に占有する時間(軌跡の再生時間など)。上限はこのぶん延びる
    static func noteCommandStart(allowanceSeconds: Double) {
        state.withLock {
            $0.commandStartedAt = .now()
            $0.commandAllowanceSeconds = max(0, allowanceSeconds)
            $0.stallNotice = nil
            $0.resultEmitted = false
        }
    }

    /// 操作の命令(結果が「届いたか不明」になりうるもの)が、結果を出す前に強制終了されるときの通知を登録する。
    /// これが無いと利用者は結果を受け取れず、撃ち直す判断材料(届いたか不明)が消えて二重に押す
    static func setStallNotice(_ notice: @escaping @Sendable (_ limitSeconds: Int) -> Void) {
        state.withLock { $0.stallNotice = notice }
    }

    /// 命令の結果(actionResult)を出したことを記録する(以後の強制終了は通知を撃たない)
    static func noteResultEmitted() {
        state.withLock { $0.resultEmitted = true }
    }

    /// 登録済みで、まだ結果を出していなければ撃つ。stdout が詰まっていても終了を遅らせないよう、別スレッドで撃って
    /// 1 秒だけ待つ(根拠: 通知は1行の書き出しだけ。詰まっているなら待っても出ない)
    private static func emitStallNotice(limitSeconds: Int) {
        let notice: (@Sendable (Int) -> Void)? = state.withLock {
            defer { $0.resultEmitted = true }
            return $0.resultEmitted ? nil : $0.stallNotice
        }
        guard let notice else { return }
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            notice(limitSeconds)
            done.signal()
        }
        _ = done.wait(timeout: .now() + 1)
    }

    /// コマンドの途中で次の段(期限つきの呼び出し1本)へ進んだことを記録し、窓をそこから張り直す
    /// (猶予は noteCommandStart のまま)。**窓は「進まない時間」を測る** —— 命令全体を1本の窓で数えると、
    /// 段ごとに期限のある呼び出し(観測の screenshot・snapshot・springboard 退避・前面追従)が劣化した
    /// ランナーでそれぞれ期限近くまで掛かったとき、進んでいるのに強制終了する(猶予の足し算を3度継ぎ足した
    /// → MN-68.1)。アイドル中は何もしない
    static func noteCommandProgress() {
        state.withLock {
            guard $0.commandStartedAt != nil else { return }
            $0.commandStartedAt = .now()
        }
    }

    /// 窓の起点(テスト用。アイドル中は nil)
    static var commandStartedAtForTesting: DispatchTime? {
        state.withLock { $0.commandStartedAt }
    }

    /// 1コマンドの処理完了を記録する(アイドル=監視対象外に戻す)。
    static func noteCommandEnd() {
        state.withLock { $0.commandStartedAt = nil }
    }

    private static func logStderr(_ label: String, _ message: String) {
        ConsoleOut.err("[\(label)] " + message)
    }
}
