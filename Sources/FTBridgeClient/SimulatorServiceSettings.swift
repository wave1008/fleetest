import Foundation
import FTCore

/// iOS Simulator の launchd サービスの無効化(メモリ削減)を、起動直後のシミュレータへ適用する。
/// 無効の状態はファイルに無く、起動中に `launchctl disable|enable system/<label>` で書いて**次の起動から**効く。
/// - 触るのは `SimulatorServiceAllowlist` のラベルだけ(許可表の外は読んでも書かない)
/// - 供給を落とさない: 読み・適用の失敗は1行の記録だけで先へ進む。変更も失敗も無ければ何も言わない
/// - 起動済みだったシミュレータは再起動しない(他の使い手がいる)。今回の供給が起動した台だけ、効かせるために1回再起動する
/// - Simulator の中に /bin/sh は無い = `simctl spawn` 1回に launchctl 1コマンド。1回 0.7〜1.4 秒なので並列に撃つ
public enum SimulatorServiceSettings {
    /// 外部の実体(テストが差し替える)
    struct IO: Sendable {
        /// 引数を撃って結果を返す。起動できない・時間切れは nil
        let run: @Sendable ([String]) -> Shell.Result?
        /// shutdown を撃って停止を確かめた結果
        let shutdown: @Sendable () -> SimulatorShutdownObservation
        /// `SimulatorBoot.ensureBooted`(起動の唯一の入口)
        let boot: @Sendable () throws -> Void

        static func live(udid: String, log: @escaping @Sendable (String) -> Void) -> IO {
            IO(run: { try? Shell.run($0, timeout: 60) },
               shutdown: {
                   _ = try? Shell.run(["xcrun", "simctl", "shutdown", udid], timeout: 30)
                   return SimulatorCatalog.shutdownObservation(udid: udid)
               },
               boot: { try SimulatorBoot.ensureBooted(udid: udid, log: log) })
        }
    }

    /// 1台の中で同時に撃つ `simctl spawn` の本数。根拠: 初回は許可表の全部(23本)が変わり、供給は台を並列に回すので
    /// 絞らないと 23 × 台数の simctl が CoreSimulatorService へ一度に届く。4本なら1台の初回が約 6 秒(1本 0.7〜1.4 秒)で収まる
    static let spawnWidth = 4

    /// `launchctl print-disabled system` の出力から無効なラベルを取る。行は `"<label>" => disabled` / `=> enabled`。
    /// 載っていないラベルは有効(呼び手が `desired` との差で扱う)
    static func parseDisabled(_ output: String) -> Set<String> {
        var disabled = Set<String>()
        for raw in output.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("\""), let close = line.dropFirst().firstIndex(of: "\"") else { continue }
            let label = String(line[line.index(after: line.startIndex)..<close])
            let rest = line[line.index(after: close)...]
            guard let arrow = rest.range(of: "=>") else { continue }
            let value = rest[arrow.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " \t;,"))
            if value == "disabled" || value == "true" { disabled.insert(label) }
        }
        return disabled
    }

    /// 望ましい状態(許可表の範囲)と現状の差。許可表の外のラベルは現状にも望みにも出てこない扱い(触らない)
    static func plan(currentDisabled: Set<String>, desired: Set<String>,
                     allowlist: Set<String> = SimulatorServiceAllowlist.labels)
        -> (toDisable: [String], toEnable: [String]) {
        let want = desired.intersection(allowlist)
        let have = currentDisabled.intersection(allowlist)
        return (want.subtracting(have).sorted(), have.subtracting(want).sorted())
    }

    static func readCommand(_ udid: String) -> [String] {
        ["xcrun", "simctl", "spawn", udid, "launchctl", "print-disabled", "system"]
    }

    /// 呼び出し口。物理デバイスでは呼ばない。`wasBooted` = 供給の計画を立てた時点で起動済みだったか
    public static func apply(udid: String, name: String, wasBooted: Bool, desired: Set<String>,
                             log: @escaping @Sendable (String) -> Void) {
        apply(udid: udid, name: name, wasBooted: wasBooted, desired: desired,
              io: .live(udid: udid, log: log), log: log)
    }

    static func apply(udid: String, name: String, wasBooted: Bool, desired: Set<String>,
                      io: IO, log: @Sendable (String) -> Void) {
        guard let read = io.run(readCommand(udid)),
              let output = read.outputIfSucceeded else {
            log("\(name): could not read the simulator's disabled services; leaving them as they are")
            return
        }
        let change = plan(currentDisabled: parseDisabled(output), desired: desired)
        let actions = change.toDisable.map { ("disable", $0) } + change.toEnable.map { ("enable", $0) }
        guard !actions.isEmpty else { return }

        let failures = LockedValue<[String]>([])
        let width = DispatchSemaphore(value: spawnWidth)
        DispatchQueue.concurrentPerform(iterations: actions.count) { index in
            width.wait()
            defer { width.signal() }
            let (verb, label) = actions[index]
            let result = io.run(["xcrun", "simctl", "spawn", udid, "launchctl", verb, "system/\(label)"])
            if result?.status != 0 { failures.withLock { $0.append("\(verb) \(label)") } }
        }
        let failed = failures.value.sorted()
        if !failed.isEmpty {
            log("\(name): could not apply \(failed.count) of \(actions.count) simulator service change(s)"
                + " (first: \(failed[0]))")
        }
        guard failed.count < actions.count else { return }

        let summary = "\(change.toDisable.count) disabled, \(change.toEnable.count) re-enabled"
        guard !wasBooted else {
            log("\(name): changed simulator services (\(summary)); the change takes effect at the next boot of this simulator")
            return
        }
        guard io.shutdown() == .stopped else {
            log("\(name): changed simulator services (\(summary)) but could not stop the simulator to apply them;"
                + " the change takes effect at its next boot")
            return
        }
        do {
            try io.boot()
            // **効いたかを起動し直した直後に読み直す**(足りない分は次の供給 = .reuse の裏書きが書き直すので、ここは事実だけ言う)。
            // 起動の後にシステムが戻すもの(Watch 連携 = `SimulatorServiceAllowlist` の doc)はこの読み直しより後に戻るので、ここでは捕まらない
            guard let reread = io.run(readCommand(udid))?.outputIfSucceeded else {
                log("\(name): changed simulator services (\(summary)) and rebooted the simulator,"
                    + " but could not read them back after the reboot")
                return
            }
            let left = plan(currentDisabled: parseDisabled(reread), desired: desired)
            let missing = left.toDisable + left.toEnable
            guard missing.isEmpty else {
                log("\(name): changed simulator services (\(summary)) and rebooted the simulator, but \(missing.count)"
                    + " of \(actions.count) change(s) were not in effect after the reboot (\(missing.prefix(3).joined(separator: ", ")))"
                    + "; the next run writes them again")
                return
            }
            log("\(name): changed simulator services (\(summary)) and rebooted the simulator to apply them")
        } catch {
            log("\(name): changed simulator services (\(summary)) but the simulator did not boot again: \(error)")
        }
    }
}
