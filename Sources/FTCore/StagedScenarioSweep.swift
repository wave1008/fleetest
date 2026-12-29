import Foundation

/// `fleetest run-file` が scenarios/_runfile/ へ一時的に置く .swift の残骸の掃除。
/// SIGKILL された run-file は後始末(defer)を走らせられず、残骸は SPM ターゲットに混ざって通常の run にも走る。
/// **持ち主の pid と機械を `.owner` に書き、持ち主が死んでいるときだけ消す**(生きている run-file の置き場を
/// 別の run の開始が消さない。SPM は隠しファイルを無視するのでビルドに影響しない)。
/// 置き場はプロジェクトごとランナーへ送られる = 別の機械の pid は生死を判定できないので、ビルドの掃除は残す
/// (次の転送の `rsync --delete` が消す)。
public enum StagedScenarioSweep {
    public static let dirName = "_runfile"
    static let ownerFileName = ".owner"

    public static func stageDirectory(scenariosDir: URL) -> URL {
        scenariosDir.appendingPathComponent(dirName)
    }

    /// 置き場を作った直後に呼ぶ(持ち主 = このプロセス)
    public static func claim(stageDir: URL, pid: pid_t = getpid(), machine: String = machineID()) throws {
        try "\(pid)\n\(machine)".write(to: stageDir.appendingPathComponent(ownerFileName), atomically: true, encoding: .utf8)
    }

    /// 持ち主が居ない・死んでいる置き場を消す。消したら true。持ち主を読めない置き場は消す
    @discardableResult
    public static func sweepIfAbandoned(scenariosDir: URL,
                                        isAlive: (pid_t) -> Bool = ProcessLiveness.isAlive,
                                        machine: String = machineID()) -> Bool {
        let dir = stageDirectory(scenariosDir: scenariosDir)
        guard FileManager.default.fileExists(atPath: dir.path) else { return false }
        if let owner = owner(stageDir: dir), isElsewhere(owner.machine, from: machine) || isAlive(owner.pid) { return false }
        return (try? FileManager.default.removeItem(at: dir)) != nil
    }

    /// `--wait-lock` の置き場の待ち: 別の run-file の生きた置き場が空くまで、最大 `waitSeconds` 秒待つ(0 = 待たない)。
    /// **自分の pid と別の機械の置き場は残骸**: 自分の pid は同じ pid のまま実行し直す前に置いた分
    /// (`DispatchSelfCopy` の execv は `defer` を走らせない)・別の機械の run-file がここで置き場を使っていることは無い。
    /// 空いた(または死んだ持ち主の置き場を消した)なら true。尽きたら false(呼び手が待った秒数つきで断る)。
    /// 間隔 1 秒は、置き場を握る側が 1 シナリオ数十秒〜数分かかる実行であることに対して十分に粗い(待つ側は何も撃たない)
    public static func waitUntilFree(scenariosDir: URL, waitSeconds: Int,
                                     pollSeconds: Double = 1,
                                     isAlive: (pid_t) -> Bool = ProcessLiveness.isAlive,
                                     selfPID: pid_t = getpid(), machine: String = machineID(),
                                     sleep: (Double) -> Void = { Thread.sleep(forTimeInterval: $0) },
                                     now: () -> Date = Date.init) -> Bool {
        let dir = stageDirectory(scenariosDir: scenariosDir)
        let deadline = now().addingTimeInterval(Double(max(0, waitSeconds)))
        while true {
            sweepIfAbandoned(scenariosDir: scenariosDir,
                             isAlive: { $0 != selfPID && isAlive($0) }, machine: machine)
            if let owner = owner(stageDir: dir), isElsewhere(owner.machine, from: machine) {
                try? FileManager.default.removeItem(at: dir)
            }
            if !FileManager.default.fileExists(atPath: dir.path) { return true }
            if now() >= deadline { return false }
            sleep(pollSeconds)
        }
    }

    static func owner(stageDir: URL) -> (pid: pid_t, machine: String)? {
        guard let text = try? String(contentsOf: stageDir.appendingPathComponent(ownerFileName), encoding: .utf8) else { return nil }
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        guard lines.count == 2, let pid = pid_t(lines[0]) else { return nil }
        return (pid, lines[1])
    }

    /// 別の機械の置き場か。どちらかの識別子が読めていない(空文字)なら区別しない
    private static func isElsewhere(_ owner: String, from machine: String) -> Bool {
        !owner.isEmpty && !machine.isEmpty && owner != machine
    }

    /// この機械の識別子(ハードウェア UUID。ホスト名はネットワークで変わる)。5 秒は `gethostuuid` の待ちの上限
    /// (通常は即答)。尽きたら空文字 = 機械を区別せず pid だけで判定する
    public static func machineID() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        var wait = timespec(tv_sec: 5, tv_nsec: 0)
        guard gethostuuid(&bytes, &wait) == 0 else { return "" }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }
}
